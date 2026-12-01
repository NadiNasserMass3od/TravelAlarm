import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class LocationService {
  static const _locationChannel =
      MethodChannel('com.nadi.travel_alarm/location');
  static Future<List<Map<String, dynamic>>>? _egyptPlacesFuture;

  static Future<bool> hasBackgroundLocationPermission() async {
    final permission = await Geolocator.checkPermission();
    return permission == LocationPermission.always;
  }

  static Future<bool> ensureBackgroundLocationPermission() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return false;
    }
    if (permission == LocationPermission.always) {
      return true;
    }

    try {
      final granted = await _locationChannel
              .invokeMethod<bool>('requestBackgroundLocationPermission') ??
          false;
      if (granted) return true;
    } catch (error) {
      debugPrint('Could not request background location permission: $error');
    }

    permission = await Geolocator.checkPermission();
    return permission == LocationPermission.always;
  }

  static Future<LatLng> getCurrentLocation() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationServiceDisabledException();
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const PermissionDeniedException('Location permission was denied.');
    }
    if (permission == LocationPermission.deniedForever) {
      throw const PermissionDeniedException(
        'Location permission is permanently denied.',
      );
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );
    return LatLng(position.latitude, position.longitude);
  }

  static Future<LatLng?> searchPlace(String query, {LatLng? near}) async {
    final localMatch = await _searchEgyptianPlace(query, near: near);
    if (localMatch != null) return localMatch;

    try {
      final queryVariants = <String>{query.trim()};
      if (!query.toLowerCase().contains('egypt') &&
          !query.contains('مصر') &&
          !query.contains('،')) {
        queryVariants.add('$query, Egypt');
      }
      for (final placeQuery in queryVariants) {
        if (placeQuery != query.trim()) {
          // Nominatim's public service asks clients to keep requests at or
          // below one request per second.
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        final uri = Uri.https(
          'nominatim.openstreetmap.org',
          '/search',
          {
            'q': placeQuery,
            'format': 'jsonv2',
            'limit': '10',
            'addressdetails': '1',
            'featuretype': 'settlement',
          },
        );
        final response = await http.get(
          uri,
          headers: {'User-Agent': 'TravelAlarmApp/1.0 (com.nadi.travel_alarm)'},
        ).timeout(const Duration(seconds: 12));
        if (response.statusCode != 200) continue;
        final results = jsonDecode(response.body) as List<dynamic>;
        if (results.isEmpty) continue;
        final place = results.first as Map<String, dynamic>;
        return LatLng(
          double.parse(place['lat'] as String),
          double.parse(place['lon'] as String),
        );
      }
    } catch (error) {
      debugPrint('Nominatim place search failed: $error');
    }

    final photonMatch = await _searchPhoton(query);
    if (photonMatch != null) return photonMatch;
    return _searchEgyptianPlace(query, near: near, allowPartial: true);
  }

  static Future<LatLng?> _searchPhoton(String query) async {
    try {
      final parameters = <String, String>{
        'q': query,
        'limit': '8',
        'countrycode': 'EG',
      };
      final response = await http.get(
        Uri.https('photon.komoot.io', '/api/', parameters),
        headers: {
          'User-Agent': 'TravelAlarmApp/1.0 (com.nadi.travel_alarm)',
        },
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final features = data['features'] as List<dynamic>? ?? const [];
      if (features.isEmpty) return null;
      final feature = features.first as Map<String, dynamic>;
      final properties = feature['properties'] as Map<String, dynamic>;
      final normalizedQuery = _normalizePlaceText(query);
      final normalizedName = _normalizePlaceText(
        properties['name'] as String? ?? '',
      );
      if (normalizedName.isEmpty ||
          (!normalizedQuery.contains(normalizedName) &&
              !normalizedName.contains(normalizedQuery))) {
        return null;
      }
      final coordinates = (feature['geometry']
          as Map<String, dynamic>)['coordinates'] as List<dynamic>;
      return LatLng(
        (coordinates[1] as num).toDouble(),
        (coordinates[0] as num).toDouble(),
      );
    } catch (error) {
      debugPrint('Photon place search failed: $error');
      return null;
    }
  }

  static Future<LatLng?> _searchEgyptianPlace(
    String query, {
    LatLng? near,
    bool allowPartial = false,
  }) async {
    final normalizedQuery = _normalizePlaceText(query);
    if (normalizedQuery.isEmpty) return null;
    try {
      final places = await (_egyptPlacesFuture ??= _loadEgyptianPlaces());
      final ranked =
          <({Map<String, dynamic> place, int score, double distance})>[];
      for (final place in places) {
        final localName =
            _normalizePlaceText(place['name_local'] as String? ?? '');
        final englishName =
            _normalizePlaceText(place['name_en'] as String? ?? '');
        final localParent =
            _normalizePlaceText(place['parent_name_local'] as String? ?? '');
        final englishParent =
            _normalizePlaceText(place['parent_name_en'] as String? ?? '');
        var score = 100;
        if (normalizedQuery == localName || normalizedQuery == englishName) {
          score = 0;
        } else if (normalizedQuery.contains(localName) ||
            localName.contains(normalizedQuery) ||
            normalizedQuery.contains(englishName) ||
            englishName.contains(normalizedQuery)) {
          score = 1;
        } else if (allowPartial) {
          final queryWords = normalizedQuery.split(' ');
          final placeWords =
              '$localName $englishName $localParent $englishParent'.split(' ');
          if (queryWords.length >= 2 &&
              queryWords.every((word) => placeWords.contains(word))) {
            score = 2;
          }
        }
        if (score == 100) continue;
        final includesParent =
            (localParent.isNotEmpty && normalizedQuery.contains(localParent)) ||
                (englishParent.isNotEmpty &&
                    normalizedQuery.contains(englishParent));
        if (includesParent) score -= 1;
        final location = LatLng(
          (place['lat'] as num).toDouble(),
          (place['lon'] as num).toDouble(),
        );
        ranked.add((
          place: place,
          score: score,
          distance: near == null ? 0 : calculateDistance(near, location),
        ));
      }
      if (ranked.isEmpty) return null;
      ranked.sort((first, second) {
        final byMatch = first.score.compareTo(second.score);
        return byMatch != 0
            ? byMatch
            : first.distance.compareTo(second.distance);
      });
      final place = ranked.first.place;
      return LatLng(
        (place['lat'] as num).toDouble(),
        (place['lon'] as num).toDouble(),
      );
    } catch (error) {
      debugPrint('Egyptian places lookup failed: $error');
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> _loadEgyptianPlaces() async {
    final json =
        await rootBundle.loadString('assets/data/egypt_shiyakhas.json');
    final data = jsonDecode(json) as Map<String, dynamic>;
    return (data['entities'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .toList(growable: false);
  }

  static String _normalizePlaceText(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll(RegExp('[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]+'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  static double calculateDistance(LatLng start, LatLng end) {
    return Geolocator.distanceBetween(
      start.latitude,
      start.longitude,
      end.latitude,
      end.longitude,
    );
  }

  static Stream<Position> getPositionStream({
    required String notificationTitle,
    required String notificationText,
  }) {
    return Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        intervalDuration: Duration(seconds: 3),
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: notificationTitle,
          notificationText: notificationText,
          notificationChannelName: 'متابعة الرحلة',
          enableWakeLock: true,
          setOngoing: true,
        ),
      ),
    );
  }

  static Future<String?> getPlaceName(LatLng location) async {
    final uri = Uri.https(
      'nominatim.openstreetmap.org',
      '/reverse',
      {
        'lat': location.latitude.toString(),
        'lon': location.longitude.toString(),
        'format': 'jsonv2',
      },
    );

    try {
      final response = await http.get(
        uri,
        headers: {'User-Agent': 'TravelAlarmApp/1.0 (com.nadi.travel_alarm)'},
      ).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['display_name'] as String?;
    } catch (error) {
      debugPrint('Reverse geocoding failed: $error');
      return null;
    }
  }
}
