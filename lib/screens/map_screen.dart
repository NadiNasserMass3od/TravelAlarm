import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/travel_alarm.dart';
import '../services/location_service.dart';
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
  static const _lastMapLatitudeKey = 'last_map_latitude';
  static const _lastMapLongitudeKey = 'last_map_longitude';
  static const _lastMapZoomKey = 'last_map_zoom';
  static const _mapProviderDisclosureKey = 'map_provider_disclosure_accepted';

  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  final SharedPreferencesAsync _preferences = SharedPreferencesAsync();
  late final NetworkTileProvider _tileProvider = NetworkTileProvider(
    cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(
      maxCacheSize: 512 * 1024 * 1024,
    ),
  );

  Timer? _mapSaveTimer;
  StreamSubscription<Position>? _mapLocationSubscription;
  LatLng? _currentPosition;
  LatLng? _savedMapCenter;
  LatLng? _destination;
  double _savedMapZoom = 13;
  double? _alarmDistanceMeters = 2000;
  bool _hasRestoredMapView = false;
  bool _isMapReady = false;
  bool _isSearching = false;
  bool _isFollowingLocation = true;
  bool _mapProviderDisclosureAccepted = false;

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
                'لعرض الخريطة، يتصل «صحّيني» بخدمة OpenStreetMap ويرسل طلبات لمربعات المنطقة الظاهرة. عند تمركز الخريطة على موقعك، قد تكشف هذه الطلبات المنطقة المحيطة بك، كما يتلقى مزود الخريطة عنوان IP. لا يرسل التطبيق إحداثيات GPS الدقيقة أو وجهاتك المحفوظة إلى مزود الخريطة. وإذا لم يجد البحث نتيجة محلية، قد يرسل نص البحث إلى Nominatim أو Photon. هل تريد المتابعة؟',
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
        setState(() {
          _currentPosition = LatLng(position.latitude, position.longitude);
        });
        if (_isFollowingLocation && _isMapReady) {
          _mapController.move(_currentPosition!, _mapController.camera.zoom);
        }
      },
      onError: (Object error) {
        debugPrint('Map location updates failed: $error');
      },
    );
  }

  @override
  void dispose() {
    _mapSaveTimer?.cancel();
    _mapLocationSubscription?.cancel();
    _searchController.dispose();
    super.dispose();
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
        _savedMapCenter = LatLng(latitude, longitude);
        _savedMapZoom = zoom.clamp(2, 18).toDouble();
      }
    } catch (error) {
      debugPrint('Could not restore last map view: $error');
    } finally {
      if (mounted) setState(() => _hasRestoredMapView = true);
    }
  }

  void _saveMapView(MapCamera camera) {
    _mapSaveTimer?.cancel();
    _mapSaveTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        await _preferences.setDouble(
            _lastMapLatitudeKey, camera.center.latitude);
        await _preferences.setDouble(
            _lastMapLongitudeKey, camera.center.longitude);
        await _preferences.setDouble(_lastMapZoomKey, camera.zoom);
        _savedMapCenter = camera.center;
        _savedMapZoom = camera.zoom;
      } catch (error) {
        debugPrint('Could not save map view: $error');
      }
    });
  }

  Future<void> _loadCurrentLocation() async {
    try {
      final location = await LocationService.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _currentPosition = location;
      });
    } catch (error) {
      debugPrint('Could not fetch location: $error');
    }
  }

  Future<void> _handleSearch(String query) async {
    if (query.trim().isEmpty || _isSearching) return;
    setState(() => _isSearching = true);
    final result = await LocationService.searchPlace(
      query.trim(),
      near: _currentPosition,
    );
    if (!mounted) return;
    setState(() {
      _isSearching = false;
      _destination = result;
    });
    if (result != null) {
      _mapController.move(result, 14);
      _openPlaceDetailsSheet(result, initialName: query.trim());
    } else {
      _showMessage('لم يتم العثور على المكان.');
    }
  }

  void _selectDestination(LatLng point) async {
    setState(() => _destination = point);

    final fetchedName = await LocationService.getPlaceName(point);
    if (!mounted) return;

    String? suggestedName;
    if (fetchedName != null) {
      suggestedName = fetchedName.split(',').first;
    }

    _openPlaceDetailsSheet(point, initialName: suggestedName);
  }

  void _openPlaceDetailsSheet(LatLng point, {String? initialName}) {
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
          if (mounted) setState(() => _alarmDistanceMeters = meters);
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
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: mapCenter,
                initialZoom: _savedMapCenter == null ? 13 : _savedMapZoom,
                maxZoom: 18,
                onMapReady: () {
                  _isMapReady = true;
                  _saveMapView(_mapController.camera);
                  final position = _currentPosition;
                  if (_isFollowingLocation && position != null) {
                    _mapController.move(position, _mapController.camera.zoom);
                  }
                },
                onTap: (_, point) {
                  setState(() => _destination = point);
                },
                onPositionChanged: (camera, hasGesture) {
                  _saveMapView(camera);
                  if (hasGesture && _isFollowingLocation) {
                    setState(() => _isFollowingLocation = false);
                  }
                },
                onLongPress: (_, point) => _selectDestination(point),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.nadi.travel_alarm',
                  tileProvider: _tileProvider,
                  panBuffer: 0,
                  keepBuffer: 1,
                  tileDisplay: const TileDisplay.instantaneous(),
                ),
                if (_destination != null) ...[
                  if (_alarmDistanceMeters != null)
                    CircleLayer(
                      circles: [
                        CircleMarker(
                          point: _destination!,
                          radius: _alarmDistanceMeters!,
                          useRadiusInMeter: true,
                          color: BrandColors.mint.withValues(alpha: 0.2),
                          borderColor: BrandColors.midnight,
                          borderStrokeWidth: 2,
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _destination!,
                        width: 40,
                        height: 40,
                        child: const Icon(
                          Icons.location_on,
                          color: BrandColors.midnight,
                          size: 40,
                        ),
                      ),
                    ],
                  ),
                ],
                if (_currentPosition != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _currentPosition!,
                        width: 30,
                        height: 30,
                        child: const Icon(
                          Icons.my_location,
                          color: BrandColors.mint,
                          size: 28,
                        ),
                      ),
                    ],
                  ),
                SimpleAttributionWidget(
                  source: const Text('OpenStreetMap contributors'),
                  alignment: Alignment.bottomLeft,
                  backgroundColor: Colors.white70,
                  onTap: () =>
                      const MethodChannel('com.nadi.travel_alarm/location')
                          .invokeMethod<void>('openMapAttribution'),
                ),
              ],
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
          if (_isSearching)
            const Positioned(
              top: 100,
              left: 0,
              right: 0,
              child: Center(child: CircularProgressIndicator()),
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
                  _mapController.move(location, 15);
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
