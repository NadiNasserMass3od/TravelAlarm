import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibration/vibration.dart';

class AlarmService {
  static const _channel = MethodChannel('com.nadi.travel_alarm/ringtone');
  static const _vibrationKey = 'alarm_vibration_enabled';
  static Timer? _vibrationTimer;
  static bool _vibrationEnabled = true;
  static final StreamController<void> _notificationStopRequests =
      StreamController<void>.broadcast();

  static Stream<void> get notificationStopRequests =>
      _notificationStopRequests.stream;

  static void initializeNotificationActions() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stopAlarmFromNotification') {
        _notificationStopRequests.add(null);
      }
    });
  }

  static Future<bool> loadVibrationEnabled() async {
    try {
      _vibrationEnabled =
          await SharedPreferencesAsync().getBool(_vibrationKey) ?? true;
    } catch (error) {
      debugPrint('Could not read vibration setting: $error');
    }
    return _vibrationEnabled;
  }

  static Future<void> setVibrationEnabled(bool enabled) async {
    _vibrationEnabled = enabled;
    try {
      await SharedPreferencesAsync().setBool(_vibrationKey, enabled);
      if (!enabled) await Vibration.cancel();
    } catch (error) {
      debugPrint('Could not save vibration setting: $error');
    }
  }

  static Future<Map<String, String>?> getRingtoneInfo() async {
    try {
      final result =
          await _channel.invokeMapMethod<String, String>('getRingtoneInfo');
      return result;
    } catch (error) {
      debugPrint('Could not read the selected ringtone: $error');
      return null;
    }
  }

  static Future<Map<String, String>?> selectRingtone() async {
    try {
      final result =
          await _channel.invokeMapMethod<String, String>('selectRingtone');
      return result;
    } catch (error) {
      debugPrint('Could not open the ringtone picker: $error');
      return null;
    }
  }

  static Future<void> previewRingtone() async {
    try {
      await _channel.invokeMethod<void>('previewRingtone');
    } catch (error) {
      debugPrint('Could not preview the selected ringtone: $error');
    }
  }

  static Future<void> startAlarm() async {
    await stopAlarm();
    try {
      await _channel.invokeMethod<void>('playRingtone');
    } catch (error) {
      debugPrint('Could not play the selected ringtone: $error');
    }
    _vibrationTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _vibrate(),
    );
    await _vibrate();
  }

  static Future<void> _vibrate() async {
    if (!_vibrationEnabled) return;
    try {
      if (await Vibration.hasVibrator()) {
        await Vibration.vibrate(duration: 1200);
      }
    } catch (error) {
      debugPrint('Alarm feedback failed: $error');
    }
  }

  static Future<void> stopAlarm() async {
    _vibrationTimer?.cancel();
    _vibrationTimer = null;
    try {
      await _channel.invokeMethod<void>('stopRingtone');
    } catch (error) {
      debugPrint('Could not stop the ringtone: $error');
    }
    try {
      await Vibration.cancel();
    } catch (error) {
      debugPrint('Could not stop vibration: $error');
    }
  }
}
