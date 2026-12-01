import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/secure_storage_service.dart';

final dailyRewardReminderServiceProvider =
    ChangeNotifierProvider<DailyRewardReminderService>((ref) {
  return DailyRewardReminderService(ref.read(secureStorageServiceProvider));
});

class DailyRewardReminderService extends ChangeNotifier {
  DailyRewardReminderService(this._storage) {
    _ready = _restoreSetting();
  }

  static const int _notificationId = 73001;
  static const String _channelId = 'daily_reward_reminder';

  final SecureStorageService _storage;
  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  late final Future<void> _ready;
  bool _enabled = false;
  bool _disposed = false;

  bool get enabled => _enabled;

  Future<void> _restoreSetting() async {
    try {
      final savedValue = await _storage.getDailyRewardReminderEnabled();
      _enabled = savedValue ?? true;
      if (savedValue == null) {
        await _storage.saveDailyRewardReminderEnabled(true);
      }
      await _initializeNotifications();
      if (_enabled) await _scheduleReminder();
    } catch (error) {
      debugPrint('Could not restore daily reward reminder: $error');
    }
    if (!_disposed) notifyListeners();
  }

  Future<bool> setEnabled(bool enabled) async {
    await _ready;
    if (enabled == _enabled) return true;

    if (enabled) {
      try {
        await _initializeNotifications();
        final scheduled = await _scheduleReminder();
        if (!scheduled) return false;
      } catch (error) {
        debugPrint('Could not schedule daily reward reminder: $error');
        return false;
      }
    } else {
      await _notifications.cancel(_notificationId);
    }

    _enabled = enabled;
    await _storage.saveDailyRewardReminderEnabled(enabled);
    if (!_disposed) notifyListeners();
    return true;
  }

  Future<void> _initializeNotifications() async {
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await _notifications.initialize(settings);
  }

  Future<bool> _scheduleReminder() async {
    final android = _notifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (defaultTargetPlatform == TargetPlatform.android) {
      final granted = await android?.requestNotificationsPermission();
      if (granted != true) return false;
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      final granted = await _notifications
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
      if (granted != true) return false;
    } else {
      return false;
    }

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        'Daily reward reminders',
        channelDescription: 'Reminds you to claim your daily reward.',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
      iOS: DarwinNotificationDetails(),
    );
    await _notifications.periodicallyShow(
      _notificationId,
      'Your daily reward is ready!',
      'Come back and claim your daily reward.',
      RepeatInterval.daily,
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
