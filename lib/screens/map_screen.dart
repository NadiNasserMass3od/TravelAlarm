import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:maplibre_gl/maplibre_gl.dart' as ml;
import 'package:shared_preferences/shared_preferences.dart';

import '../services/places_overlay.dart';
import '../models/travel_alarm.dart';
import '../services/location_service.dart';
import '../services/place_search_service.dart';
import '../services/places_repository.dart';
import '../theme/app_theme.dart';
import '../widgets/search_bar_widget.dart';

enum _DistanceUnit { meters, kilometers }

class MapScreen extends StatefulWidget {
  const MapScreen({super.key, this.initialAlarm});

  final TravelAlarm? initialAlarm;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static const String _lastMapLatitudeKey = 'last_map_latitude';
  static const String _lastMapLongitudeKey = 'last_map_longitude';
  static const String _lastMapZoomKey = 'last_map_zoom';
  static const String _mapProviderDisclosureKey =
      'map_provider_disclosure_accepted';
  static const String _styleUrl =
      'https://tiles.openfreemap.org/styles/liberty';
  static const String _radiusSourceId = 'alarm_radius';
  static const String _radiusFillLayerId = 'alarm_radius_fill';
  static const String _radiusLineLayerId = 'alarm_radius_line';
  static const MethodChannel _locationChannel =
      MethodChannel('com.nadi.travel_alarm/location');
  static const Map<String, dynamic> _emptyCollection = <String, dynamic>{
    'type': 'FeatureCollection',
    'features': <dynamic>[],
  };

  final TextEditingController _searchController = TextEditingController();
  final SharedPreferencesAsync _preferences = SharedPreferencesAsync();

