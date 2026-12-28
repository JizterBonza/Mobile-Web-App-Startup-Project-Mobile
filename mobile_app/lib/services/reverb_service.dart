import 'dart:async';
import 'dart:convert';

import 'package:dart_pusher_channels/dart_pusher_channels.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../constants/constants.dart';
import '../utils/api_endpoints.dart';
import '../utils/session_guard.dart';
import 'api_service.dart';
import 'reverb_socket.dart' if (dart.library.io) 'reverb_socket_io.dart';

typedef ReverbSocketFactory = WebSocketChannel Function(Uri uri, String origin);
typedef ReverbEventCallback = void Function(
  String event,
  String? conversationId,
  Map<String, dynamic>? data,
);

class ReverbService {
  ReverbService({
    ReverbSocketFactory socketFactory = openReverbSocket,
    http.Client? httpClient,
    Future<String?> Function()? readToken,
  })  : _socketFactory = socketFactory,
        _httpClient = httpClient,
        _readToken =
            readToken ?? (() => ApiService.getToken(allowExpired: true));

  static const userPrefix = 'private-App.Models.User.';
  static const conversationPrefix = 'private-shop-conversation.';
  static const messageSent = 'shop.message.sent';
  static const conversationRead = 'shop.conversation.read';
  static const notificationsChanged = 'notifications.changed';
  static const riderOrdersChannel = 'private-rider-orders';
  static const riderOrdersChanged = 'rider.orders.changed';

  final ReverbSocketFactory _socketFactory;
  final http.Client? _httpClient;
  final Future<String?> Function() _readToken;
  final Map<String, _ChannelBinding> _bindings = {};
  final Set<String> _denied = {};
  final Set<(String, String, String)> _seenChatEvents = {};

  PusherChannelsClient? _client;
  StreamSubscription<PusherChannelsClientLifeCycleState>? _lifecycle;
  ReverbEventCallback? _onEvent;
  void Function(String? conversationId)? _onSubscribed;
  String? _accountChannel;
  String? _conversationId;
  VoidCallback? _onRiderOrdersChanged;
  bool _connected = false;

  void start({
    required String userId,
    required ReverbEventCallback onEvent,
    required void Function(String? conversationId) onSubscribed,
  }) {
    stop();
    _accountChannel = '$userPrefix$userId';
    _onEvent = onEvent;
    _onSubscribed = onSubscribed;

    const options = PusherChannelsOptions.fromHost(
      scheme: AppConfig.reverbWsScheme,
      host: AppConfig.reverbHost,
      key: AppConfig.reverbAppKey,
      port: AppConfig.reverbPort,
    );
    final client = PusherChannelsClient.custom(
      connectionDelegate: () => _ReverbConnection(
        () => _socketFactory(options.uri, AppConfig.reverbOrigin),
      ),
      minimumReconnectDelayDuration: const Duration(seconds: 2),
      connectionErrorHandler: (_, __, reconnect) => reconnect(),
    );
    _client = client;
    _lifecycle = client.lifecycleStream.listen((state) {
      if (!identical(client, _client)) return;
      _connected =
          state == PusherChannelsClientLifeCycleState.establishedConnection;
      if (_connected) {
        _bind(_accountChannel!, null);
        final id = _conversationId;
        if (id != null) _bind('$conversationPrefix$id', id);
        if (_onRiderOrdersChanged != null) _bind(riderOrdersChannel, null);
      } else {
        for (final name in _bindings.keys.toList()) {
          _drop(name, unsubscribe: false);
        }
      }
    });
    unawaited(client.connect());
  }

  void setConversation(String? id) {
    final previous = _conversationId;
    if (id == previous) return;
    _conversationId = id;
    if (previous != null) _drop('$conversationPrefix$previous');
    if (id != null && _connected) _bind('$conversationPrefix$id', id);
  }

  void setRiderOrdersListener(VoidCallback? listener) {
    _onRiderOrdersChanged = listener;
    if (listener == null) {
      _drop(riderOrdersChannel);
    } else if (_connected) {
      _bind(riderOrdersChannel, null);
    }
  }

  void stop() {
    final client = _client;
    _client = null;
    _connected = false;
    _accountChannel = null;
    _conversationId = null;
    _onEvent = null;
    _onSubscribed = null;
    _onRiderOrdersChanged = null;
    _denied.clear();
    _seenChatEvents.clear();
    unawaited(_lifecycle?.cancel());
    _lifecycle = null;
    for (final name in _bindings.keys.toList()) {
      _drop(name, unsubscribe: false);
    }
    client?.dispose();
  }

