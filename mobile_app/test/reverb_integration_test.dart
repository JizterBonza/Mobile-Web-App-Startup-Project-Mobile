import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agriconnect/constants/constants.dart';
import 'package:agriconnect/models/messageModel.dart';
import 'package:agriconnect/models/notificationModel.dart';
import 'package:agriconnect/provider/badge_provider.dart';
import 'package:agriconnect/provider/message_provider.dart';
import 'package:agriconnect/provider/notification_alert_provider.dart';
import 'package:agriconnect/provider/notification_provider.dart';
import 'package:agriconnect/services/api_service.dart';
import 'package:agriconnect/services/local_notification_service.dart';
import 'package:agriconnect/services/message_service.dart';
import 'package:agriconnect/services/notification_service.dart';
import 'package:agriconnect/services/reverb_service.dart';
import 'package:agriconnect/services/reverb_socket_io.dart';
import 'package:agriconnect/services/rider_orders_realtime.dart';
import 'package:agriconnect/services/session_client.dart';
import 'package:agriconnect/widgets/session_realtime.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    dotenv.testLoad(
      fileInput:
          'TEST_URL=https://mobile-api.example\nSTAGING_URL=https://mobile-api.example',
    );
    SharedPreferences.setMockInitialValues({});
    await ApiService.saveAuthSessionFromResponse({
      'token': 'old-token',
      'refresh_token': 'refresh-token',
      'user_id': 7,
      'user_type': 'customer',
    });
  });

  test('native Reverb uses Origin, current bearer and a new socket ID',
      () async {
    final server = await _PusherServer.open();
    addTearDown(server.close);
    final requests = <http.Request>[];
    final pendingThread = Completer<http.Response>();
    final events = <(String, String?)>[];
    final messagePayloads = <Map<String, dynamic>?>[];
    final subscribed = <String?>[];
    final service = ReverbService(socketFactory: server.connect);
    addTearDown(service.stop);

    await http.runWithClient(
      () async {
        service.start(
          userId: '7',
          onEvent: (name, id, data) {
            events.add((name, id));
            if (name == ReverbService.messageSent) messagePayloads.add(data);
          },
          onSubscribed: subscribed.add,
        );
        await _until(() => subscribed.length == 1);
        expect(server.origins, ['https://klasmeyt.agrify-connect.com']);
        expect(subscribed, [null]);
        expect(requests.map((r) => r.url.path), [
          '/api/broadcasting/auth',
          '/api/refresh',
          '/api/broadcasting/auth',
        ]);
        expect(requests.first.url.host, 'mobile-api.example');
        expect(requests.first.headers['authorization'], 'Bearer old-token');
        expect(requests.last.headers['authorization'], 'Bearer new-token');
        expect(jsonDecode(requests.last.body), {
          'socket_id': '1.1',
          'channel_name': 'private-App.Models.User.7',
        });

        service.setConversation('12');
        await _until(() => subscribed.contains('12'));
        for (final channel in [
          'private-App.Models.User.7',
          'private-shop-conversation.12',
        ]) {
          server.send(ReverbService.messageSent, channel: channel, data: {
            'conversation_id': 12,
            'message': {'id': 55, 'sender_user_id': 8},
          });
          server.send(ReverbService.conversationRead, channel: channel, data: {
            'conversation_id': 12,
            'reader_user_id': 8,
            'last_read_at': '2026-12-02T00:00:00Z',
          });
        }
        server.send(
          ReverbService.notificationsChanged,
          channel: 'private-App.Models.User.7',
          data: {'user_id': 7},
        );
        await _until(() => events.length >= 3);
        expect(events, [
          (ReverbService.messageSent, '12'),
          (ReverbService.conversationRead, '12'),
          (ReverbService.notificationsChanged, null),
        ]);
        expect(messagePayloads, [
          {
            'conversation_id': 12,
            'message': {'id': 55, 'sender_user_id': 8},
          },
        ]);

        service.setConversation('24');
        await _until(
            () => requests.any((r) => r.body.contains('conversation.24')));
        service.setConversation('30');
        await _until(
            () => requests.any((r) => r.body.contains('conversation.30')));
        pendingThread.complete(http.Response('{"auth":"late"}', 200));
        await _until(
            () => server.unsubscribes.contains('private-shop-conversation.12'));

        await server.sockets.last.close();
        await _until(() => subscribed.length == 3);
        expect(server.origins,
            List.filled(2, 'https://klasmeyt.agrify-connect.com'));
        expect(jsonDecode(requests.last.body), {
          'socket_id': '2.1',
          'channel_name': 'private-App.Models.User.7',
        });
        expect(requests.where((r) => r.body.contains('conversation.30')),
            hasLength(1));
        expect(server.subscribes, [
          'private-App.Models.User.7',
          'private-shop-conversation.12',
          'private-App.Models.User.7',
        ]);
        service.stop();
        await _until(() => server.closed == 2);
      },
      () => SessionClient(MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/refresh')) {
          return http.Response('{"token":"new-token"}', 200);
        }
        if (request.headers['authorization'] == 'Bearer old-token') {
          return http.Response('{}', 401);
        }
        final channel =
            (jsonDecode(request.body) as Map)['channel_name'] as String;
        if (channel.endsWith('.24')) return pendingThread.future;
        if (channel.endsWith('.30')) {
          return http.Response('{}', 403);
        }
        return http.Response('{"auth":"signed"}', 200);
      })),
    );
  });

  test('rider orders authorize, refresh on reconnect, and unsubscribe',
      () async {
    await ApiService.saveAuthSessionFromResponse({
      'token': 'rider-token',
      'user_id': 7,
      'user_type': 'rider',
    });
    final server = await _PusherServer.open();
    addTearDown(server.close);
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{"auth":"signed"}', 200);
    });
    addTearDown(client.close);
    final service =
        ReverbService(socketFactory: server.connect, httpClient: client);
    addTearDown(service.stop);
    const channel = ReverbService.riderOrdersChannel;
    var refreshes = 0;
    final accountSubscriptions = <String?>[];
    service.start(
      userId: '7',
      onEvent: (_, __, ___) =>
          fail('Rider order events are not account events'),
      onSubscribed: accountSubscriptions.add,
    );
    await _until(() => accountSubscriptions.length == 1);
    expect(server.subscribes, ['private-App.Models.User.7']);

    service.setRiderOrdersListener(() => refreshes++);
    await _until(() => refreshes == 1);
    server.send(ReverbService.riderOrdersChanged, channel: channel);
    await _until(() => refreshes == 2);
    await server.sockets.last.close();
    await _until(() => refreshes == 3);
    final riderRequests = requests.where((request) =>
        (jsonDecode(request.body) as Map)['channel_name'] == channel);
    expect(riderRequests.map((request) => request.url.toString()),
        List.filled(2, 'https://mobile-api.example/api/broadcasting/auth'));
    expect(riderRequests.map((request) => request.headers['authorization']),
        List.filled(2, 'Bearer rider-token'));
    expect(
        riderRequests.map((request) => jsonDecode(request.body)['socket_id']),
        ['1.1', '2.1']);

    service.setRiderOrdersListener(null);
    await _until(() => server.unsubscribes.contains(channel));
    expect(refreshes, 3);
    expect(server.sockets.length, 2);
  });

  test('a late 401 cannot retry with another account token', () async {
    final started = Completer<void>();
    final pending = Completer<http.Response>();
    final client = SessionClient(MockClient((request) {
      expect(request.headers['authorization'], 'Bearer old-token');
      started.complete();
      return pending.future;
    }));
    addTearDown(client.close);

    final request = client.post(
      Uri.parse('https://mobile-api.example/api/broadcasting/auth'),
      headers: {'Authorization': 'Bearer old-token'},
    );
    await started.future;
    await ApiService.saveAuthSessionFromResponse({
      'token': 'other-account-token',
      'user_id': 8,
      'user_type': 'customer',
    });
    pending.complete(http.Response('{}', 401));

    expect((await request).statusCode, 401);
    expect(await ApiService.getToken(), 'other-account-token');
  });

  test('notification pages stay visible until a realtime refresh succeeds',
      () async {
    final api = _Notifications();
    final provider = NotificationProvider(notificationService: api);
    addTearDown(provider.dispose);
    provider.openList(Object());
    await provider.fetchNotifications();
    await provider.loadMoreNotifications();
    expect(provider.notifications.map((item) => item.id), [1, 2]);

    api.failList = true;
    await provider.refreshOpenList();
    expect(provider.notifications.map((item) => item.id), [1, 2]);
    expect(provider.currentPage, 2);

    api.failList = false;
    await provider.refreshOpenList();
    expect(provider.notifications.map((item) => item.id), [1]);
    expect(provider.currentPage, 1);
  });

  testWidgets('only the current rider session watches available orders',
      (tester) async {
    final reverb = _Realtime();
    late RiderOrdersRealtime riderOrders;
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => MessageProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => BadgeProvider()),
      ],
      child: SessionRealtime(
        reverb: reverb,
        child: Builder(builder: (context) {
          riderOrders = context.read<RiderOrdersRealtime>();
          return const SizedBox();
        }),
      ),
    ));
    await tester.pump();
    final stopCustomer = riderOrders.watch(() {});
    expect(reverb.riderListener, isNull);

    await ApiService.saveAuthSessionFromResponse({
      'token': 'rider-token',
      'user_id': 8,
      'user_type': 'rider',
    });
    await tester.pump();
    expect(reverb.userId, '8');
    expect(reverb.riderListener, isNull);
    var refreshes = 0;
    final stopRider = riderOrders.watch(() => refreshes++);
    stopCustomer();
    reverb.riderListener!();
    expect(refreshes, 1);

    await ApiService.clearToken();
    expect(reverb.userId, isNull);
    expect(reverb.riderListener, isNull);
    stopRider();
    await tester.pumpWidget(const SizedBox());
  });

  test('the inbox treats a breeder sender as the customer side', () {
    final conversation = ConversationModel.fromJson({
      'id': 12,
      'last_sender': {'role': 'breeder'},
    });
    expect(conversation.lastMessageSide, 'outgoing');
  });

  testWidgets('refreshes a breeder’s active screens and stays idle between events',
      (tester) async {
    await ApiService.saveAuthSessionFromResponse({
      'token': 'breeder-token',
      'user_id': 7,
      'user_type': 'breeder',
    });
    final messagesApi = _Messages();
    final notificationsApi = _Notifications();
    final messages = MessageProvider(messageService: messagesApi);
    final notifications =
        NotificationProvider(notificationService: notificationsApi);
    final badges = BadgeProvider();
    final reverb = _Realtime();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: messages),
        ChangeNotifierProvider.value(value: notifications),
        ChangeNotifierProvider.value(value: badges),
      ],
      child: SessionRealtime(reverb: reverb, child: const SizedBox()),
    ));
    await tester.pump();
    expect(reverb.userId, '7');

    final threadScreen = Object();
    messages.openThread(threadScreen);
    await messages.loadConversation(12);
    expect(reverb.thread, '12');
    reverb.event!(ReverbService.messageSent, '12', null);
    reverb.event!(ReverbService.conversationRead, '12', null);
    reverb.event!(ReverbService.notificationsChanged, null, null);
    await tester.pump(const Duration(milliseconds: 200));
    expect(messagesApi.inboxRequests, 1);
    expect(messagesApi.threadRequests, 2);
    expect(messages.activeThread?.messages, hasLength(1));
    expect(messages.unreadCount, 3);
    expect(badges.unreadNotifications, 9);
    expect(notificationsApi.listRequests, 0);

    notifications.openList(Object());
    reverb.subscribed!(null);
    reverb.subscribed!('12');
    await tester.pump(const Duration(milliseconds: 200));
    expect(notificationsApi.listRequests, 1);
    expect(messagesApi.inboxRequests, 2);
    expect(messagesApi.threadRequests, 3);

    await tester.pump(const Duration(seconds: 10));
    expect(messagesApi.inboxRequests, 2);
    expect(messagesApi.threadRequests, 3);
    expect(notificationsApi.listRequests, 1);

    final pending = Completer<Map<String, dynamic>>();
    messagesApi.nextThread = pending.future;
    final refresh = messages.refreshRealtimeThread('12');
    messages.closeThread(threadScreen);
    pending.complete(_thread(12));
    expect(await refresh, isFalse);
    expect(reverb.thread, isNull);
    expect(messages.activeThread, isNull);

    await ApiService.clearToken();
    expect(reverb.userId, isNull);
    expect(badges.unreadNotifications, 0);
    await ApiService.saveAuthSessionFromResponse({
      'token': 'next-token',
      'user_id': 8,
      'user_type': 'customer',
    });
    await tester.pump();
    expect(reverb.userId, '8');
    expect(reverb.thread, isNull);
    await tester.pumpWidget(const SizedBox());
    messages.dispose();
    notifications.dispose();
    badges.dispose();
  });

  testWidgets('asks once and keeps the preference when permission is denied',
      (tester) async {
    final local = _LocalNotifications()..granted = false;
    final alerts = NotificationAlertProvider(service: local);
    final reverb = _Realtime();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => MessageProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => BadgeProvider()),
        ChangeNotifierProvider.value(value: alerts),
      ],
      child: MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(),
        builder: (context, child) => SessionRealtime(
          navigatorKey: navigator,
          reverb: reverb,
          child: child!,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Allow pop-up notifications?'), findsOneWidget);
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(local.permissionRequests, 1);
    expect(alerts.optedIn, isTrue);
    expect(alerts.enabled, isFalse);

    local.granted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(alerts.enabled, isTrue);
    expect(find.text('Allow pop-up notifications?'), findsNothing);

    await alerts.setEnabled(false);
    final reloaded = NotificationAlertProvider(service: local);
    await reloaded.refreshPermission();
    expect(reloaded.optedIn, isFalse);
    expect(reloaded.needsPrompt, isFalse);
    expect(reloaded.enabled, isFalse);
    await tester.pumpWidget(const SizedBox());
    alerts.dispose();
    reloaded.dispose();
  });

  testWidgets('alerts for incoming messages and new unread notifications',
      (tester) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(AppConfig.popupNotificationsPreferenceKey, true);
    final local = _LocalNotifications();
    final alerts = NotificationAlertProvider(service: local);
    final reverb = _Realtime();
    final inbox = _Messages();
    final notifications = _Notifications()
      ..rows = [_notificationRow(1, 'Existing notification')];
    final badges = BadgeProvider();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(
            create: (_) => MessageProvider(messageService: inbox)),
        ChangeNotifierProvider(
          create: (_) =>
              NotificationProvider(notificationService: notifications),
        ),
        ChangeNotifierProvider.value(value: badges),
        ChangeNotifierProvider.value(value: alerts),
      ],
      child: SessionRealtime(reverb: reverb, child: const SizedBox()),
    ));
    await tester.pump();

    Future<void> flushEvents() async {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
    }

    reverb.subscribed!(null);
    await flushEvents();
    expect(notifications.listRequests, 1);
    expect(local.posted, isEmpty);

    reverb.event!(ReverbService.messageSent, '12', {
      'message': {'id': 91, 'sender_user_id': '7', 'body': 'My reply'},
    });
    reverb.event!(ReverbService.messageSent, '12', {
      'message': {'id': 92, 'sender_user_id': 8, 'body': 'Incoming reply'},
    });
    reverb.event!(ReverbService.conversationRead, '12', null);
    notifications.rows = [
      _notificationRow(2, 'New order'),
      _notificationRow(1, 'Existing notification', read: true),
    ];
    reverb.event!(ReverbService.notificationsChanged, null, null);
    await flushEvents();
    expect(local.posted, [
      ('New message', 'Incoming reply'),
      ('New order', 'Order update'),
    ]);
    expect(badges.unreadNotifications, 9);

    reverb.event!(ReverbService.notificationsChanged, null, null);
    await flushEvents();
    expect(local.posted, hasLength(2));

    inbox.rows = [
      ConversationModel(
        id: 12,
        shopId: 5,
        shopName: 'Farm',
        avatarUrl: null,
        lastMessage: 'Confirmed through the inbox',
        lastMessageSide: 'incoming',
        unread: true,
      ),
    ];
    reverb.event!(ReverbService.messageSent, '12', {
      'message': {'id': 93},
    });
    await flushEvents();
    expect(local.posted.last, ('New message', 'Confirmed through the inbox'));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    notifications.rows = [_notificationRow(3, 'Background arrival')];
    reverb.event!(ReverbService.notificationsChanged, null, null);
    reverb.event!(ReverbService.messageSent, '12', {
      'message': {'id': 94, 'sender_user_id': 8},
    });
    await flushEvents();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await flushEvents();
    expect(local.posted, hasLength(3));

    notifications.rows = [_notificationRow(4, 'Reconnect catch-up')];
    reverb.subscribed!(null);
    await flushEvents();
    expect(local.posted, hasLength(3));

    await alerts.setEnabled(false);
    final listRequests = notifications.listRequests;
    final inboxRequests = inbox.inboxRequests;
    reverb.event!(ReverbService.notificationsChanged, null, null);
    reverb.event!(ReverbService.messageSent, '12', {
      'message': {'id': 95, 'sender_user_id': 8},
    });
    await flushEvents();
    expect(local.posted, hasLength(3));
    expect(local.clearRequests, 1);
    expect(inbox.inboxRequests, inboxRequests + 1);
    expect(notifications.listRequests, listRequests);
    expect(badges.unreadNotifications, 9);

    await alerts.setEnabled(true);
    await flushEvents();
    final oldEvent = reverb.event!;
    final pending = Completer<Map<String, dynamic>>();
    notifications.nextList = pending.future;
    reverb.event!(ReverbService.notificationsChanged, null, null);
    await flushEvents();
    await ApiService.clearToken();
    pending.complete(_Notifications.response([
      _notificationRow(5, 'Old account arrival'),
    ]));
    oldEvent(ReverbService.messageSent, '12', {
      'message': {'id': 98, 'sender_user_id': 8},
    });
    await flushEvents();
    expect(local.posted, hasLength(3));
    expect(badges.unreadNotifications, 0);
    expect(
        preferences.getBool(AppConfig.popupNotificationsPreferenceKey), isTrue);

    await tester.pumpWidget(const SizedBox());
    alerts.dispose();
    badges.dispose();
  });
}