  ml.MapLibreMapController? _mapController;
  PlacesOverlay? _placesOverlay;
  Timer? _mapSaveTimer;
  StreamSubscription<Position>? _mapLocationSubscription;
  ll.LatLng? _currentPosition;
  ll.LatLng? _savedMapCenter;
  ll.LatLng? _destination;
  ll.LatLng? _lastDotPosition;
  double _savedMapZoom = 13;
  double? _alarmDistanceMeters = 2000;
  bool _hasRestoredMapView = false;
  bool _isSearching = false;
  bool _isFollowingLocation = true;
  bool _mapProviderDisclosureAccepted = false;
  bool _placesReady = false;
  bool _radiusSourceReady = false;
  bool _radiusLayersReady = false;
  bool _layersBusy = false;
  bool _isProgrammaticMove = false;
  Timer? _layerRetryTimer;
  ll.LatLng? _lastFollowTarget;
  Offset? _destinationScreen;
  Offset? _currentScreen;
  bool _projecting = false;
  bool _markersDirty = false;
  bool _styleLoaded = false;
  bool _locationPromptShown = false;
  DateTime _followGraceUntil = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    final alarm = widget.initialAlarm;
    if (alarm != null) {
      _destination = alarm.location;
      _alarmDistanceMeters = alarm.triggerDistanceMeters;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _prepareMapServices();
    });
  }

  @override
  void dispose() {
    _mapSaveTimer?.cancel();
    _layerRetryTimer?.cancel();
    _mapLocationSubscription?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  double get _currentZoom =>
      _mapController?.cameraPosition?.zoom ?? _savedMapZoom;

  Future<void> _prepareMapServices() async {
    var accepted = false;
    try {
      accepted = await _preferences.getBool(_mapProviderDisclosureKey) ?? false;
    } catch (error) {
      debugPrint('Could not read map disclosure consent: $error');
    }

    if (!accepted) {
      if (!mounted) return;
      accepted = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              icon: const Icon(Icons.map_outlined, color: BrandColors.midnight),
              title: const Text('استخدام الخريطة والبحث'),
              content: const Text(
                'لعرض الخريطة، يتصل «صحّيني» بخدمة OpenFreeMap ويرسل طلبات لمربعات المنطقة الظاهرة. عند تمركز الخريطة على موقعك، قد تكشف هذه الطلبات المنطقة المحيطة بك، كما يتلقى مزود الخريطة عنوان IP. لا يرسل التطبيق إحداثيات GPS الدقيقة أو وجهاتك المحفوظة إلى مزود الخريطة. وإذا لم يجد البحث نتيجة محلية، قد يرسل نص البحث إلى Nominatim أو Photon. هل تريد المتابعة؟',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('رجوع'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('متابعة'),
                ),
              ],
            ),
          ) ??
          false;
    }

    if (!accepted) {
      if (mounted) Navigator.of(context).maybePop();
      return;
    }

    try {
      await _preferences.setBool(_mapProviderDisclosureKey, true);
    } catch (error) {
      debugPrint('Could not save map disclosure consent: $error');
    }
    if (!mounted) return;
    setState(() => _mapProviderDisclosureAccepted = true);
    _restoreMapView();
    _loadCurrentLocation();
    _mapLocationSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
        timeLimit: Duration(seconds: 30),
      ),
    ).listen(
      (position) {
        if (!mounted) return;
        final next = ll.LatLng(position.latitude, position.longitude);
        setState(() => _currentPosition = next);
        if (_isFollowingLocation) {
          unawaited(_moveCamera(next, _currentZoom));
        }
        final lastDot = _lastDotPosition;
        if (lastDot == null ||
            LocationService.calculateDistance(lastDot, next) > 30) {
          _lastDotPosition = next;
          unawaited(_updateAlarmLayers());
        }
      },
      onError: (Object error) {
        debugPrint('Map location updates failed: $error');
        if (error is LocationServiceDisabledException) {
          unawaited(_promptLocationServices());
        }
      },
    );
  }

  Future<void> _restoreMapView() async {
    try {
      final latitude = await _preferences.getDouble(_lastMapLatitudeKey);
      final longitude = await _preferences.getDouble(_lastMapLongitudeKey);
      final zoom = await _preferences.getDouble(_lastMapZoomKey);
      if (latitude != null &&
          longitude != null &&
          zoom != null &&
          latitude >= -90 &&
          latitude <= 90 &&
          longitude >= -180 &&
          longitude <= 180) {
        _savedMapCenter = ll.LatLng(latitude, longitude);
        _savedMapZoom = zoom.clamp(2, 18).toDouble();
      }
    } catch (error) {
      debugPrint('Could not restore last map view: $error');
    } finally {
      if (mounted) setState(() => _hasRestoredMapView = true);
    }
  }

  void _saveMapView(ll.LatLng center, double zoom) {
    _mapSaveTimer?.cancel();
    _mapSaveTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        await _preferences.setDouble(_lastMapLatitudeKey, center.latitude);
        await _preferences.setDouble(_lastMapLongitudeKey, center.longitude);
        await _preferences.setDouble(_lastMapZoomKey, zoom);
        _savedMapCenter = center;
        _savedMapZoom = zoom;
      } catch (error) {
        debugPrint('Could not save map view: $error');
      }
    });
  }

  Future<void> _loadCurrentLocation() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        await _promptLocationServices();
        return;
      }
      final location = await LocationService.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _currentPosition = location;
      });
      if (_isFollowingLocation) {
        await _moveCamera(location, _currentZoom);
      }
    } catch (error) {
      debugPrint('Could not fetch location: $error');
    }
  }

  void _handleMapCreated(ml.MapLibreMapController controller) {
    _mapController = controller;
    _followGraceUntil = DateTime.now().add(const Duration(seconds: 4));
    _startLayerRetry();
  }

  Future<void> _handleStyleLoaded() async {
    // A style that has just loaded carries none of our sources or layers, and
    // this callback fires again whenever the style is rebuilt (an activity
    // recreation does that). Forget what we added and put it back.
    _styleLoaded = true;
    _placesReady = false;
    _radiusSourceReady = false;
    _radiusLayersReady = false;
    _placesOverlay = null;
    await _ensureLayers();
  }

  /// Adds the places and radius layers, and is safe to call again and again.
  ///
  /// The style callback can fire before the controller is ready, and adding a
  /// source before the style has loaded fails, so this is retried by a timer
  /// started in onMapCreated and again on every camera idle.
  Future<void> _ensureLayers() async {
    final controller = _mapController;
    if (controller == null) return;
    // Touching a style that is still loading fails on the native side, so every
    // style change waits for the loaded callback instead of poking a timer.
    if (!_styleLoaded) return;
    if (_layersBusy) return;
    if (_placesReady && _radiusSourceReady && _radiusLayersReady) return;
    _layersBusy = true;
    try {
      if (!_placesReady) {
        final overlay = _placesOverlay ??= PlacesOverlay(controller);
        try {
          await overlay.install();
          _placesReady = overlay.installed;
        } catch (error) {
          debugPrint('Could not install the places layer: $error');
        }
      }

      if (!_radiusSourceReady) {
        try {
          await controller.addGeoJsonSource(_radiusSourceId, _emptyCollection);
          _radiusSourceReady = true;
        } catch (error) {
          debugPrint('Could not add the radius source: $error');
        }
      }

      if (_radiusSourceReady && !_radiusLayersReady) {
        try {
          await controller.addFillLayer(
            _radiusSourceId,
            _radiusFillLayerId,
            const ml.FillLayerProperties(
              fillColor: '#54E0B2',
              fillOpacity: 0.22,
            ),
          );
          await controller.addLineLayer(
            _radiusSourceId,
            _radiusLineLayerId,
            const ml.LineLayerProperties(
              lineColor: '#171428',
              lineWidth: 2,
              lineOpacity: 0.75,
            ),
          );
          _radiusLayersReady = true;
        } catch (error) {
          debugPrint('Could not add the radius layers: $error');
        }
      }
    } finally {
      _layersBusy = false;
    }

    if (_placesReady || _radiusSourceReady) {
      await _updateAlarmLayers();
      await _refreshPlaces();
    }
  }

  void _startLayerRetry() {
    _layerRetryTimer?.cancel();
    var attempts = 0;
    _layerRetryTimer =
        Timer.periodic(const Duration(milliseconds: 700), (timer) async {
      attempts++;
      if (!mounted) {
        timer.cancel();
        _layerRetryTimer = null;
        return;
      }
      if (_placesReady && _radiusSourceReady && _radiusLayersReady) {
        timer.cancel();
        _layerRetryTimer = null;
        return;
      }
      await _ensureLayers();
      if (attempts >= 40) {
        timer.cancel();
        _layerRetryTimer = null;
      }
    });
  }

  Future<void> _updateScreenMarkers() async {
    final controller = _mapController;
    if (controller == null) return;
    // A projection already in flight would swallow this call and leave the pin
    // where it was. Mark the markers dirty instead, and let the running pass
    // project them again once it finishes, so the newest camera wins.
    if (_projecting) {
      _markersDirty = true;
      return;
    }
    _projecting = true;
    try {
      do {
        _markersDirty = false;
        Offset? destinationScreen;
        Offset? currentScreen;
        final destination = _destination;
        if (destination != null) {
          final point = await controller.toScreenLocation(
            ml.LatLng(destination.latitude, destination.longitude),
          );
          destinationScreen = Offset(point.x.toDouble(), point.y.toDouble());
        }
        final current = _currentPosition;
        if (current != null) {
          final point = await controller.toScreenLocation(
            ml.LatLng(current.latitude, current.longitude),
          );
          currentScreen = Offset(point.x.toDouble(), point.y.toDouble());
        }
        if (!mounted) return;
        setState(() {
          _destinationScreen = destinationScreen;
          _currentScreen = currentScreen;
        });
      } while (_markersDirty && mounted);
    } catch (error) {
      debugPrint('Could not place the map markers: $error');
    } finally {
      _projecting = false;
    }
  }

  Future<void> _promptLocationServices() async {
    if (_locationPromptShown || !mounted) return;
    _locationPromptShown = true;
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.location_off_outlined,
            color: BrandColors.midnight),
        title: const Text('خدمة الموقع مقفولة'),
        content: const Text(
          'التطبيق محتاج خدمة الموقع عشان يعرف مكانك ويحسب المسافة للوجهة. افتح إعدادات الموقع وفعّلها، وبعدين ارجع للتطبيق.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('بعدين'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('افتح الإعدادات'),
          ),
        ],
      ),
    );
    _locationPromptShown = false;
    if (openSettings == true) {
      try {
        await Geolocator.openLocationSettings();
      } catch (error) {
        debugPrint('Could not open the location settings: $error');
      }
    }
  }

  void _handleCameraMove() {
    if (!_isFollowingLocation || _isProgrammaticMove) {
      // The pin and the current-location icon are widgets placed from a
      // projected point, so they have to be reprojected on every camera move,
      // not only when the map comes to rest, or they drift with the map.
      unawaited(_updateScreenMarkers());
      return;
    }
    final camera = _mapController?.cameraPosition;
    if (camera == null) return;
    final reference = _lastFollowTarget ?? _currentPosition;
    if (reference == null) return;
    if (_lastFollowTarget == null && DateTime.now().isBefore(_followGraceUntil)) {
      return;
    }
    final moved = LocationService.calculateDistance(
      reference,
      ll.LatLng(camera.target.latitude, camera.target.longitude),
    );
    if (moved > 40) {
      setState(() => _isFollowingLocation = false);
    }
    unawaited(_updateScreenMarkers());
  }

  Future<void> _handleCameraIdle() async {
    final camera = _mapController?.cameraPosition;
    if (camera != null) {
      _saveMapView(
        ll.LatLng(camera.target.latitude, camera.target.longitude),
        camera.zoom,
      );
    }
    _isProgrammaticMove = false;
    await _ensureLayers();
    await _refreshPlaces();
    await _updateScreenMarkers();
  }

  Future<void> _refreshPlaces() async {
    final overlay = _placesOverlay;
    final controller = _mapController;
    if (overlay == null || controller == null || !_placesReady) return;
    try {
      final bounds = await controller.getVisibleRegion();
      await overlay.refresh(bounds: bounds, zoom: _currentZoom);
    } catch (error) {
      debugPrint('Could not refresh the places layer: $error');
    }
  }

  Future<void> _updateAlarmLayers() async {
    final controller = _mapController;
    if (controller == null) return;
    final destination = _destination;
    final radius = _alarmDistanceMeters;

    if (_radiusSourceReady) {
      try {
        await controller.setGeoJsonSource(
          _radiusSourceId,
          destination != null && radius != null
              ? _circlePolygon(destination, radius)
              : _emptyCollection,
        );
      } catch (error) {
        debugPrint('Could not draw the alarm radius: $error');
      }
    }

    try {
      await controller.clearCircles();
      if (destination != null) {
        await controller.addCircle(
          ml.CircleOptions(
            geometry: ml.LatLng(destination.latitude, destination.longitude),
            circleRadius: 8,
            circleColor: '#171428',
            circleStrokeColor: '#FFFFFF',
            circleStrokeWidth: 2,
          ),
        );
      }
      final current = _currentPosition;
      if (current != null) {
        await controller.addCircle(
          ml.CircleOptions(
            geometry: ml.LatLng(current.latitude, current.longitude),
            circleRadius: 7,
            circleColor: '#54E0B2',
            circleStrokeColor: '#171428',
            circleStrokeWidth: 2,
          ),
        );
      }
    } catch (error) {
      debugPrint('Could not update the alarm overlay: $error');
    }
    await _updateScreenMarkers();
  }

  Future<void> _moveCamera(ll.LatLng target, double zoom) async {
    final controller = _mapController;
    if (controller == null) return;
    _isProgrammaticMove = true;
    _lastFollowTarget = target;
    _followGraceUntil = DateTime.now().add(const Duration(seconds: 3));
    try {
      await controller.animateCamera(
        ml.CameraUpdate.newLatLngZoom(
          ml.LatLng(target.latitude, target.longitude),
          zoom,
        ),
      );
    } catch (error) {
      _isProgrammaticMove = false;
      debugPrint('Could not move the map camera: $error');
    }
  }

  Future<void> _handleMapClick(ml.LatLng latLng) async {
    setState(() {
      _destination = ll.LatLng(latLng.latitude, latLng.longitude);
    });
    await _updateAlarmLayers();
    // Place the pin at the tapped point straight away, without waiting for a
    // camera event, so a tap always shows where it landed.
    await _updateScreenMarkers();
  }

  Future<void> _handleMapLongClick(ml.LatLng latLng) async {
    await _selectDestination(ll.LatLng(latLng.latitude, latLng.longitude));
  }

  Future<void> _handleSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || _isSearching) return;
    setState(() => _isSearching = true);
    final results = await PlaceSearchService.search(
      trimmed,
      near: _currentPosition,
    );
    if (!mounted) return;
    setState(() => _isSearching = false);
    if (results.isEmpty) {
      _showMessage('لم يتم العثور على المكان.');
      return;
    }
    final place = results.first;
    setState(() => _destination = place.location);
    await _updateAlarmLayers();
    await _moveCamera(place.location, 13);
    if (!mounted) return;
    _openPlaceDetailsSheet(place.location, initialName: place.displayName);
  }

  Future<void> _selectDestination(ll.LatLng point) async {
    setState(() => _destination = point);
    await _updateAlarmLayers();

    String? suggestedName;
    final nearest = await PlacesRepository.instance.nearest(
      point,
      maxMeters: 4000,
    );
    if (nearest != null) {
      suggestedName = nearest.displayName;
    }
    if (suggestedName == null || suggestedName.isEmpty) {
      final fetchedName = await LocationService.getPlaceName(point);
      if (fetchedName != null) {
        suggestedName = fetchedName.split(',').first;
      }
    }
    if (!mounted) return;
    _openPlaceDetailsSheet(point, initialName: suggestedName);
  }

  void _openPlaceDetailsSheet(ll.LatLng point, {String? initialName}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _PlaceDetailsSheet(
        initialName: initialName ?? widget.initialAlarm?.name ?? '',
        initialDistanceMeters: _alarmDistanceMeters,
        onDistanceChanged: (meters) {
          if (!mounted) return;
          setState(() => _alarmDistanceMeters = meters);
          unawaited(_updateAlarmLayers());
        },
        onSave: (name, distanceMeters) {
          final alarm = TravelAlarm(
            id: widget.initialAlarm?.id ??
                DateTime.now().microsecondsSinceEpoch.toString(),
            name: name,
            latitude: point.latitude,
            longitude: point.longitude,
            triggerDistanceMeters: distanceMeters,
          );
          Navigator.of(context).pop();
          Navigator.of(context).pop(alarm);
        },
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Map<String, dynamic> _circlePolygon(ll.LatLng center, double radiusMeters) {
    const segments = 48;
    const metersPerDegree = 111320.0;
    final longitudeScale =
        math.cos(center.latitude * math.pi / 180).abs().clamp(0.01, 1.0).toDouble();
    final ring = <List<double>>[];
    for (var index = 0; index <= segments; index++) {
      final angle = 2 * math.pi * index / segments;
      final latitude = center.latitude +
          (radiusMeters * math.sin(angle)) / metersPerDegree;
      final longitude = center.longitude +
          (radiusMeters * math.cos(angle)) / (metersPerDegree * longitudeScale);
      ring.add(<double>[longitude, latitude]);
    }
    return <String, dynamic>{
      'type': 'FeatureCollection',
      'features': <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'Feature',
          'properties': <String, dynamic>{},
          'geometry': <String, dynamic>{
            'type': 'Polygon',
            'coordinates': <List<List<double>>>[ring],
          },
        },
      ],
    };
  }

  Widget _buildAttributionChip() {
    return Material(
      color: Colors.white70,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          unawaited(_locationChannel.invokeMethod<void>('openMapAttribution'));
        },
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(
            '© OpenStreetMap · OpenFreeMap',
            style: TextStyle(
              fontSize: 10,
              color: BrandColors.midnight,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mapCenter = _mapProviderDisclosureAccepted && _hasRestoredMapView
        ? _savedMapCenter ?? _currentPosition ?? _destination
        : null;

    return Scaffold(
      body: Stack(
        children: [
          if (mapCenter == null)
            const Center(child: CircularProgressIndicator())
          else
            ml.MapLibreMap(
              styleString: _styleUrl,
              initialCameraPosition: ml.CameraPosition(
                target: ml.LatLng(mapCenter.latitude, mapCenter.longitude),
                zoom: _savedMapCenter == null ? 13 : _savedMapZoom,
              ),
              trackCameraPosition: true,
              attributionButtonPosition:
                  ml.AttributionButtonPosition.bottomLeft,
              onMapCreated: _handleMapCreated,
              onStyleLoadedCallback: _handleStyleLoaded,
              onCameraMove: (camera) => _handleCameraMove(),
              onCameraIdle: _handleCameraIdle,
              // The map view hit-tests every tap. Without this, a tap that lands
              // on one of our village names (or on any other rendered feature)
              // is reported as a feature tap and never reaches onMapClick, so
              // tapping a name would not set the place.
              featureTapsTriggersMapClick: true,
              onMapClick: (point, latLng) => _handleMapClick(latLng),
              onMapLongClick: (point, latLng) => _handleMapLongClick(latLng),
            ),
          if (mapCenter != null)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: CustomSearchBar(
                  controller: _searchController,
                  onSearch: _handleSearch,
                ),
              ),
            ),
          if (_destinationScreen != null)
            Positioned(
              left: _destinationScreen!.dx - 20,
              top: _destinationScreen!.dy - 40,
              child: const IgnorePointer(
                child: Icon(
                  Icons.location_on,
                  color: BrandColors.midnight,
                  size: 40,
                ),
              ),
            ),
          if (_currentScreen != null)
            Positioned(
              left: _currentScreen!.dx - 15,
              top: _currentScreen!.dy - 15,
              child: const IgnorePointer(
                child: Icon(
                  Icons.my_location,
                  color: BrandColors.mint,
                  size: 30,
                ),
              ),
            ),
          if (_isSearching)
            const Positioned(
              top: 100,
              left: 0,
              right: 0,
              child: Center(child: CircularProgressIndicator()),
            ),
          if (mapCenter != null)
            Positioned(
              left: 8,
              bottom: 8,
              child: _buildAttributionChip(),
            ),
        ],
      ),
      floatingActionButton: mapCenter == null
          ? null
          : FloatingActionButton(
              heroTag: 'myLocation',
              onPressed: () {
                final location = _currentPosition ?? _savedMapCenter;
                if (location != null) {
                  setState(() => _isFollowingLocation = true);
                  _moveCamera(location, 15);
                }
              },
              child: const Icon(Icons.gps_fixed),
            ),
    );
  }
}

