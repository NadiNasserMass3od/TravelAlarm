import 'package:flutter/foundation.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/place.dart';
import 'places_repository.dart';

/// Draws the bundled places over the OpenFreeMap base map.
///
/// Dots appear from zoom 9 and Arabic names from zoom 10, so the map stays
/// readable at country scale and fills in the villages as the user zooms in.
class PlacesOverlay {
  PlacesOverlay(this._controller);

  final MapLibreMapController _controller;

  static const String sourceId = 'geonames_places';
  static const String labelLayerId = 'geonames_places_labels';
  static const String dotLayerId = 'geonames_places_dots';

  static const Map<String, dynamic> _emptyCollection = <String, dynamic>{
    'type': 'FeatureCollection',
    'features': <dynamic>[],
  };

  bool _sourceAdded = false;
  bool _dotsAdded = false;
  bool _labelsAdded = false;

  /// True once the places source exists on the map, so refreshes are worth it.
  bool get installed => _sourceAdded;

  /// Adds the source and the two layers. Safe to call again: anything that is
  /// already on the map is skipped, and anything that failed is retried.
  Future<void> install() async {
    if (!_sourceAdded) {
      await _controller.addSource(
        sourceId,
        const GeojsonSourceProperties(data: _emptyCollection),
      );
      _sourceAdded = true;
    }

    if (!_dotsAdded) {
      try {
        await _controller.addCircleLayer(
          sourceId,
          dotLayerId,
          const CircleLayerProperties(
            circleRadius: 3.2,
            circleColor: '#171428',
            circleOpacity: 0.6,
            circleStrokeColor: '#FFFFFF',
            circleStrokeWidth: 1,
          ),
          minzoom: 9,
        );
        _dotsAdded = true;
      } catch (error) {
        debugPrint('Could not add the village dots layer: $error');
      }
    }

    if (!_labelsAdded) {
      try {
        await _controller.addSymbolLayer(
          sourceId,
          labelLayerId,
          const SymbolLayerProperties(
            textField: '{name_ar}',
            textFont: ['Noto Sans Regular'],
            textSize: 11.5,
            textColor: '#171428',
            textHaloColor: '#FFFFFF',
            textHaloWidth: 1.6,
            textMaxWidth: 8,
            textIgnorePlacement: true,
            textAllowOverlap: true,
          ),
          minzoom: 9,
        );
        _labelsAdded = true;
      } catch (error) {
        debugPrint('Could not add the village labels layer: $error');
      }
    }
  }

  Future<void> refresh({
    required LatLngBounds bounds,
    required double zoom,
  }) async {
    if (!_sourceAdded) return;
    final limit = _limitForZoom(zoom);
    final places = limit == 0
        ? const <Place>[]
        : await PlacesRepository.instance.within(
            south: bounds.southwest.latitude,
            west: bounds.southwest.longitude,
            north: bounds.northeast.latitude,
            east: bounds.northeast.longitude,
            limit: limit,
          );
    await _controller.setGeoJsonSource(sourceId, _collection(places));
  }

  static int _limitForZoom(double zoom) {
    if (zoom < 8) return 0;
    if (zoom < 10) return 200;
    if (zoom < 12) return 400;
    if (zoom < 14) return 700;
    return 1200;
  }

  static Map<String, dynamic> _collection(List<Place> places) {
    return <String, dynamic>{
      'type': 'FeatureCollection',
      'features': <Map<String, dynamic>>[
        for (final place in places)
          <String, dynamic>{
            'type': 'Feature',
            'properties': <String, dynamic>{
              'name_ar': place.displayName,
              'name_en': place.nameEn,
              'population': place.population,
            },
            'geometry': <String, dynamic>{
              'type': 'Point',
              'coordinates': <double>[place.longitude, place.latitude],
            },
          },
      ],
    };
  }
}
