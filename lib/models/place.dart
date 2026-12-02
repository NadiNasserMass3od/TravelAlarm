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

  static final RegExp _arabicPattern = RegExp(r'[\u0600-\u06FF]');

  LatLng get location => LatLng(latitude, longitude);

  String get displayName => nameAr.isNotEmpty ? nameAr : nameEn;

  /// True when the bundled record carries an Arabic name for this place.
  ///
  /// About 17% of the records have none: GeoNames holds only a Latin name for
  /// them. The map never draws those places, because it draws Arabic only.
  bool get hasArabicName => _arabicPattern.hasMatch(nameAr);

  /// Builds a place from one record of `assets/data/geonames_eg_places.json`.
  ///
  /// A record is `[id, nameAr, nameEn, latitude, longitude, governorate, population]`.
  factory Place.fromRecord(
    List<dynamic> record, {
    String? governorateAr,
    String? arabicNameOverride,
  }) {
    final ownName = record[1] as String? ?? '';
    // The fill holds Arabic names for places GeoNames has only in Latin. It
    // never replaces an Arabic name the record already carries.
    final override = arabicNameOverride?.trim() ?? '';
    final resolvedName = !_arabicPattern.hasMatch(ownName) && override.isNotEmpty
        ? override
        : ownName;
    return Place(
      id: (record[0] as num).toInt(),
      nameAr: resolvedName,
      nameEn: record[2] as String? ?? '',
      latitude: (record[3] as num).toDouble(),
      longitude: (record[4] as num).toDouble(),
      governorateAr: governorateAr,
      population: (record[6] as num?)?.toInt() ?? 0,
    );
  }
}
