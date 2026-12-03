import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/travel_alarm.dart';
import 'alarm_service.dart';
import 'location_service.dart';
import 'notification_service.dart';

class TravelAlarmController extends ChangeNotifier {
  static const _alarmsKey = 'travel_alarms';
  static const _locationConsentKey =
      'background_location_disclosure_accepted_v1';
  static const _trackingRetryInterval = Duration(seconds: 30);
  static const _pausedMessage =
      'المنبّه واقف مؤقتًا: الموقع مقفول. شغّل الموقع والمنبّه هيكمّل لوحده.';

  final SharedPreferencesAsync _preferences = SharedPreferencesAsync();
  final List<TravelAlarm> _alarms = [];
  StreamSubscription<Position>? _positionSubscription;
  StreamSubscription<void>? _notificationStopSubscription;
  StreamSubscription<ServiceStatus>? _serviceStatusSubscription;
  Timer? _notificationRefreshTimer;
  Timer? _trackingRetryTimer;
  bool _trackingPaused = false;
  LatLng? _currentPosition;
  bool _isInitialized = false;
  bool _isStartingTracking = false;
  String? _errorMessage;

  List<TravelAlarm> get alarms => List.unmodifiable(_alarms);
  bool get isInitialized => _isInitialized;
  bool get isStartingTracking => _isStartingTracking;
  String? get errorMessage => _errorMessage;

  Future<void> initialize() async {
    AlarmService.initializeNotificationActions();
    _notificationStopSubscription ??=
        AlarmService.notificationStopRequests.listen((_) {
      unawaited(_stopAllRingingAlarms());
    });
    await AlarmService.loadVibrationEnabled();
    try {
      final hasLocationConsent =
          await _preferences.getBool(_locationConsentKey) ?? false;
      final storedAlarms = await _preferences.getString(_alarmsKey);
      if (storedAlarms != null) {
        final decoded = jsonDecode(storedAlarms) as List<dynamic>;
        _alarms
          ..clear()
          ..addAll(
            decoded.map(
              (entry) {
                final alarm =
                    TravelAlarm.fromJson(entry as Map<String, dynamic>);
                if (alarm.isEnabled && !hasLocationConsent) {
                  return alarm.copyWith(isEnabled: false, isRinging: false);
                }
                return alarm;
              },
            ),
          );
        if (!hasLocationConsent && _alarms.any((alarm) => !alarm.isEnabled)) {
          await _persistAlarms();
        }
      }
    } catch (error) {
      _errorMessage = 'تعذّر تحميل الأماكن المحفوظة.';
      debugPrint('Could not load saved travel alarms: $error');
    }

    _isInitialized = true;
    notifyListeners();

    if (_alarms.isNotEmpty) {
      try {
        await _refreshCurrentPosition();
      } catch (error) {
        _errorMessage = 'اسمح للتطبيق بالموقع لعرض المسافات.';
        debugPrint('Could not get the initial device location: $error');
        notifyListeners();
      }
      if (_alarms.any((alarm) => alarm.isEnabled)) {
        await _startTrackingIfPossible();
      }
    }
  }

  double? distanceTo(TravelAlarm alarm) {
    final position = _currentPosition;
    if (position == null) return null;
    return LocationService.calculateDistance(
      position,
      alarm.location,
    );
  }

  Future<void> saveAlarm(TravelAlarm alarm) async {
    final index = _alarms.indexWhere((saved) => saved.id == alarm.id);
    final wasRinging = index != -1 && _alarms[index].isRinging;
    if (index == -1) {
      _alarms.add(alarm);
    } else {
      _alarms[index] = alarm.copyWith(isEnabled: false, isRinging: false);
    }
    await _persistAlarms();
    if (wasRinging && !_alarms.any((saved) => saved.isRinging)) {
      await AlarmService.stopAlarm();
    }
    if (!_alarms.any((saved) => saved.isEnabled)) {
      await _stopPositionUpdates();
    } else {
      unawaited(_updateTrackingNotification());
    }
    if (_currentPosition == null) {
      try {
        await _refreshCurrentPosition();
      } catch (error) {
        _errorMessage = 'اسمح للتطبيق بالموقع لعرض المسافات.';
        debugPrint('Could not refresh location after saving an alarm: $error');
      }
    }
    notifyListeners();
  }

  Future<void> deleteAlarm(String id) async {
    _alarms.removeWhere((alarm) => alarm.id == id);
    await _persistAlarms();
    if (!_alarms.any((alarm) => alarm.isRinging)) {
      await AlarmService.stopAlarm();
    }
    if (!_alarms.any((alarm) => alarm.isEnabled)) {
      await _stopPositionUpdates();
    } else {
      unawaited(_updateTrackingNotification());
    }
    notifyListeners();
  }

