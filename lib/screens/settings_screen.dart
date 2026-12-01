import 'package:flutter/material.dart';

import '../services/alarm_service.dart';
import '../theme/app_theme.dart';
import 'privacy_policy_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Map<String, String>? _ringtoneInfo;
  bool _vibrationEnabled = true;
  bool _isLoading = true;
  bool _isSelectingRingtone = false;
  bool _isPlayingPreview = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final results = await Future.wait<Object?>([
      AlarmService.getRingtoneInfo(),
      AlarmService.loadVibrationEnabled(),
    ]);
    if (!mounted) return;
    setState(() {
      _ringtoneInfo = results[0] as Map<String, String>?;
      _vibrationEnabled = results[1] as bool;
      _isLoading = false;
    });
  }

  Future<void> _selectRingtone() async {
    setState(() => _isSelectingRingtone = true);
    final ringtone = await AlarmService.selectRingtone();
    if (!mounted) return;
    setState(() {
      _ringtoneInfo = ringtone ?? _ringtoneInfo;
      _isSelectingRingtone = false;
    });
  }

  Future<void> _setVibrationEnabled(bool enabled) async {
    setState(() => _vibrationEnabled = enabled);
    await AlarmService.setVibrationEnabled(enabled);
  }

  Future<void> _togglePreview() async {
    if (_isPlayingPreview) {
      await AlarmService.stopAlarm();
      setState(() => _isPlayingPreview = false);
    } else {
      await AlarmService.previewRingtone();
      setState(() => _isPlayingPreview = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _ringtoneInfo?['title'] ?? 'نغمة رنين الهاتف الحالية';
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                      colors: [BrandColors.midnight, BrandColors.plum],
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Image.asset(
                        'assets/brand/travel_alarm_icon.png',
                        width: 68,
                        height: 68,
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ظبّط تنبيهك',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'اختار الصوت والاهتزاز اللي يناسبك',
                              style: TextStyle(
                                color: Color(0xFFE0DCEF),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: 4,
                    bottom: 8,
                  ),
                  child: Text(
                    'الصوت',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: BrandColors.softMint,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.music_note_rounded,
                                color: BrandColors.midnight,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'نغمة المنبّه',
                                    style:
                                        Theme.of(context).textTheme.titleMedium,
                                  ),
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed:
                              _isSelectingRingtone ? null : _selectRingtone,
                          icon: const Icon(Icons.music_note),
                          label: Text(
                            _isSelectingRingtone
                                ? 'جاري فتح النغمات...'
                                : 'اختيار نغمة من الهاتف',
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _togglePreview,
                          icon: Icon(_isPlayingPreview ? Icons.stop : Icons.play_arrow),
                          label: Text(_isPlayingPreview ? 'إيقاف المعاينة' : 'تجربة النغمة الحالية'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: SwitchListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    value: _vibrationEnabled,
                    onChanged: _setVibrationEnabled,
                    secondary: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: BrandColors.softMint,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.vibration_rounded,
                        color: BrandColors.midnight,
                      ),
                    ),
                    title: const Text(
                      'الاهتزاز مع الصوت',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text('اهتزاز عند تنبيهك بالوصول'),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 6,
                    ),
                    leading: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: BrandColors.softMint,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.shield_outlined,
                        color: BrandColors.midnight,
                      ),
                    ),
                    title: const Text(
                      'الخصوصية والأذونات',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text('اقرأ سياسة الخصوصية'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PrivacyPolicyScreen(),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
