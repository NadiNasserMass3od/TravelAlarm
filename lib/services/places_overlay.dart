import 'package:flutter/foundation.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/place.dart';
import 'places_repository.dart';

/// Draws the bundled Egyptian place names over the OpenFreeMap base map.
///
/// One source and one layer, Arabic only: a place whose record carries no
/// Arabic name is never drawn, so nothing Latin ever appears on the map. There
/// are no markers or dots; the names are the overlay.
///
/// The style's own village labels are switched off, because they overlap each
/// other and repeat what this layer draws. Its town and city labels stay on,
/// and MapLibre places symbols for the whole style at once, so a place the
/// base map already names cannot be named a second time here.
///
/// The label set is a prefix of the same fixed order at every zoom, so a place
/// that is named at one zoom stays named as the map zooms in.
class PlacesOverlay {
  PlacesOverlay(this._controller);

  final MapLibreMapController _controller;

  static const String labelSourceId = 'geonames_labels';
  static const String labelLayerId = 'geonames_labels_text';

  /// Liberty's own village labels: too dense, and they collide with each other.
  static const List<String> _styleLabelLayers = <String>['label_village'];

  /// Above this the style labels the city itself, so we stay quiet.
  static const int _cityPopulation = 150000;

  static const Map<String, dynamic> _emptyCollection = <String, dynamic>{
    'type': 'FeatureCollection',
    'features': <dynamic>[],
  };

  bool _labelSourceAdded = false;
  bool _labelsAdded = false;
  bool _styleLabelsHidden = false;

  /// True once the labels source exists, so refreshes are worth doing.
  bool get installed => _labelSourceAdded;

  /// Adds the source and the label layer. Safe to call again: anything already
  /// on the map is skipped, and anything that failed is retried.
  Future<void> install() async {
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

    if (_labelSourceAdded && !_labelsAdded) {
      try {
        await _controller.addSymbolLayer(
          labelSourceId,
          labelLayerId,
          const SymbolLayerProperties(
            textField: '{name_ar}',
            textFont: ['Noto Sans Regular'],
            textSize: 12,
            textColor: '#171428',
            textHaloColor: '#FFFFFF',
            textHaloWidth: 1.6,
            textMaxWidth: 7,
            textPadding: 3,
            textAllowOverlap: false,
            textIgnorePlacement: false,
            symbolSortKey: <dynamic>['get', 'rank'],
          ),
          minzoom: 7,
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
        debugPrint('Could not hide the base map village labels: $error');
      }
    }
  }

  Future<void> refresh({
    required LatLngBounds bounds,
    required double zoom,
  }) async {
    if (!_labelSourceAdded) return;
    final limit = _labelLimitForZoom(zoom);
    final labels = limit == 0
        ? const <Place>[]
        : await PlacesRepository.instance.within(
            south: bounds.southwest.latitude,
            west: bounds.southwest.longitude,
            north: bounds.northeast.latitude,
            east: bounds.northeast.longitude,
            limit: limit,
            maxPopulation: _cityPopulation,
            arabicNamesOnly: true,
          );
    await _controller.setGeoJsonSource(labelSourceId, _collection(labels));
  }

  /// How many names to offer at this zoom. The limit only grows, and the
  /// order below it never changes, so each zoom's set contains the last one.
  static int _labelLimitForZoom(double zoom) {
    if (zoom < 7) return 0;
    if (zoom < 8) return 120;
    if (zoom < 9) return 220;
    if (zoom < 10) return 350;
    if (zoom < 11) return 550;
    if (zoom < 12) return 800;
    if (zoom < 13) return 1100;
    return 1500;
  }

  static Map<String, dynamic> _collection(List<Place> places) {
    return <String, dynamic>{
      'type': 'FeatureCollection',
      'features': <Map<String, dynamic>>[
        for (final place in places)
          <String, dynamic>{
            'type': 'Feature',
            'properties': <String, dynamic>{
              'name_ar': place.nameAr,
              'rank': place.id,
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