  Future<void> setAlarmEnabled(String id, bool isEnabled) async {
    final index = _alarms.indexWhere((alarm) => alarm.id == id);
    if (index == -1) return;

    _errorMessage = null;
    if (isEnabled) {
      _isStartingTracking = true;
      notifyListeners();
      try {
        await _refreshCurrentPosition();
      } catch (error) {
        _isStartingTracking = false;
        _errorMessage = 'اسمح للتطبيق بالموقع لتشغيل المنبّه.';
        debugPrint('Could not start travel alarm: $error');
        notifyListeners();
        return;
      }
    }

    final alarm = _alarms[index];
    _alarms[index] = alarm.copyWith(
      isEnabled: isEnabled,
      isRinging: isEnabled ? alarm.isRinging : false,
    );
    _isStartingTracking = false;
    await _persistAlarms();

    if (isEnabled) {
      await _startTrackingIfPossible();
    } else {
      if (!_alarms.any((item) => item.isRinging)) {
        await AlarmService.stopAlarm();
      }
      if (!_alarms.any((item) => item.isEnabled)) {
        await _stopPositionUpdates();
      } else {
        unawaited(_updateTrackingNotification());
      }
    }
    notifyListeners();
  }

  Future<void> stopRingingAlarm(String id) async {
    final index = _alarms.indexWhere((alarm) => alarm.id == id);
    if (index == -1) return;
    _alarms[index] = _alarms[index].copyWith(
      isEnabled: false,
      isRinging: false,
    );
    await _persistAlarms();
    await NotificationService.clearArrivalNotification();
    if (!_alarms.any((alarm) => alarm.isRinging)) {
      await AlarmService.stopAlarm();
    }
    if (!_alarms.any((alarm) => alarm.isEnabled)) {
      await _stopPositionUpdates();
    } else {
      unawaited(_updateTrackingNotification());
    }
    notifyListeners();
  }

  Future<void> _stopAllRingingAlarms() async {
    var changed = false;
    for (var index = 0; index < _alarms.length; index++) {
      if (!_alarms[index].isRinging) continue;
      _alarms[index] = _alarms[index].copyWith(
        isEnabled: false,
        isRinging: false,
      );
      changed = true;
    }
    await AlarmService.stopAlarm();
    await NotificationService.clearArrivalNotification();
    if (changed) await _persistAlarms();
    if (!_alarms.any((alarm) => alarm.isEnabled)) {
      await _stopPositionUpdates();
    } else {
      unawaited(_updateTrackingNotification());
    }
    notifyListeners();
  }

  Future<void> _refreshCurrentPosition() async {
    final position = await LocationService.getCurrentLocation();
    _currentPosition = position;
    notifyListeners();
  }

  void _listenForPositionUpdates() {
    if (_positionSubscription != null) return;
    _trackingPaused = false;
    _watchLocationServiceState();
    final notification = _trackingNotificationContent();
    _notificationRefreshTimer ??= Timer.periodic(
      const Duration(seconds: 15),
      (_) {
        if (_positionSubscription == null) {
          unawaited(_retryTracking());
        }
        unawaited(_updateTrackingNotification());
      },
    );
    _positionSubscription = LocationService.getPositionStream(
      notificationTitle: notification.title,
      notificationText: notification.text,
    ).listen(
      _onPosition,
      onError: (Object error) {
        debugPrint('Travel alarm location stream failed: $error');
        _pauseTracking();
      },
      cancelOnError: true,
    );
  }

