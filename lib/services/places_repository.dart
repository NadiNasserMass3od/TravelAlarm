import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../models/place.dart';
import 'arabic_text.dart';

/// Loads the bundled Egyptian places once and answers local searches from it.
class PlacesRepository {
  PlacesRepository._();

  static final PlacesRepository instance = PlacesRepository._();

  static const String _assetPath = 'assets/data/geonames_eg_places.json';
  static const String _fillAssetPath = 'assets/data/geonames_eg_ar_fill.json';
  static const Distance _distance = Distance();

  List<_IndexedPlace> _index = const <_IndexedPlace>[];
  Future<List<_IndexedPlace>>? _loading;

  Future<List<_IndexedPlace>> _ensureIndex() {
    if (_index.isNotEmpty) return Future<List<_IndexedPlace>>.value(_index);
    return _loading ??= _load();
  }

  Future<List<_IndexedPlace>> _load() async {
    final raw = await rootBundle.loadString(_assetPath);
    // Arabic names for places the GeoNames dump holds only in Latin. Missing or
    // broken, the map simply draws fewer names; it never falls back to Latin.
    var fill = '{}';
    try {
      fill = await rootBundle.loadString(_fillAssetPath);
    } catch (error) {
      debugPrint('Could not load the Arabic name fill: $error');
    }
    final index = await compute(_decodePlaces, <String, String>{
      'places': raw,
      'fill': fill,
    });
    _index = index;
    return index;
  }

  Future<List<Place>> search(
    String query, {
    LatLng? near,
    int limit = 20,
  }) async {
    final normalized = ArabicText.normalize(query);
    if (normalized.isEmpty) return const <Place>[];
    final index = await _ensureIndex();
    final matches = <_Match>[];
    for (final entry in index) {
      final score = entry.score(normalized);
      if (score == null) continue;
      matches.add(
        _Match(
          entry,
          score,
          near == null
              ? 0
              : _distance.as(LengthUnit.Meter, near, entry.place.location),
        ),
      );
    }
    if (matches.isEmpty) return const <Place>[];
    matches.sort((first, second) {
      final byScore = first.score.compareTo(second.score);
      if (byScore != 0) return byScore;
      final byPopulation = second.entry.place.population
          .compareTo(first.entry.place.population);
      if (byPopulation != 0) return byPopulation;
      return first.distance.compareTo(second.distance);
    });
    return matches
        .take(limit)
        .map((match) => match.entry.place)
        .toList(growable: false);
  }

  /// Places inside a viewport in a fixed order, capped at [limit].
  ///
  /// The order is by place id and never changes, so a larger [limit] always
  /// returns every place a smaller one returned, plus more. With
  /// [arabicNamesOnly] the places that carry no Arabic name are left out
  /// before the cap is applied.
  Future<List<Place>> within({
    required double south,
    required double west,
    required double north,
    required double east,
    required int limit,
    int? maxPopulation,
    bool arabicNamesOnly = false,
  }) async {
    if (limit <= 0) return const <Place>[];
    final index = await _ensureIndex();
    final hits = <Place>[];
    for (final entry in index) {
      final place = entry.place;
      if (place.latitude < south || place.latitude > north) continue;
      if (place.longitude < west || place.longitude > east) continue;
      if (maxPopulation != null && place.population >= maxPopulation) continue;
      if (arabicNamesOnly && !place.hasArabicName) continue;
      hits.add(place);
    }
    if (hits.isEmpty) return const <Place>[];
    hits.sort((first, second) => first.id.compareTo(second.id));
    if (hits.length > limit) return hits.sublist(0, limit);
    return hits;
  }

  /// The closest known place to [point], or null when nothing is near enough.
  Future<Place?> nearest(LatLng point, {double maxMeters = 5000}) async {
    final index = await _ensureIndex();
    Place? best;
    var bestDistance = double.infinity;
    for (final entry in index) {
      final distance = _distance.as(
        LengthUnit.Meter,
        point,
        entry.place.location,
      );
      if (distance < bestDistance) {
        bestDistance = distance;
        best = entry.place;
      }
    }
    if (best == null || bestDistance > maxMeters) return null;
    return best;
  }
}

/// Runs inside a background isolate, so the first search does not stall the UI.
List<_IndexedPlace> _decodePlaces(Map<String, String> payload) {
  final decoded =
      jsonDecode(payload['places'] ?? '{}') as Map<String, dynamic>;
  final governorates = (decoded['governorates'] as List<dynamic>? ?? const [])
      .map((value) => value as String)
      .toList(growable: false);
  final records = decoded['places'] as List<dynamic>? ?? const [];
  var fill = const <String, dynamic>{};
  try {
    final fillRaw = payload['fill'];
    if (fillRaw != null && fillRaw.isNotEmpty) {
      fill = jsonDecode(fillRaw) as Map<String, dynamic>;
    }
  } catch (error) {
    debugPrint('Could not decode the Arabic name fill: $error');
  }
  final index = <_IndexedPlace>[];
  for (final entry in records) {
    final record = entry as List<dynamic>;
    final governorateId = (record[5] as num?)?.toInt() ?? -1;
    final governorate =
        governorateId >= 0 && governorateId < governorates.length
            ? governorates[governorateId]
            : null;
    final override = fill[record[0].toString()];
    final place = Place.fromRecord(
      record,
      governorateAr: governorate,
      arabicNameOverride: override is String ? override : null,
    );
    index.add(
      _IndexedPlace(
        place,
        ArabicText.normalize(place.nameAr),
        ArabicText.normalize(place.nameEn),
      ),
    );
  }
  return index;
}

class _IndexedPlace {
  const _IndexedPlace(this.place, this.keyAr, this.keyEn);

  final Place place;
  final String keyAr;
  final String keyEn;

  int? score(String query) {
    if (keyAr == query || keyEn == query) return 0;
    if (keyAr.startsWith(query) || keyEn.startsWith(query)) return 1;
    if (keyAr.contains(query) || keyEn.contains(query)) return 2;
    final words = query.split(' ');
    if (words.length > 1) {
      final combined = '$keyAr $keyEn';
      if (words.every((word) => combined.contains(word))) return 3;
    }
    return null;
  }
}

class _Match {
  const _Match(this.entry, this.score, this.distance);

  final _IndexedPlace entry;
  final int score;
  final double distance;
}
