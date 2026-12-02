import 'package:latlong2/latlong.dart';

/// A populated place loaded from the bundled GeoNames index.
class Place {
  const Place({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.latitude,
    required this.longitude,
    this.governorateAr,
    this.population = 0,
  });

  final int id;
  final String nameAr;
  final String nameEn;
  final double latitude;
  final double longitude;
  final String? governorateAr;
  final int population;

  LatLng get location => LatLng(latitude, longitude);

  String get displayName => nameAr.isNotEmpty ? nameAr : nameEn;

  /// Builds a place from one record of `assets/data/geonames_eg_places.json`.
  ///
  /// A record is `[id, nameAr, nameEn, latitude, longitude, governorate, population]`.
  factory Place.fromRecord(List<dynamic> record, {String? governorateAr}) {
    return Place(
      id: (record[0] as num).toInt(),
      nameAr: record[1] as String? ?? '',
      nameEn: record[2] as String? ?? '',
      latitude: (record[3] as num).toDouble(),
      longitude: (record[4] as num).toDouble(),
      governorateAr: governorateAr,
      population: (record[6] as num?)?.toInt() ?? 0,
    );
  }
}
