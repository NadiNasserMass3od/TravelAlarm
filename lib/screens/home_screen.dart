import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/travel_alarm.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../services/travel_alarm_controller.dart';
import '../theme/app_theme.dart';
import 'map_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const _locationConsentKey =
      'background_location_disclosure_accepted_v1';

  late final TravelAlarmController _controller = TravelAlarmController();
  final SharedPreferencesAsync _preferences = SharedPreferencesAsync();
  bool _hasAcceptedLocationDisclosure = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.initialize();
    _loadLocationConsent();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _requestBatteryExemption();
    });
  }

  /// Asks Android once to exempt the app from battery optimisation, so the
  /// location stream keeps running while the screen is off.
  Future<void> _requestBatteryExemption() async {
    try {
      await const MethodChannel('com.nadi.travel_alarm/location')
          .invokeMethod<bool>('requestIgnoreBatteryOptimizations');
    } catch (error) {
      debugPrint('Could not request the battery exemption: $error');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_controller.resumeTrackingIfNeeded());
    }
  }

  Future<void> _addAlarm() async {
    final alarm = await Navigator.of(context).push<TravelAlarm>(
      MaterialPageRoute(builder: (_) => const MapScreen()),
    );
    if (alarm == null) return;
    await _controller.saveAlarm(alarm);
  }

  Future<void> _editAlarm(TravelAlarm alarm) async {
    final updatedAlarm = await Navigator.of(context).push<TravelAlarm>(
      MaterialPageRoute(builder: (_) => MapScreen(initialAlarm: alarm)),
    );
    if (updatedAlarm == null) return;
    await _controller.saveAlarm(updatedAlarm);
  }

  Future<void> _deleteAlarm(TravelAlarm alarm) async {
    final shouldDelete = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('حذف المكان؟'),
            content: Text('حذف "" من القائمة.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('حذف'),
              ),
            ],
          ),
        ) ??
        false;
    if (shouldDelete) await _controller.deleteAlarm(alarm.id);
  }

  Future<void> _toggleAlarm(TravelAlarm alarm, bool enabled) async {
    if (enabled) {
      if (!await _confirmBackgroundLocationUse()) return;
      if (!await _ensureNotificationPermission()) return;
      if (!await _ensureFullScreenAlarmAccess()) return;
    }
    await _controller.setAlarmEnabled(alarm.id, enabled);
    if (!mounted) return;
    final message = _controller.errorMessage;
    if (message != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<bool> _ensureFullScreenAlarmAccess() async {
    try {
      if (await NotificationService.canUseFullScreenIntent()) return true;
    } catch (error) {
      debugPrint('Could not check full-screen alarm access: $error');
      return true;
    }
    if (!mounted) return false;
    final openSettings = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            icon: const Icon(
              Icons.notifications_active_outlined,
              color: BrandColors.midnight,
            ),
            title: const Text('السماح بنافذة المنبّه'),
            content: const Text(
              'اسمح لتطبيق صحّيني بإظهار شاشة إيقاف المنبّه فوق التطبيقات عند الوصول للوجهة.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('فتح الإعدادات'),
              ),
            ],
          ),
        ) ??
        false;
    if (!openSettings) return false;
    try {
      final granted = await NotificationService.requestFullScreenIntentAccess();
      if (granted) return true;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'سيعمل المنبّه، وقد يظهر كتنبيه عادي إذا لم تسمح بالنافذة.'),
          ),
        );
      }
      return true;
    } catch (error) {
      debugPrint('Could not request full-screen alarm access: $error');
      return true;
    }
  }

  Future<bool> _ensureNotificationPermission() async {
    try {
      if (await NotificationService.requestPermission()) return true;
    } catch (error) {
      debugPrint('Could not request notification permission: $error');
    }
    if (!mounted) return false;

    final openSettings = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            icon: const Icon(
              Icons.notifications_active_outlined,
              color: BrandColors.midnight,
            ),
            title: const Text('إذن الإشعارات مطلوب'),
            content: const Text(
              'يتطلب التطبيق إذن الإشعارات لمتابعة المسافة في الخلفية أثناء الرحلة.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('الإعدادات'),
              ),
            ],
          ),
        ) ??
        false;
    if (!openSettings) return false;

    try {
      await NotificationService.openSettings();
    } catch (error) {
      debugPrint('Could not open notification settings: $error');
    }
    return false;
  }

  Future<void> _loadLocationConsent() async {
    try {
      final accepted = await _preferences.getBool(_locationConsentKey) ?? false;
      if (mounted) {
        setState(() => _hasAcceptedLocationDisclosure = accepted);
      }
    } catch (error) {
      debugPrint('Could not read location disclosure consent: $error');
    }
  }

  Future<bool> _confirmBackgroundLocationUse() async {
    if (await LocationService.hasBackgroundLocationPermission()) {
      return true;
    }

    if (!_hasAcceptedLocationDisclosure) {
      if (!mounted) return false;
      final accepted = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (context) => AlertDialog(
              icon: const Icon(
                Icons.location_searching,
                color: BrandColors.midnight,
              ),
              title: const Text('استخدام الموقع في الخلفية'),
              content: const Text(
                'يجمع تطبيق «صحّيني» بيانات الموقع الجغرافي ويستخدمها لقياس المسافة المتبقية وتنبيهك قبل الوصول لوجهتك، حتى عندما يكون التطبيق مغلقًا أو غير مستخدم أثناء الرحلة النشطة.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('إلغاء'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('موافق'),
                ),
              ],
            ),
          ) ??
          false;
      if (!accepted) return false;

      try {
        await _preferences.setBool(_locationConsentKey, true);
      } catch (error) {
        debugPrint('Could not save location disclosure consent: $error');
      }
      if (mounted) {
        setState(() => _hasAcceptedLocationDisclosure = true);
      }
    }

    final grantedAlways =
        await LocationService.ensureBackgroundLocationPermission();
    if (grantedAlways || !mounted) return grantedAlways;

    final openSettings = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            icon: const Icon(
              Icons.location_on_outlined,
              color: BrandColors.midnight,
            ),
            title: const Text('مطلوب السماح بالموقع طوال الوقت'),
            content: const Text(
              'يرجى اختيار «السماح طوال الوقت» (Allow all the time) من إعدادات أذونات الموقع لكي يرن المنبه عند اقترابك حتى في الخلفية.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('الإعدادات'),
              ),
            ],
          ),
        ) ??
        false;
    if (openSettings) {
      await Geolocator.openAppSettings();
    }
    return false;
  }

  Future<void> _stopAlarm(TravelAlarm alarm) {
    return _controller.stopRingingAlarm(alarm.id);
  }

  String _distanceLabel(double meters) {
    if (meters < 1000) return '${meters.round()} متر';
    return '${(meters / 1000).toStringAsFixed(1)} كم';
  }

  String _triggerDistanceLabel(double meters) {
    return ' قبل الوصول';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final alarms = _controller.alarms;
        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Image.asset(
                  'assets/brand/travel_alarm_icon.png',
                  width: 38,
                  height: 38,
                ),
                const SizedBox(width: 10),
                const Text('صحّيني'),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'الإعدادات',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const SettingsScreen(),
                  ),
                ),
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          body: !_controller.isInitialized
              ? const Center(child: CircularProgressIndicator())
              : alarms.isEmpty
                  ? _buildEmptyState(theme)
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 112),
                      children: [
                        if (_controller.errorMessage != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              _controller.errorMessage!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                        for (final alarm in alarms) ...[
                          _buildAlarmCard(alarm, theme),
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _addAlarm,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('مكان جديد'),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/brand/travel_alarm_icon.png',
              width: 132,
              height: 132,
            ),
            const SizedBox(height: 16),
            Text(
              'لا توجد أماكن محددة',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlarmCard(TravelAlarm alarm, ThemeData theme) {
    final distance = alarm.isEnabled ? _controller.distanceTo(alarm) : null;
    final isBusy = _controller.isStartingTracking;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: alarm.isRinging
                      ? BrandColors.amber
                      : BrandColors.softMint,
                  child: Icon(
                    alarm.isRinging ? Icons.notifications_active : Icons.place,
                    color: BrandColors.midnight,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    alarm.name,
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Switch(
                  value: alarm.isEnabled,
                  onChanged:
                      isBusy ? null : (enabled) => _toggleAlarm(alarm, enabled),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (alarm.isEnabled)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: BrandColors.canvas,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.near_me_outlined,
                          color: BrandColors.midnight,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'المسافة الحالية',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      distance == null
                          ? 'جارٍ التحديد...'
                          : _distanceLabel(distance),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: BrandColors.softMint,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          _triggerDistanceLabel(alarm.triggerDistanceMeters),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: BrandColors.midnight,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (alarm.isRinging) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () => _stopAlarm(alarm),
                icon: const Icon(Icons.alarm_off),
                label: const Text('إيقاف المنبّه'),
              ),
            ],
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => _editAlarm(alarm),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('تعديل'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => _deleteAlarm(alarm),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('حذف'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
