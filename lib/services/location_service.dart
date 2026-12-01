import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class LocationService {
  static const _locationChannel = MethodChannel('com.nadi.travel_alarm/location');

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

  static Future<LatLng?> searchPlace(String query) async {
    final uri = Uri.https(
      'nominatim.openstreetmap.org',
      '/search',
      {'q': query, 'format': 'jsonv2', 'limit': '1'},
    );

    try {
      final response = await http.get(
        uri,
        headers: {'User-Agent': 'TravelAlarmApp/1.0 (com.nadi.travel_alarm)'},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;

      final results = jsonDecode(response.body) as List<dynamic>;
      if (results.isEmpty) return null;

      final place = results.first as Map<String, dynamic>;
      return LatLng(
        double.parse(place['lat'] as String),
        double.parse(place['lon'] as String),
      );
    } catch (error) {
      debugPrint('Place search failed: $error');
      return null;
    }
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
