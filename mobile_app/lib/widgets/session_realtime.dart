import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/messageModel.dart';
import '../models/notificationModel.dart';
import '../provider/badge_provider.dart';
import '../provider/message_provider.dart';
import '../provider/notification_alert_provider.dart';
import '../provider/notification_provider.dart';
import '../services/api_service.dart';
import '../services/reverb_service.dart';
import '../services/rider_orders_realtime.dart';
import '../utils/auth_flow_helper.dart';

/// Connects Reverb for the lifetime of the signed-in app session.
class SessionRealtime extends StatefulWidget {
  const SessionRealtime({
    super.key,
    required this.child,
    this.reverb,
    this.navigatorKey,
  });

  final Widget child;
  final ReverbService? reverb;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  State<SessionRealtime> createState() => _SessionRealtimeState();
}

class _SessionRealtimeState extends State<SessionRealtime>
    with WidgetsBindingObserver {
  late final _reverb = widget.reverb ?? ReverbService();
  late final _messages = context.read<MessageProvider>();
  late final _notifications = context.read<NotificationProvider>();
  late final _badges = context.read<BadgeProvider>();
  late final _alerts = context.read<NotificationAlertProvider?>();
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

  late bool _foreground = switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed => true,
    _ => false,
  };
  bool _accountSubscribed = false;
  bool _checkingPermission = false;
  bool _permissionPromptScheduled = false;
  bool _permissionPromptShown = false;
  bool _alertsEnabled = false;
  int _alertRevision = 0;
  bool _newNotifications = false;
  bool _notificationBaselineReady = false;
  NotificationModel? _latestNotification;
  Map<String, ConversationModel>? _inboxSnapshot;
  final _messageEvents = <_MessageArrival>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _alerts?.addListener(_onAlertsChanged);
    _messages.realtimeConversation.addListener(_syncConversation);
    ApiService.sessionChanges.addListener(_onSessionChanged);
    unawaited(_connect());
  }

  void _onSessionChanged() {
    _stop();
    if (ApiService.sessionChanging) {
      unawaited(_alerts?.clearDelivered());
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

    _customer = AuthFlowHelper.isCustomerUserType(role);
    _rider = role == 'rider';
    _connectedRevision = revision;
    _reverb.start(
      userId: userId,
      onEvent: (event, id, data) {
        if (_connectedRevision != revision) return;
        if (event == ReverbService.notificationsChanged) {
          _notificationsDirty = true;
          if (_canAlert(revision, _alertRevision)) _newNotifications = true;
        } else if (_customer) {
          _inboxDirty = true;
          if (id != null && id == _messages.realtimeConversation.value) {
            _threadToRefresh = id;
          }
          if (id != null &&
              event == ReverbService.messageSent &&
              _canAlert(revision, _alertRevision)) {
            final arrival = _MessageArrival(id, data);
            final sender = arrival.senderId;
            if (sender == null) {
              _messageEvents.add(arrival);
            } else if (sender != userId) {
              _showMessage(revision, _alertRevision, message: arrival.message);
            }
          }
        }
        _scheduleRefresh();
      },
      onSubscribed: (id) {
        if (_connectedRevision != revision) return;
        if (id == null) {
          _accountSubscribed = true;
          _resetAlertSnapshots();
          _notificationsDirty = true;
        }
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
    unawaited(_refreshAlertPermission());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _resetAlertSnapshots();
    if (foreground && _connectedRevision != null) {
      unawaited(_refreshAlertPermission());
    }
  }

  Future<void> _refreshAlertPermission() async {
    final alerts = _alerts;
    if (alerts == null ||
        !alerts.supported ||
        !_foreground ||
        _checkingPermission) {
      return;
    }
    _checkingPermission = true;
    await alerts.refreshPermission();
    if (!mounted) return;
    _checkingPermission = false;
    _scheduleAlertBaseline();
    _schedulePermissionPrompt();
  }

  void _onAlertsChanged() {
    final enabled = _alerts?.enabled ?? false;
    if (enabled != _alertsEnabled) {
      _alertsEnabled = enabled;
      _resetAlertSnapshots();
      _scheduleAlertBaseline();
    }
    _schedulePermissionPrompt();
  }

  bool _canAlert(int revision, int alertsRevision) =>
      mounted &&
      _foreground &&
      _accountSubscribed &&
      !_checkingPermission &&
      _connectedRevision == revision &&
      ApiService.sessionRevision == revision &&
      _alertRevision == alertsRevision &&
      (_alerts?.enabled ?? false);

  void _resetAlertSnapshots() {
    _alertRevision++;
    _inboxSnapshot = null;
    _latestNotification = null;
    _notificationBaselineReady = false;
    _newNotifications = false;
    _messageEvents.clear();
  }

  void _scheduleAlertBaseline() {
    final revision = _connectedRevision;
    if (revision == null || !_canAlert(revision, _alertRevision)) return;
    _notificationsDirty = true;
    if (_customer) _inboxDirty = true;
    _scheduleRefresh();
  }

  void _schedulePermissionPrompt() {
    final alerts = _alerts;
    final revision = _connectedRevision;
    if (alerts == null ||
        !alerts.needsPrompt ||
        alerts.busy ||
        revision == null ||
        !_foreground ||
        _permissionPromptScheduled ||
        _permissionPromptShown ||
        widget.navigatorKey == null) {
      return;
    }
    _permissionPromptScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _permissionPromptScheduled = false;
      if (!mounted ||
          !_foreground ||
          _connectedRevision != revision ||
          alerts.busy ||
          !alerts.needsPrompt) {
        if (mounted) _schedulePermissionPrompt();
        return;
      }
      final navigator = widget.navigatorKey?.currentState;
      if (navigator == null) return;
      _permissionPromptShown = true;
      final allow = await showDialog<bool>(
        context: navigator.context,
        builder: (context) => AlertDialog(
          title: const Text('Allow pop-up notifications?'),
          content: const Text(
            'See and hear alerts for new messages and notifications while '
            'the app is open.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Allow'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (_connectedRevision != revision) {
        _permissionPromptShown = false;
        _schedulePermissionPrompt();
      } else if (alerts.needsPrompt) {
        await alerts.setEnabled(allow == true);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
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
    final alertsRevision = _alertRevision;
    final newNotifications = _newNotifications;
    final messageEvents = List.of(_messageEvents);
    _threadToRefresh = null;
    _inboxDirty = false;
    _notificationsDirty = false;
    _newNotifications = false;
    _messageEvents.clear();
    try {
      await Future.wait([
        if (inbox)
          _refreshInbox(revision, alertsRevision, thread, messageEvents),
        if (notifications)
          _refreshNotifications(revision, alertsRevision, newNotifications),
      ]);
    } finally {
      if (_connectedRevision == revision) {
        _refreshingRevision = null;
        _scheduleRefresh();
      }
    }
  }

  Future<void> _refreshInbox(
    int revision,
    int alertsRevision,
    String? thread,
    List<_MessageArrival> messageEvents,
  ) async {
    final previousThread = _messages.activeThread;
    final threadRefresh =
        thread == null ? null : _messages.refreshRealtimeThread(thread);
    final inboxUpdated = await _messages.fetchConversations(silent: true);
    final threadUpdated = await threadRefresh ?? false;
    if (_canAlert(revision, alertsRevision)) {
      _checkMessageArrivals(
        revision,
        alertsRevision,
        messageEvents,
        inboxUpdated: inboxUpdated,
        previousThread: threadUpdated ? previousThread : null,
      );
    }
    if (_connectedRevision == revision) await _messages.fetchUnreadCount();
  }

  void _checkMessageArrivals(
    int revision,
    int alertsRevision,
    List<_MessageArrival> messageEvents, {
    required bool inboxUpdated,
    ConversationThread? previousThread,
  }) {
    final previousInbox = _inboxSnapshot;
    final inbox = inboxUpdated
        ? {
            for (final row in _messages.conversations)
              if (row.id != null) row.id.toString(): row,
          }
        : null;
    if (inbox != null) _inboxSnapshot = inbox;

    final activeThread = _messages.activeThread;
    final foundInThread = <String>{};
    final unresolved = <String>{};
    for (final event in messageEvents) {
      if (previousThread?.conversation.id?.toString() == event.conversationId &&
          activeThread?.conversation.id?.toString() == event.conversationId &&
          event.messageId != null) {
        final matching = activeThread!.messages.where((message) =>
            !message.isDate && message.id?.toString() == event.messageId);
        if (matching.isNotEmpty) {
          foundInThread.add(event.conversationId);
          final message = matching.first;
          final alreadyPresent = previousThread!.messages.any(
            (item) => !item.isDate && item.id?.toString() == event.messageId,
          );
          if (!alreadyPresent && message.side == 'incoming') {
            _showMessage(
              revision,
              alertsRevision,
              message: message,
              conversation: inbox?[event.conversationId],
            );
          }
          continue;
        }
      }
      unresolved.add(event.conversationId);
    }

    if (inbox == null || previousInbox == null) return;
    for (final conversationId in unresolved.difference(foundInThread)) {
      final row = inbox[conversationId];
      if (row == null || !row.unread) continue;
      final previous = previousInbox[conversationId];
      final unreadIncreased =
          row.displayUnreadCount > (previous?.displayUnreadCount ?? 0);
      final incomingChanged = row.lastMessageSide == 'incoming' &&
          (row.lastMessage != previous?.lastMessage ||
              row.lastMessageAt != previous?.lastMessageAt);
      if (row.lastMessageSide != 'outgoing' &&
          (unreadIncreased || incomingChanged)) {
        _showMessage(revision, alertsRevision, conversation: row);
      }
    }
  }

  void _showMessage(
    int revision,
    int alertsRevision, {
    MessageModel? message,
    ConversationModel? conversation,
  }) {
    final preview = message?.previewText.trim() ?? '';
    final inboxPreview = conversation?.lastMessage.trim() ?? '';
    unawaited(_alerts?.show(
      title: 'New message',
      body: preview.isNotEmpty
          ? preview
          : inboxPreview.isNotEmpty
              ? inboxPreview
              : 'You have a new message.',
      isCurrent: () => _canAlert(revision, alertsRevision),
    ));
  }

  Future<void> _refreshNotifications(
    int revision,
    int alertsRevision,
    bool newNotifications,
  ) async {
    final page = await _notifications.refreshOpenList(
      includeSnapshot: _canAlert(revision, alertsRevision),
    );
    if (page != null && _canAlert(revision, alertsRevision)) {
      _checkNewNotifications(page, revision, alertsRevision, newNotifications);
    }
    if (_connectedRevision != revision) return;
    final unread = await _notifications.fetchUnreadCount();
    if (_connectedRevision == revision && unread != null) {
      _badges.setUnreadNotifications(unread);
    }
  }

  void _checkNewNotifications(
    List<NotificationModel> page,
    int revision,
    int alertsRevision,
    bool liveEvent,
  ) {
    final previous = _latestNotification;
    final showNew = _notificationBaselineReady && liveEvent;
    _notificationBaselineReady = true;
    final newer = page
        .where((item) =>
            previous == null || _compareNotifications(item, previous) > 0)
        .toList()
      ..sort(_compareNotifications);
    if (newer.isEmpty) return;
    _latestNotification = newer.last;
    if (!showNew) return;
    for (final item in newer) {
      if (item.read) continue;
      unawaited(_alerts?.show(
        title: item.title.trim().isEmpty ? 'New notification' : item.title,
        body: item.message,
        isCurrent: () => _canAlert(revision, alertsRevision),
      ));
    }
  }

  static int _compareNotifications(NotificationModel a, NotificationModel b) {
    final time = a.createdAt.compareTo(b.createdAt);
    return time != 0 ? time : a.id.compareTo(b.id);
  }

  void _stop() {
    _accountSubscribed = false;
    _resetAlertSnapshots();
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
    WidgetsBinding.instance.removeObserver(this);
    _alerts?.removeListener(_onAlertsChanged);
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

class _MessageArrival {
  _MessageArrival(this.conversationId, this.data);

  final String conversationId;
  final Map<String, dynamic>? data;

  Map<String, dynamic>? get _message => switch (data?['message']) {
        final Map<String, dynamic> message => message,
        _ => null,
      };

  String? get messageId => (_message?['id'] ?? data?['message_id'])?.toString();

  String? get senderId {
    final sender = _message?['sender'] ?? data?['sender'];
    final id = _message?['sender_user_id'] ??
        data?['sender_user_id'] ??
        (sender is Map ? sender['user_id'] : null) ??
        _message?['sender_id'] ??
        data?['sender_id'] ??
        (sender is Map ? sender['id'] : null);
    final value = int.tryParse(id?.toString().trim() ?? '');
    return value != null && value > 0 ? value.toString() : null;
  }

  MessageModel? get message {
    final json = _message;
    return json == null ? null : MessageModel.fromJson(json);
  }
}
