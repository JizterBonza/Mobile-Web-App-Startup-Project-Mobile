import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class LocalNotificationService {
  static const _channelId = 'foreground_alerts';
  static const _channelName = 'Messages and notifications';
  static const _androidSound = RawResourceAndroidNotificationSound(
    'notification_tone',
  );

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _initialization;
  int _nextId = DateTime.now().millisecondsSinceEpoch & 0x7fffffff;

  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();

  Future<void> _initialize() async {
    final initialization = _initialization ??= _plugin
        .initialize(
          const InitializationSettings(
            android: AndroidInitializationSettings('ic_stat_notification'),
            iOS: DarwinInitializationSettings(
              requestAlertPermission: false,
              requestBadgePermission: false,
              requestSoundPermission: false,
            ),
          ),
        )
        .then<void>((_) {});
    try {
      await initialization;
    } catch (_) {
      if (identical(_initialization, initialization)) _initialization = null;
      rethrow;
    }
  }

  Future<bool> permissionGranted() async {
    if (!isSupported) return false;
    await _initialize();
    final android = _android;
    if (android != null) {
      if (await android.areNotificationsEnabled() != true) return false;
      final channels = await android.getNotificationChannels();
      return channels?.any((channel) =>
              channel.id == _channelId &&
              channel.importance == Importance.none) !=
          true;
    }
    final settings = await _ios?.checkPermissions();
    return settings != null && settings.isEnabled && settings.isAlertEnabled;
  }

  Future<void> requestPermission() async {
    await _initialize();
    final android = _android;
    if (android != null) {
      await android.requestNotificationsPermission();
    } else {
      await _ios?.requestPermissions(alert: true, sound: true);
    }
  }

  Future<void> show({required String title, required String body}) async {
    await _initialize();
    _nextId = (_nextId + 1) & 0x7fffffff;
    await _plugin.show(
      _nextId,
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          icon: 'ic_stat_notification',
          importance: Importance.high,
          priority: Priority.high,
          sound: _androidSound,
          visibility: NotificationVisibility.private,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentList: true,
          presentSound: true,
          sound: 'notification_tone.wav',
        ),
      ),
    );
  }

  Future<void> clearDelivered() async {
    await _initialize();
    await _plugin.cancelAll();
  }
}
