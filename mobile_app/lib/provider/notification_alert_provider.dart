import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/constants.dart';
import '../services/local_notification_service.dart';

class NotificationAlertProvider extends ChangeNotifier {
  NotificationAlertProvider({LocalNotificationService? service})
      : _service = service ?? LocalNotificationService();

  final LocalNotificationService _service;
  SharedPreferences? _preferences;
  bool? _preference;
  bool _permissionGranted = false;
  bool _busy = false;
  bool _disposed = false;
  String? _error;
  Future<void> _delivery = Future.value();

  bool get supported => _service.isSupported;
  bool get ready => _preferences != null;
  bool get busy => _busy;
  bool get needsPrompt => ready && _preference == null;
  bool get optedIn => _preference == true;
  bool get enabled => optedIn && _permissionGranted;
  String? get error => _error;

  Future<void> refreshPermission() async {
    if (!supported || _busy || _disposed) return;
    _busy = true;
    _notify();
    try {
      if (_preferences == null) {
        final preferences = await SharedPreferences.getInstance();
        _preference =
            preferences.getBool(AppConfig.popupNotificationsPreferenceKey);
        _preferences = preferences;
      }
      _permissionGranted = await _service.permissionGranted();
      _error = null;
    } catch (_) {
      _permissionGranted = false;
      _error = 'Could not check notification permission.';
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> setEnabled(bool value) async {
    final preferences = _preferences;
    if (preferences == null || _busy || _disposed) return;
    _busy = true;
    final previous = _preference;
    if (!value) _preference = false;
    _notify();
    try {
      if (value && !_permissionGranted) {
        await _service.requestPermission();
        _permissionGranted = await _service.permissionGranted();
      }
      if (!await preferences.setBool(
        AppConfig.popupNotificationsPreferenceKey,
        value,
      )) {
        throw StateError('Failed to save the notification preference');
      }
      _preference = value;
      _error = null;
    } catch (_) {
      _preference = previous;
      _error = 'Could not save the notification preference.';
    } finally {
      if (!enabled) await clearDelivered();
      _busy = false;
      _notify();
    }
  }

  Future<void> show({
    required String title,
    required String body,
    required bool Function() isCurrent,
  }) =>
      _enqueue(() async {
        if (enabled && !_disposed && isCurrent()) {
          await _service.show(title: title, body: body);
        }
      });

  Future<void> clearDelivered() =>
      supported ? _enqueue(_service.clearDelivered) : Future.value();

  Future<void> _enqueue(Future<void> Function() action) {
    return _delivery = _delivery.then((_) => action()).catchError(
          (Object error) => debugPrint('Local notification failed: $error'),
        );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
