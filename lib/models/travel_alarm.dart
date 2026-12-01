import 'package:latlong2/latlong.dart';

class TravelAlarm {
  const TravelAlarm({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.triggerDistanceMeters,
    this.isEnabled = false,
    this.isRinging = false,
  });

  final String id;
  final String name;
  final double latitude;
  final double longitude;
  final double triggerDistanceMeters;
  final bool isEnabled;
  final bool isRinging;

  LatLng get location => LatLng(latitude, longitude);

  TravelAlarm copyWith({
    String? name,
    double? latitude,
    double? longitude,
    double? triggerDistanceMeters,
    bool? isEnabled,
    bool? isRinging,
  }) {
    return TravelAlarm(
      id: id,
      name: name ?? this.name,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      triggerDistanceMeters:
          triggerDistanceMeters ?? this.triggerDistanceMeters,
      isEnabled: isEnabled ?? this.isEnabled,
      isRinging: isRinging ?? this.isRinging,
    );
  }

  Map<String, Object> toJson() => {
        'id': id,
        'name': name,
        'latitude': latitude,
        'longitude': longitude,
        'triggerDistanceMeters': triggerDistanceMeters,
        'isEnabled': isEnabled,
      };

  factory TravelAlarm.fromJson(Map<String, dynamic> json) {
    return TravelAlarm(
      id: json['id'] as String,
      name: json['name'] as String,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      triggerDistanceMeters: (json['triggerDistanceMeters'] as num).toDouble(),
      isEnabled: json['isEnabled'] as bool? ?? false,
    );
  }
}
