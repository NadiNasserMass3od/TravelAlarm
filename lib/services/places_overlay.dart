import 'package:flutter/foundation.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/place.dart';
import 'places_repository.dart';

/// Draws the bundled places over the OpenFreeMap base map.
///
/// Two sources: one for the dots that show every village from wide zoom, and
/// one for the names, which are thinned by importance and checked against each
/// other so they never pile up. The style's own village and town labels are
/// switched off, so each place is named once.
class PlacesOverlay {
  PlacesOverlay(this._controller);

  final MapLibreMapController _controller;

  static const String dotSourceId = 'geonames_places';
  static const String dotLayerId = 'geonames_places_dots';
  static const String labelSourceId = 'geonames_labels';
  static const String labelLayerId = 'geonames_labels_text';

  /// Liberty draws its own names for these classes. Our data covers them.
  static const List<String> _styleLabelLayers = <String>[
    'label_village',
    'label_town',
  ];

  /// Above this, the style's own city labels are kept and ours stay quiet.
  static const int _cityPopulation = 150000;

  static const Map<String, dynamic> _emptyCollection = <String, dynamic>{
    'type': 'FeatureCollection',
    'features': <dynamic>[],
  };

  bool _dotSourceAdded = false;
  bool _labelSourceAdded = false;
  bool _dotsAdded = false;
  bool _labelsAdded = false;
  bool _styleLabelsHidden = false;

  /// True once the dots source exists, so refreshes are worth doing.
  bool get installed => _dotSourceAdded;

  /// Adds the sources and layers. Safe to call again: anything already on the
  /// map is skipped, and anything that failed is retried.
  Future<void> install() async {
    if (!_dotSourceAdded) {
      await _controller.addSource(
        dotSourceId,
        const GeojsonSourceProperties(data: _emptyCollection),
      );
      _dotSourceAdded = true;
    }

    if (!_labelSourceAdded) {
      try {
        await _controller.addSource(
          labelSourceId,
          const GeojsonSourceProperties(data: _emptyCollection),
        );
        _labelSourceAdded = true;
      } catch (error) {
        debugPrint('Could not add the place labels source: $error');
      }
    }

    if (!_dotsAdded) {
      try {
        await _controller.addCircleLayer(
          dotSourceId,
          dotLayerId,
          const CircleLayerProperties(
            circleRadius: 2.8,
            circleColor: '#171428',
            circleOpacity: 0.55,
            circleStrokeColor: '#FFFFFF',
            circleStrokeWidth: 0.8,
          ),
          minzoom: 6,
        );
        _dotsAdded = true;
      } catch (error) {
        debugPrint('Could not add the village dots layer: $error');
      }
    }

    if (_labelSourceAdded && !_labelsAdded) {
      try {
        await _controller.addSymbolLayer(
          labelSourceId,
          labelLayerId,
          const SymbolLayerProperties(
            textField: '{name_ar}',
            textFont: ['Noto Sans Regular'],
            textSize: 11.5,
            textColor: '#171428',
            textHaloColor: '#FFFFFF',
            textHaloWidth: 1.6,
            textMaxWidth: 7,
            textPadding: 3,
            textAllowOverlap: false,
            textIgnorePlacement: false,
            symbolSortKey: <dynamic>['get', 'rank'],
          ),
          minzoom: 8,
        );
        _labelsAdded = true;
      } catch (error) {
        debugPrint('Could not add the place labels layer: $error');
      }
    }

    if (!_styleLabelsHidden) {
      try {
        for (final layerId in _styleLabelLayers) {
          await _controller.setLayerVisibility(layerId, false);
        }
        _styleLabelsHidden = true;
      } catch (error) {
        debugPrint('Could not hide the base map place labels: $error');
      }
    }
  }

  Future<void> refresh({
    required LatLngBounds bounds,
    required double zoom,
  }) async {
    if (!_dotSourceAdded) return;
    final repository = PlacesRepository.instance;

    final dots = await repository.within(
      south: bounds.southwest.latitude,
      west: bounds.southwest.longitude,
      north: bounds.northeast.latitude,
      east: bounds.northeast.longitude,
      limit: _dotLimitForZoom(zoom),
    );
    await _controller.setGeoJsonSource(dotSourceId, _collection(dots));

    if (!_labelSourceAdded) return;
    final labelLimit = _labelLimitForZoom(zoom);
    final labels = labelLimit == 0
        ? const <Place>[]
        : await repository.within(
            south: bounds.southwest.latitude,
            west: bounds.southwest.longitude,
            north: bounds.northeast.latitude,
            east: bounds.northeast.longitude,
            limit: labelLimit,
            maxPopulation: _cityPopulation,
          );
    await _controller.setGeoJsonSource(labelSourceId, _collection(labels));
  }

  static int _dotLimitForZoom(double zoom) {
    if (zoom < 6) return 0;
    if (zoom < 9) return 700;
    if (zoom < 11) return 1200;
    if (zoom < 13) return 2000;
    return 3000;
  }

  static int _labelLimitForZoom(double zoom) {
    if (zoom < 8) return 0;
    if (zoom < 9) return 90;
    if (zoom < 10) return 160;
    if (zoom < 11) return 280;
    if (zoom < 12) return 450;
    if (zoom < 13) return 700;
    return 1000;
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
              'rank': -place.population,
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
