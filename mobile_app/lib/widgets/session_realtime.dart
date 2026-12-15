import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../provider/badge_provider.dart';
import '../provider/message_provider.dart';
import '../provider/notification_provider.dart';
import '../services/api_service.dart';
import '../services/reverb_service.dart';
import '../services/rider_orders_realtime.dart';

/// Connects Reverb for the lifetime of the signed-in app session.
class SessionRealtime extends StatefulWidget {
  const SessionRealtime({super.key, required this.child, this.reverb});

  final Widget child;
  final ReverbService? reverb;

  @override
  State<SessionRealtime> createState() => _SessionRealtimeState();
}

class _SessionRealtimeState extends State<SessionRealtime> {
  late final _reverb = widget.reverb ?? ReverbService();
  late final _messages = context.read<MessageProvider>();
  late final _notifications = context.read<NotificationProvider>();
  late final _badges = context.read<BadgeProvider>();
  late final _riderOrders = RiderOrdersRealtime(
    onListenerChanged: _syncRiderOrders,
  );
  Timer? _refreshTimer;
  int? _connectedRevision;
  int? _refreshingRevision;
  bool _inboxDirty = false;
  bool _notificationsDirty = false;
  String? _threadToRefresh;
  bool _customer = false;
  bool _rider = false;

  @override
  void initState() {
    super.initState();
    _messages.realtimeConversation.addListener(_syncConversation);
    ApiService.sessionChanges.addListener(_onSessionChanged);
    unawaited(_connect());
  }

  void _onSessionChanged() {
    _stop();
    if (ApiService.sessionChanging) {
      _messages.clear();
      _notifications.clearCache();
      _badges.clear();
    } else {
      unawaited(_connect());
    }
  }

  Future<void> _connect() async {
    final revision = ApiService.sessionRevision;
    if (ApiService.sessionChanging) return;
    final token = await ApiService.getToken(allowExpired: true);
    final userId = await ApiService.getUserId();
    final role = (await ApiService.getUserType())?.toLowerCase();
    if (!mounted ||
        revision != ApiService.sessionRevision ||
        token == null ||
        token.isEmpty ||
        userId == null ||
        (int.tryParse(userId) ?? 0) <= 0 ||
        role == null ||
        role.isEmpty) {
      return;
    }

    _customer = role == 'customer';
    _rider = role == 'rider';
    _connectedRevision = revision;
    _reverb.start(
      userId: userId,
      onEvent: (event, id) {
        if (event == ReverbService.notificationsChanged) {
          _notificationsDirty = true;
        } else if (_customer) {
          _inboxDirty = true;
          if (id != null && id == _messages.realtimeConversation.value) {
            _threadToRefresh = id;
          }
        }
        _scheduleRefresh();
      },
      onSubscribed: (id) {
        if (id == null) _notificationsDirty = true;
        if (_customer) {
          _inboxDirty = true;
          if (id != null && id == _messages.realtimeConversation.value) {
            _threadToRefresh = id;
          }
        }
        _scheduleRefresh();
      },
    );
    _syncConversation();
    _syncRiderOrders();
  }

  void _syncConversation() {
    if (_connectedRevision != null && _customer) {
      _reverb.setConversation(_messages.realtimeConversation.value);
    }
  }

  void _syncRiderOrders() {
    if (_connectedRevision != null && _rider) {
      _reverb.setRiderOrdersListener(_riderOrders.listener);
    }
  }

  void _scheduleRefresh() {
    final revision = _connectedRevision;
    if (revision == null ||
        revision == _refreshingRevision ||
        _refreshTimer != null ||
        (!_inboxDirty && !_notificationsDirty && _threadToRefresh == null)) {
      return;
    }
    _refreshTimer = Timer(const Duration(milliseconds: 200), () {
      _refreshTimer = null;
      unawaited(_refresh(revision));
    });
  }

  Future<void> _refresh(int revision) async {
    if (_connectedRevision != revision) return;
    _refreshingRevision = revision;
    final thread = _threadToRefresh;
    final inbox = _inboxDirty;
    final notifications = _notificationsDirty;
    _threadToRefresh = null;
    _inboxDirty = false;
    _notificationsDirty = false;
    try {
      await Future.wait([
        if (thread != null) _messages.refreshRealtimeThread(thread),
        if (inbox) _refreshInbox(revision),
        if (notifications) _refreshNotifications(revision),
      ]);
    } finally {
      if (_connectedRevision == revision) {
        _refreshingRevision = null;
        _scheduleRefresh();
      }
    }
  }

  Future<void> _refreshInbox(int revision) async {
    await _messages.fetchConversations(silent: true);
    if (_connectedRevision == revision) await _messages.fetchUnreadCount();
  }

  Future<void> _refreshNotifications(int revision) async {
    await _notifications.refreshOpenList();
    if (_connectedRevision != revision) return;
    final unread = await _notifications.fetchUnreadCount();
    if (_connectedRevision == revision && unread != null) {
      _badges.setUnreadNotifications(unread);
    }
  }

  void _stop() {
    _connectedRevision = null;
    _reverb.stop();
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _refreshingRevision = null;
    _threadToRefresh = null;
    _inboxDirty = false;
    _notificationsDirty = false;
  }

  @override
  void dispose() {
    ApiService.sessionChanges.removeListener(_onSessionChanged);
    _messages.realtimeConversation.removeListener(_syncConversation);
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Provider<RiderOrdersRealtime>.value(
        value: _riderOrders,
        child: widget.child,
      );
}