  void _bind(String name, String? conversationId) {
    if (_denied.contains(name) || _bindings.containsKey(name)) return;
    final isRiderOrders = name == riderOrdersChannel;
    final revision = ApiService.sessionRevision;
    final key = Object();
    bool isCurrent() =>
        revision == ApiService.sessionRevision &&
        identical(_bindings[name]?.key, key);

    final channel = _client!.privateChannel(
      name,
      forceCreateNewInstance: true,
      authorizationDelegate:
          _ChannelAuthorization((socketId, channelName) async {
        final token = await _readToken();
        if (!isCurrent() || token == null || token.isEmpty) {
          throw const _AuthorizationFailure();
        }

        final post = _httpClient?.post ?? http.post;
        final response = await post(
          Uri.parse(ApiEndpoints.broadcastingAuth),
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'application/json',
            'Content-Type': 'application/json',
          },
          body:
              jsonEncode({'socket_id': socketId, 'channel_name': channelName}),
        ).timeout(const Duration(seconds: 10));
        if (!isCurrent()) throw const _AuthorizationFailure();

        if (response.statusCode == 403) {
          _denied.add(name);
          if (_jsonObject(response.body)?['code'] == 'account_inactive') {
            await SessionGuard.forceLogout();
          }
        }
        if (response.statusCode != 200) {
          throw _AuthorizationFailure(response.statusCode);
        }
        final auth = _jsonObject(response.body)?['auth'];
        if (auth is! String || auth.isEmpty) {
          throw const _AuthorizationFailure();
        }
        return PrivateChannelAuthorizationData(authKey: auth);
      }),
    );

    final events = isRiderOrders
        ? [riderOrdersChanged]
        : [
            messageSent,
            conversationRead,
            if (conversationId == null) notificationsChanged
          ];
    final subscriptions = [
      for (final event in events)
        channel.bind(event).listen((message) {
          if (!isCurrent()) return;
          if (isRiderOrders) {
            _onRiderOrdersChanged?.call();
            return;
          }
          final data = message.tryGetDataAsMap();
          final conversation = data?['conversation'];
          final id = conversationId ??
              (data?['conversation_id'] ??
                      data?['conversationId'] ??
                      (conversation is Map ? conversation['id'] : null))
                  ?.toString();
          if (id != null && !_rememberEvent(event, id, data)) return;
          _onEvent?.call(event, id, data);
        }),
      channel.whenSubscriptionSucceeded().listen((_) {
        if (!isCurrent()) return;
        if (isRiderOrders) {
          _onRiderOrdersChanged?.call();
        } else {
          _onSubscribed?.call(conversationId);
        }
      }),
      channel.onSubscriptionError().listen((_) {
        if (isCurrent()) debugPrint('Reverb channel subscription failed');
      }),
    ];
    _bindings[name] = _ChannelBinding(key, channel, subscriptions);
    channel.subscribe();
  }

  bool _rememberEvent(String event, String id, Map<String, dynamic>? data) {
    final message = data?['message'];
    final messageId =
        (message is Map ? message['id'] : null) ?? data?['message_id'];
    final eventId = switch (event) {
      messageSent => messageId?.toString(),
      conversationRead when data?['last_read_at'] != null =>
        '${data?['reader_user_id']}:${data?['last_read_at']}',
      _ => null,
    };
    if (eventId == null) return true;
    if (!_seenChatEvents.add((event, id, eventId))) return false;
    if (_seenChatEvents.length > 128) {
      _seenChatEvents.remove(_seenChatEvents.first);
    }
    return true;
  }

  void _drop(String name, {bool unsubscribe = true}) {
    final binding = _bindings.remove(name);
    if (binding == null) return;
    if (unsubscribe) binding.channel.unsubscribe();
    for (final subscription in binding.subscriptions) {
      unawaited(subscription.cancel());
    }
  }

  static Map<String, dynamic>? _jsonObject(String body) {
    try {
      final parsed = jsonDecode(body);
      return parsed is Map<String, dynamic> ? parsed : null;
    } on FormatException {
      return null;
    }
  }
}

class _ChannelBinding {
  _ChannelBinding(this.key, this.channel, this.subscriptions);

  final Object key;
  final PrivateChannel channel;
  final List<StreamSubscription<ChannelReadEvent>> subscriptions;
}

class _ChannelAuthorization
    extends EndpointAuthorizableChannelAuthorizationDelegate<
        PrivateChannelAuthorizationData> {
  _ChannelAuthorization(this._authorize);

  final Future<PrivateChannelAuthorizationData> Function(String, String)
      _authorize;

  @override
  EndpointAuthFailedCallback? get onAuthFailed => null;

  @override
  Future<PrivateChannelAuthorizationData> authorizationData(
    String socketId,
    String channelName,
  ) =>
      _authorize(socketId, channelName);
}

class _AuthorizationFailure implements Exception {
  const _AuthorizationFailure([this.status]);

  final int? status;

  @override
  String toString() => 'Reverb authorization failed ($status)';
}

class _ReverbConnection implements PusherChannelsConnection {
  _ReverbConnection(this._open);

  final WebSocketChannel Function() _open;
  WebSocketChannel? _socket;
  StreamSubscription<dynamic>? _events;

  @override
  void connect({
    required PusherChannelsConnectionOnDoneCallback onDoneCallback,
    required PusherChannelsConnectionOnErrorCallback onErrorCallback,
    required PusherChannelsConnectionOnEventCallback onEventCallback,
  }) {
    final socket = _socket = _open();
    _events = socket.stream.listen(
      (event) => onEventCallback(event.toString()),
      onDone: onDoneCallback,
      onError: onErrorCallback,
      cancelOnError: true,
    );
    // The channel also reports handshake errors on its stream.
    unawaited(socket.ready.catchError((Object _) {}));
  }

  @override
  void sendEvent(String eventEncoded) => _socket?.sink.add(eventEncoded);

  @override
  void ping() => sendEvent('{"event":"pusher:ping","data":{}}');

  @override
  Future<void> close() async {
    final socket = _socket;
    _socket = null;
    await _events?.cancel();
    await socket?.sink.close();
  }
}
