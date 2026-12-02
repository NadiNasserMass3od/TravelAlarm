import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/place.dart';
import 'places_repository.dart';

/// Finds a place locally first, and only then asks Nominatim or Photon.
class PlaceSearchService {
  static const String _userAgent =
      'TravelAlarmApp/1.0 (com.nadi.travel_alarm)';

  static Future<List<Place>> search(
    String query, {
    LatLng? near,
    int limit = 20,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <Place>[];

    final local = await PlacesRepository.instance.search(
      trimmed,
      near: near,
      limit: limit,
    );
    if (local.isNotEmpty) return local;

    final nominatim = await _searchNominatim(trimmed);
    if (nominatim.isNotEmpty) return nominatim;

    return _searchPhoton(trimmed);
  }

  static Future<List<Place>> _searchNominatim(String query) async {
    try {
      final variants = <String>{query};
      if (!query.toLowerCase().contains('egypt') && !query.contains('مصر')) {
        variants.add('$query, Egypt');
      }
      for (final placeQuery in variants) {
        if (placeQuery != query) {
          // Nominatim's public service asks clients to keep requests at or
          // below one request per second.
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
          'q': placeQuery,
          'format': 'jsonv2',
          'limit': '10',
          'addressdetails': '1',
          'featuretype': 'settlement',
        });
        final response = await http
            .get(uri, headers: {'User-Agent': _userAgent})
            .timeout(const Duration(seconds: 12));
        if (response.statusCode != 200) continue;
        final results = jsonDecode(response.body) as List<dynamic>;
        if (results.isEmpty) continue;
        return results.take(10).map((entry) {
          final place = entry as Map<String, dynamic>;
          final displayName = place['display_name'] as String? ?? '';
          final name = displayName.split(',').first.trim();
          return Place(
            id: 0,
            nameAr: name,
            nameEn: name,
            latitude: double.parse(place['lat'] as String),
            longitude: double.parse(place['lon'] as String),
          );
        }).toList(growable: false);
      }
    } catch (error) {
      debugPrint('Nominatim place search failed: $error');
    }
    return const <Place>[];
  }

  static Future<List<Place>> _searchPhoton(String query) async {
    try {
      final parameters = <String, String>{
        'q': query,
        'limit': '8',
        'countrycode': 'EG',
      };
      final response = await http
          .get(
            Uri.https('photon.komoot.io', '/api/', parameters),
            headers: {'User-Agent': _userAgent},
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return const <Place>[];
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final features = data['features'] as List<dynamic>? ?? const [];
      if (features.isEmpty) return const <Place>[];
      final feature = features.first as Map<String, dynamic>;
      final properties = feature['properties'] as Map<String, dynamic>;
      final name = (properties['name'] as String? ?? '').trim();
      if (name.isEmpty) return const <Place>[];
      final coordinates =
          (feature['geometry'] as Map<String, dynamic>)['coordinates']
              as List<dynamic>;
      return <Place>[
        Place(
          id: 0,
          nameAr: name,
          nameEn: name,
          latitude: (coordinates[1] as num).toDouble(),
          longitude: (coordinates[0] as num).toDouble(),
        ),
      ];
    } catch (error) {
      debugPrint('Photon place search failed: $error');
      return const <Place>[];
    }
  }
}