class _RealHttpOverrides extends HttpOverrides {}

class _PusherServer {
  _PusherServer(this.server);
  final HttpServer server;
  final sockets = <WebSocket>[];
  final origins = <String?>[];
  final subscribes = <String>[];
  final unsubscribes = <String>[];
  int closed = 0;

  static Future<_PusherServer> open() async {
    final fake =
        _PusherServer(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    fake.server.listen((request) async {
      fake.origins.add(request.headers.value('origin'));
      final socket = await WebSocketTransformer.upgrade(request);
      fake.sockets.add(socket);
      fake.send('pusher:connection_established', data: {
        'socket_id': '${fake.sockets.length}.1',
        'activity_timeout': 120,
      });
      socket.listen((wire) {
        final message = jsonDecode(wire as String) as Map;
        final data = message['data'] as Map;
        if (message['event'] == 'pusher:subscribe') {
          final channel = data['channel'] as String;
          fake.subscribes.add(channel);
          fake.send('pusher_internal:subscription_succeeded', channel: channel);
        } else if (message['event'] == 'pusher:unsubscribe') {
          fake.unsubscribes.add(data['channel'] as String);
        }
      }, onDone: () => fake.closed++);
    });
    return fake;
  }

  WebSocketChannel connect(Uri uri, String origin) {
    expect(uri.scheme, 'wss');
    expect(uri.host, 'ws-klasmeyt.agrify-connect.com');
    expect(uri.port, 443);
    expect(uri.path, '/app/lzq8t2nyv6c1sser1pai');
    return HttpOverrides.runWithHttpOverrides(
      () => openReverbSocket(
        uri.replace(scheme: 'ws', host: '127.0.0.1', port: server.port),
        origin,
      ),
      _RealHttpOverrides(),
    );
  }

  void send(String event,
      {String? channel, Map<String, Object?> data = const {}}) {
    sockets.last.add(jsonEncode({
      'event': event,
      if (channel != null) 'channel': channel,
      'data': jsonEncode(data),
    }));
  }

  Future<void> close() async {
    for (final socket in sockets) {
      await socket.close();
    }
    await server.close(force: true);
  }
}

Future<void> _until(bool Function() ready) async {
  final watch = Stopwatch()..start();
  while (!ready()) {
    if (watch.elapsed > const Duration(seconds: 7)) {
      fail('Timed out waiting for Reverb');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Map<String, dynamic> _thread(dynamic id) => {
      'success': true,
      'data': ConversationThread.fromJson({
        'conversation': {'id': id},
        'messages': [
          {'id': 10, 'type': 'text', 'body': 'Hello'},
          {'id': 10, 'type': 'text', 'body': 'Hello'},
        ],
      }),
    };

class _Messages extends MessageService {
  int inboxRequests = 0;
  int threadRequests = 0;
  List<ConversationModel> rows = [];
  Future<Map<String, dynamic>>? nextThread;

  @override
  Future<Map<String, dynamic>> fetchConversations() async {
    inboxRequests++;
    return {
      'success': true,
      'data': ConversationListResponse(conversations: rows, unreadCount: 3)
    };
  }

  @override
  Future<Map<String, dynamic>> fetchUnreadCount() async =>
      {'success': true, 'data': 3};

  @override
  Future<Map<String, dynamic>> fetchConversation(dynamic conversationId) async {
    threadRequests++;
    return nextThread == null ? _thread(conversationId) : await nextThread!;
  }
}

class _Notifications extends NotificationService {
  int listRequests = 0;
  bool failList = false;
  List<Map<String, Object?>>? rows;
  Future<Map<String, dynamic>>? nextList;

  static Map<String, dynamic> response(
    List<Map<String, Object?>> rows, {
    int page = 1,
  }) =>
      {
        'success': true,
        'data': NotificationPaginatedResponse.fromJson({
          'current_page': page,
          'last_page': 2,
          'data': rows,
        }),
      };

  @override
  Future<Map<String, dynamic>> fetchNotifications({
    int page = 1,
    int perPage = 20,
    String? type,
    String? category,
  }) async {
    listRequests++;
    if (failList) return {'success': false};
    if (nextList case final pending?) return pending;
    return response(rows ?? [_notificationRow(page, '')], page: page);
  }

  @override
  Future<Map<String, dynamic>> getUnreadCount() async =>
      {'success': true, 'data': 9};
}

Map<String, Object?> _notificationRow(
  int id,
  String title, {
  bool read = false,
}) =>
    {
      'id': id,
      'user_id': 7,
      'title': title,
      'message': 'Order update',
      'read': read,
      'created_at': '2026-12-02T00:00:00Z',
      'updated_at': '2026-12-02T00:00:00Z',
    };

class _LocalNotifications extends LocalNotificationService {
  bool granted = true;
  int permissionRequests = 0;
  int clearRequests = 0;
  final posted = <(String, String)>[];

  @override
  bool get isSupported => true;

  @override
  Future<bool> permissionGranted() async => granted;

  @override
  Future<void> requestPermission() async => permissionRequests++;

  @override
  Future<void> show({required String title, required String body}) async {
    posted.add((title, body));
  }

  @override
  Future<void> clearDelivered() async => clearRequests++;
}

class _Realtime extends ReverbService {
  String? userId;
  String? thread;
  ReverbEventCallback? event;
  void Function(String?)? subscribed;
  VoidCallback? riderListener;

  @override
  void start({
    required String userId,
    required ReverbEventCallback onEvent,
    required void Function(String?) onSubscribed,
  }) {
    this.userId = userId;
    event = onEvent;
    subscribed = onSubscribed;
  }

  @override
  void setConversation(String? id) => thread = id;

  @override
  void setRiderOrdersListener(VoidCallback? listener) =>
      riderListener = listener;

  @override
  void stop() {
    userId = null;
    thread = null;
    event = null;
    subscribed = null;
    riderListener = null;
  }
}
