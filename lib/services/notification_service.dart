import 'package:flutter/services.dart';

class NotificationService {
  static const MethodChannel _channel =
      MethodChannel('com.nadi.travel_alarm/notifications');

  static Future<bool> requestPermission() async {
    return await _channel.invokeMethod<bool>('requestPermission') ?? false;
  }

  static Future<void> openSettings() {
    return _channel.invokeMethod<void>('openSettings');
  }

  static Future<bool> canUseFullScreenIntent() async {
    return await _channel.invokeMethod<bool>('canUseFullScreenIntent') ?? false;
  }

  static Future<bool> requestFullScreenIntentAccess() async {
    return await _channel.invokeMethod<bool>(
          'requestFullScreenIntentAccess',
        ) ??
        false;
  }

  static Future<void> updateTrackingNotification({
    required String title,
    required String text,
  }) {
    return _channel.invokeMethod<void>(
      'updateTrackingNotification',
      {'title': title, 'text': text},
    );
  }

  static Future<void> clearTrackingNotification() {
    return _channel.invokeMethod<void>('clearTrackingNotification');
  }

  static Future<void> clearArrivalNotification() {
    return _channel.invokeMethod<void>('clearArrivalNotification');
  }
}