class _PlaceDetailsSheet extends StatefulWidget {
  const _PlaceDetailsSheet({
    required this.initialName,
    required this.initialDistanceMeters,
    required this.onDistanceChanged,
    required this.onSave,
  });

  final String initialName;
  final double? initialDistanceMeters;
  final void Function(double? meters) onDistanceChanged;
  final void Function(String name, double distanceMeters) onSave;

  @override
  State<_PlaceDetailsSheet> createState() => _PlaceDetailsSheetState();
}

class _PlaceDetailsSheetState extends State<_PlaceDetailsSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _distanceController;
  late _DistanceUnit _unit;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    final initialDistance = widget.initialDistanceMeters;
    if (initialDistance != null && initialDistance < 1000) {
      _unit = _DistanceUnit.meters;
      _distanceController = TextEditingController(
        text: initialDistance.toStringAsFixed(0),
      );
    } else {
      _unit = _DistanceUnit.kilometers;
      _distanceController = TextEditingController(
        text: initialDistance == null
            ? ''
            : (initialDistance / 1000).toStringAsFixed(1),
      );
    }

    _distanceController.addListener(_updateDistance);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _distanceController.dispose();
    super.dispose();
  }

  void _updateDistance() {
    final distVal = double.tryParse(_distanceController.text);
    if (distVal == null || distVal <= 0 || !distVal.isFinite) {
      widget.onDistanceChanged(null);
      return;
    }
    final meters = _unit == _DistanceUnit.kilometers ? distVal * 1000 : distVal;
    widget.onDistanceChanged(meters);
  }

  void _submit() {
    final name = _nameController.text.trim();
    final distVal = double.tryParse(_distanceController.text);
    if (name.isEmpty || distVal == null || distVal <= 0 || !distVal.isFinite)
      return;

    final meters = _unit == _DistanceUnit.kilometers ? distVal * 1000 : distVal;
    widget.onSave(name, meters);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
        top: 20,
        left: 20,
        right: 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'تفاصيل المكان',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'اسم المكان',
              hintText: 'مثال: المنزل، العمل...',
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _distanceController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                        RegExp(r'[0-9]*\.?[0-9]*')),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'التنبيه قبل الوصول بـ',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<_DistanceUnit>(
                segments: const [
                  ButtonSegment(
                      value: _DistanceUnit.meters, label: Text('متر')),
                  ButtonSegment(
                      value: _DistanceUnit.kilometers, label: Text('كم')),
                ],
                selected: {_unit},
                onSelectionChanged: (selection) {
                  final currentValue =
                      double.tryParse(_distanceController.text);
                  final meters = currentValue == null
                      ? null
                      : _unit == _DistanceUnit.kilometers
                          ? currentValue * 1000
                          : currentValue;
                  setState(() {
                    _unit = selection.first;
                    if (meters != null) {
                      final converted = _unit == _DistanceUnit.kilometers
                          ? meters / 1000
                          : meters;
                      _distanceController.text = converted
                          .toStringAsFixed(
                            _unit == _DistanceUnit.kilometers ? 2 : 0,
                          )
                          .replaceFirst(RegExp(r'\.?0+$'), '');
                    }
                  });
                  _updateDistance();
                },
              ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _submit,
            child: const Text('حفظ المكان'),
          ),
        ],
      ),
    );
  }
}