  /// True while the phone is ready to be tracked: permission granted and the
  /// location service switched on.
  Future<bool> _canTrack() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return false;
      }
      return await Geolocator.isLocationServiceEnabled();
    } catch (error) {
      debugPrint('Could not read the location state: $error');
      return false;
    }
  }

  /// Starts tracking when the phone allows it. When it does not, the alarms
  /// stay switched on and tracking resumes by itself once the phone is back.
  Future<void> _startTrackingIfPossible() async {
    if (!_alarms.any((alarm) => alarm.isEnabled)) {
      await _stopPositionUpdates();
      return;
    }
    if (!await _canTrack()) {
      _pauseTracking();
      return;
    }
    _trackingPaused = false;
    if (_errorMessage == _pausedMessage) {
      _errorMessage = null;
    }
    _trackingRetryTimer?.cancel();
    _trackingRetryTimer = null;
    if (_currentPosition == null) {
      try {
        await _refreshCurrentPosition();
      } catch (error) {
        debugPrint('Could not read the current location: $error');
      }
    }
    _listenForPositionUpdates();
    unawaited(_updateTrackingNotification());
    notifyListeners();
  }

  /// Stops the position stream but keeps the alarms switched on, so the alarm
  /// is not lost when the phone loses its location for a while.
  void _pauseTracking() {
    final subscription = _positionSubscription;
    _positionSubscription = null;
    if (subscription != null) {
      unawaited(subscription.cancel());
    }
    _notificationRefreshTimer?.cancel();
    _notificationRefreshTimer = null;
    if (!_alarms.any((alarm) => alarm.isEnabled)) {
      return;
    }
    _trackingPaused = true;
    _errorMessage = _pausedMessage;
    _watchLocationServiceState();
    _trackingRetryTimer ??= Timer.periodic(
      _trackingRetryInterval,
      (_) => unawaited(_retryTracking()),
    );
    unawaited(_updateTrackingNotification());
    notifyListeners();
  }

  Future<void> _retryTracking() async {
    if (!_alarms.any((alarm) => alarm.isEnabled)) {
      await _stopPositionUpdates();
      return;
    }
    if (_positionSubscription != null) return;
    if (!await _canTrack()) return;
    await _startTrackingIfPossible();
  }

  void _watchLocationServiceState() {
    if (_serviceStatusSubscription != null) return;
    try {
      _serviceStatusSubscription =
          Geolocator.getServiceStatusStream().listen(
        (status) {
          if (status == ServiceStatus.enabled) {
            unawaited(_retryTracking());
          } else if (_positionSubscription != null) {
            _pauseTracking();
          }
        },
        onError: (Object error) {
          debugPrint('Location service state stream failed: $error');
        },
      );
    } catch (error) {
      debugPrint('Could not watch the location service state: $error');
    }
  }

  /// Called when the app comes back to the foreground: the phone may have got
  /// its location back while the app was away.
  Future<void> resumeTrackingIfNeeded() async {
    if (!_alarms.any((alarm) => alarm.isEnabled)) return;
    if (_positionSubscription != null) return;
    await _retryTracking();
  }

  void _onPosition(Position position) {
    final currentPosition = LatLng(position.latitude, position.longitude);
    _currentPosition = currentPosition;
    final wasAlreadyRinging = _alarms.any((alarm) => alarm.isRinging);
    var shouldStartRinging = false;
    for (var index = 0; index < _alarms.length; index++) {
      final alarm = _alarms[index];
      if (!alarm.isEnabled || alarm.isRinging) continue;
      final distance = LocationService.calculateDistance(
        currentPosition,
        alarm.location,
      );
      if (distance <= alarm.triggerDistanceMeters) {
        _alarms[index] = alarm.copyWith(isRinging: true);
        shouldStartRinging = true;
      }
    }
    if (shouldStartRinging && !wasAlreadyRinging) {
      AlarmService.startAlarm();
    }
    if (shouldStartRinging) {
      _persistAlarms();
    }
    unawaited(_updateTrackingNotification());
    notifyListeners();
  }

  Future<void> _stopPositionUpdates() async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    await _serviceStatusSubscription?.cancel();
    _serviceStatusSubscription = null;
    _trackingRetryTimer?.cancel();
    _trackingRetryTimer = null;
    _trackingPaused = false;
    _notificationRefreshTimer?.cancel();
    _notificationRefreshTimer = null;
    try {
      await NotificationService.clearTrackingNotification();
      await NotificationService.clearArrivalNotification();
    } catch (error) {
      debugPrint('Could not clear travel tracking notification: $error');
    }
  }

  Future<void> _updateTrackingNotification() async {
    final notification = _trackingNotificationContent();
    try {
      await NotificationService.updateTrackingNotification(
        title: notification.title,
        text: notification.text,
      );
    } catch (error) {
      debugPrint('Could not update travel tracking notification: $error');
    }
  }

  ({String title, String text}) _trackingNotificationContent() {
    if (_trackingPaused) {
      return (
        title: 'صحّيني — المتابعة واقفة',
        text: 'شغّل الموقع والمنبّه هيكمّل لوحده'
      );
    }
    final activeAlarms = _alarms.where((alarm) => alarm.isEnabled).toList();
    if (activeAlarms.isEmpty) {
      return (title: 'صحّيني نشط', text: 'نتابع موقعك أثناء الرحلة');
    }

    final alarmsNotReached =
        activeAlarms.where((alarm) => !alarm.isRinging).toList();
    final candidates =
        alarmsNotReached.isEmpty ? activeAlarms : alarmsNotReached;
    candidates.sort(
      (first, second) => (distanceTo(first) ?? double.infinity)
          .compareTo(distanceTo(second) ?? double.infinity),
    );
    final alarm = candidates.first;
    final distance = distanceTo(alarm);
    if (alarm.isRinging) {
      return (
        title: 'صحّيني • ${alarm.name}',
        text: 'وصلت إلى نطاق التنبيه',
      );
    }
    if (distance == null) {
      return (
        title: 'صحّيني • ${alarm.name}',
        text: 'نتابع المسافة إلى وجهتك',
      );
    }
    return (
      title: 'الوجهة: ${alarm.name}',
      text: 'المتبقي ${_formatDistance(distance)} قبل الوصول',
    );
  }

  String _formatDistance(double meters) {
    if (meters < 1000) return '${meters.round()} متر';
    return '${(meters / 1000).toStringAsFixed(1)} كم';
  }

  Future<void> _persistAlarms() async {
    try {
      await _preferences.setString(
        _alarmsKey,
        jsonEncode(_alarms.map((alarm) => alarm.toJson()).toList()),
      );
    } catch (error) {
      _errorMessage = 'تعذّر حفظ القائمة. حاول مرة تانية.';
      debugPrint('Could not save travel alarms: $error');
      notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(_notificationStopSubscription?.cancel());
    unawaited(_stopPositionUpdates());
    AlarmService.stopAlarm();
    super.dispose();
  }
}
