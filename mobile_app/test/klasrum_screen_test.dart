import 'dart:async';
import 'dart:convert';

import 'package:agriconnect/provider/badge_provider.dart';
import 'package:agriconnect/provider/klasrum_provider.dart';
import 'package:agriconnect/provider/message_provider.dart';
import 'package:agriconnect/screens/customer/breeder/breederPostDetails.dart';
import 'package:agriconnect/screens/customer/breeder/breederSearchInterface.dart';
import 'package:agriconnect/screens/customer/breeder/breeder_my_posts.dart';
import 'package:agriconnect/screens/customer/breederNewsfeed.dart';
import 'package:agriconnect/screens/customer/klasrumScreen.dart';
import 'package:agriconnect/services/api_service.dart';
import 'package:agriconnect/services/breeder_posts_service.dart';
import 'package:agriconnect/services/shops_service.dart';
import 'package:agriconnect/utils/auth_flow_helper.dart';
import 'package:agriconnect/widgets/breeder_post_reactions.dart';
import 'package:agriconnect/widgets/login_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<_KlasrumProvider> pumpKlasrum(WidgetTester tester,
      {String? userType,
      BreederPostsService? postsService,
      List<Map<String, dynamic>>? posts,
      bool canLike = true}) async {
    SharedPreferences.setMockInitialValues({
      if (userType != null) 'auth_token': 'test-token',
      if (userType != null) 'user_type': userType,
    });
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final klasrum = _KlasrumProvider(
        postsService: postsService, suppliedPosts: posts, canLike: canLike);
    addTearDown(klasrum.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<KlasrumProvider>.value(value: klasrum),
          ChangeNotifierProvider<BadgeProvider>(
              create: (_) => _BadgeProvider()),
          ChangeNotifierProvider<MessageProvider>(
              create: (_) => _MessageProvider()),
        ],
        child: const MaterialApp(home: KlasrumScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return klasrum;
  }

  testWidgets('like changes are shared between Klasrum and post details',
      (tester) async {
    dotenv.testLoad(fileInput: 'TEST_URL=https://example.com');
    addTearDown(dotenv.clean);
    final methods = <String>[];
    final pendingLike = Completer<http.Response>();
    var rejectUnlike = true;
    final service = BreederPostsService(httpClient: MockClient((request) async {
      if (request.method == 'GET') {
        expect(request.url.path, '/api/breeder-posts/101/comments');
        return http.Response('{"success":true,"data":[]}', 200);
      }
      methods.add(request.method);
      if (request.method == 'PUT') return pendingLike.future;
      if (rejectUnlike) return http.Response('{"success":false}', 500);
      return http.Response(
          '{"success":true,"data":{"post_id":101,"is_liked":false,"likes_count":5,"comments_count":2}}',
          200);
    }));
    final provider =
        await pumpKlasrum(tester, userType: 'customer', postsService: service);

    Finder icon(String name) => find.byWidgetPredicate(
          (widget) =>
              widget is SvgPicture &&
              widget.bytesLoader == SvgAssetLoader('assets/icons/$name.svg'),
        );
    final likeIcon = icon('like');
    expect(tester.widget<SvgPicture>(likeIcon).colorFilter, isNull);
    expect(icon('comment'), findsOneWidget);
    final like = find.byTooltip('Like post');
    await tester.ensureVisible(like);
    await tester.tap(like);
    await tester.pump();
    expect(methods, ['PUT']);
    expect(provider.isUpdatingLike('101'), isTrue);
    await tester.tap(like);
    await tester.pump();
    expect(methods, ['PUT']);

    pendingLike.complete(http.Response(
        '{"success":true,"data":{"post_id":101,"is_liked":true,"likes_count":6,"comments_count":2}}',
        200));
    await tester.pumpAndSettle();
    final unlike = find.byTooltip('Unlike post');
    final reactions = find.byType(BreederPostReactions);
    expect(unlike, findsOneWidget);
    expect(tester.widget<SvgPicture>(likeIcon).colorFilter,
        const ColorFilter.mode(Colors.red, BlendMode.srcIn));
    expect(find.descendant(of: reactions, matching: find.text('6')),
        findsOneWidget);
    expect(find.descendant(of: reactions, matching: find.text('2')),
        findsOneWidget);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push<void>(MaterialPageRoute(
      builder: (_) => BreederPostDetails(post: provider.posts.single),
    )));
    await tester.pumpAndSettle();
    await tester.ensureVisible(unlike);
    await tester.tap(unlike);
    await tester.pumpAndSettle();
    expect(unlike, findsOneWidget);
    expect(find.text('Unable to update the like.'), findsOneWidget);
    expect(find.descendant(of: reactions, matching: find.text('6')),
        findsOneWidget);

    rejectUnlike = false;
    await tester.tap(unlike);
    await tester.pumpAndSettle();
    expect(methods, ['PUT', 'DELETE', 'DELETE']);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(like, findsOneWidget);
    expect(tester.widget<SvgPicture>(likeIcon).colorFilter, isNull);
    expect(find.descendant(of: reactions, matching: find.text('5')),
        findsOneWidget);
  });

  testWidgets('a guest is asked to sign in before liking', (tester) async {
    await pumpKlasrum(tester);
    final like = find.byTooltip('Like post');
    await tester.ensureVisible(like);
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(find.byType(LoginDialog), findsOneWidget);
  });

  testWidgets('Newsfeed loads and manages the server comment thread',
      (tester) async {
    dotenv.testLoad(fileInput: 'TEST_URL=https://example.com');
    addTearDown(dotenv.clean);
    final history = <String>[];
    var rejectCreate = true;
    Map<String, dynamic> comment(int id, String body, {bool own = false}) => {
          'id': id,
          'post_id': 101,
          'body': body,
          'author': {'name': own ? 'Test customer' : 'Maria Santos'},
          'created_at': '2026-08-05T07:05:00.000000Z',
          'can_edit': own,
          'can_delete': own,
        };
    http.Response json(Object data, {int status = 200, String? cursor}) =>
        http.Response(
            jsonEncode({
              'success': true,
              'data': data,
              'meta': {'next_cursor': cursor, 'has_more': cursor != null},
            }),
            status);
    final service = BreederPostsService(httpClient: MockClient((request) async {
      final cursor = request.url.queryParameters['cursor'];
      history.add(request.method);
      expect(request.headers['authorization'], 'Bearer test-token');
      switch (request.method) {
        case 'GET':
          expect(request.url.path, '/api/breeder-posts/101/comments');
          if (cursor == null) {
            return json([comment(501, 'Thanks for the update.')],
                cursor: 'comments/+');
          }
          expect(cursor, 'comments/+');
          return json([comment(502, 'Another existing comment.')]);
        case 'POST':
          expect(request.url.path, '/api/breeder-posts/101/comments');
          expect(jsonDecode(request.body), {'body': 'My new comment'});
          if (rejectCreate) {
            return http.Response(
                '{"success":false,"errors":{"body":["Cannot save yet."]}}',
                422);
          }
          return json({
            'post_id': 101,
            'comment': comment(503, 'My new comment', own: true),
            'likes_count': 5,
            'comments_count': 3,
            'is_liked': true,
          }, status: 201);
        case 'PATCH':
          expect(request.url.path, '/api/breeder-posts/101/comments/503');
          expect(jsonDecode(request.body), {'body': 'Edited comment'});
          return json({
            'post_id': 101,
            'comment': comment(503, 'Edited comment', own: true),
            'likes_count': 5,
            'comments_count': 3,
            'is_liked': true,
          });
        case 'DELETE':
          expect(request.url.path, '/api/breeder-posts/101/comments/503');
          return json({
            'post_id': 101,
            'deleted_comment_id': 503,
            'likes_count': 5,
            'comments_count': 2,
            'is_liked': true,
          });
        default:
          fail('Unexpected request $request');
      }
    }));
    final provider = await pumpKlasrum(tester,
        userType: 'customer',
        postsService: service,
        posts: [
          {
            'id': 101,
            'title': 'Farm update',
            'status': 'published',
            'can_comment': true,
            'comments_count': 2,
          }
        ]);

    await tester.tap(find.byTooltip('View comments'));
    await tester.pumpAndSettle();
    expect(find.text('Maria Santos'), findsOneWidget);
    expect(find.byTooltip('Comment actions'), findsNothing);
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.text('Another existing comment.'), findsOneWidget);

    final composer = find.byType(TextField).last;
    await tester.enterText(composer, '  My new comment  ');
    await tester.tap(find.byTooltip('Send comment'));
    await tester.pumpAndSettle();
    expect(find.text('Cannot save yet.'), findsOneWidget);
    expect(find.text('  My new comment  '), findsOneWidget);
    expect(provider.postReaction('101'), isNull);

    rejectCreate = false;
    await tester.tap(find.byTooltip('Send comment'));
    await tester.pumpAndSettle();
    expect(find.text('My new comment'), findsOneWidget);
    expect(provider.postReaction('101')?.commentsCount, 3);
    expect(provider.postReaction('101')?.isLiked, isTrue);

    final menu = find.byTooltip('Comment actions');
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit comment'));
    await tester.pumpAndSettle();
    await tester.enterText(composer, 'Edited comment');
    await tester.tap(find.byTooltip('Save comment'));
    await tester.pumpAndSettle();
    expect(find.text('Edited comment'), findsOneWidget);

    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete comment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Edited comment'), findsNothing);
    expect(provider.postReaction('101')?.commentsCount, 2);
    expect(history, ['GET', 'GET', 'POST', 'POST', 'PATCH', 'DELETE']);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    final reactions = find.byType(BreederPostReactions);
    expect(find.descendant(of: reactions, matching: find.text('2')),
        findsOneWidget);
    expect(find.byTooltip('Unlike post'), findsOneWidget);
  });

  testWidgets('Newsfeed and breeder search share confirmed follow state',
      (tester) async {
    dotenv.testLoad(fileInput: 'TEST_URL=https://example.com');
    addTearDown(dotenv.clean);
    final methods = <String>[];
    var rejectUnfollow = true;
    final service = BreederPostsService(httpClient: MockClient((request) async {
      expect(request.url.path, '/api/breeders/25/follow');
      methods.add(request.method);
      if (request.method == 'DELETE' && rejectUnfollow) {
        return http.Response('{"success":false}', 500);
      }
      return http.Response(
          jsonEncode({
            'success': true,
            'data': {'breeder_id': 25, 'is_following': request.method == 'PUT'},
          }),
          200);
    }));
    await pumpKlasrum(tester,
        userType: 'breeder',
        postsService: service,
        posts: [
          for (final id in [101, 102])
            {
              'id': id,
              'title': 'Farm update $id',
              'author': {
                'id': 25,
                'name': 'Breeder',
                'can_follow': true,
                'is_following': false,
              },
            }
        ]);
    expect(find.text('Follow'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Follow breeder').first);
    await tester.pumpAndSettle();
    expect(find.text('Following'), findsNWidgets(2));

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push<void>(MaterialPageRoute(
      builder: (_) => BreederSearchInterface(service: _BreederShops()),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Following'), findsOneWidget);
    expect(find.text('Farm without breeder ID'), findsOneWidget);
    expect(find.text('Follow'), findsNothing);
    await tester.tap(find.byTooltip('Unfollow breeder'));
    await tester.pumpAndSettle();
    expect(find.text('Following'), findsOneWidget);
    expect(find.text('Unable to update the follow.'), findsOneWidget);

    rejectUnfollow = false;
    await tester.tap(find.byTooltip('Unfollow breeder'));
    await tester.pumpAndSettle();
    expect(find.text('Follow'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Follow'), findsNWidgets(2));
    expect(methods, ['PUT', 'DELETE', 'DELETE']);
  });

  testWidgets('posts with can_like false keep a read-only reaction',
      (tester) async {
    await pumpKlasrum(tester, userType: 'breeder', canLike: false);
    final reaction = find.descendant(
      of: find.byTooltip('Like post'),
      matching: find.byType(InkWell),
    );
    expect(tester.widget<InkWell>(reaction).onTap, isNull);
  });

  test('breeder accounts use the customer dashboard', () async {
    final role = await AuthFlowHelper.resolveUserType({'user_type': 'breeder'});
    expect(AuthFlowHelper.validUserTypes, contains(role));
    expect(AuthFlowHelper.dashboardRouteFor(role!), '/customerDashboard');
  });

  testWidgets(
      'only breeders see post actions while both roles can read the feed',
      (tester) async {
    await pumpKlasrum(tester);
    expect(find.text('My Posts'), findsNothing);
    expect(find.byTooltip('Create post'), findsNothing);

    await ApiService.saveAuthSessionFromResponse({
      'token': 'customer-token',
      'user_type': 'customer',
    });
    await tester.pumpAndSettle();
    expect(find.text('A Simple Daily Coop Checklist'), findsOneWidget);
    expect(find.text('My Posts'), findsNothing);
    expect(find.byTooltip('Create post'), findsNothing);

    await ApiService.saveAuthSessionFromResponse({
      'token': 'breeder-token',
      'user_type': 'breeder',
    });
    await tester.pumpAndSettle();
    expect(find.text('A Simple Daily Coop Checklist'), findsOneWidget);
    expect(find.text('My Posts'), findsOneWidget);
    expect(find.byTooltip('Create post'), findsOneWidget);

    await ApiService.saveAuthSessionFromResponse({
      'token': 'customer-token',
      'user_type': 'customer',
    });
    await tester.pumpAndSettle();
    expect(find.text('My Posts'), findsNothing);
    expect(find.byTooltip('Create post'), findsNothing);
  });

  for (final (size, textScale) in [
    (const Size(390, 760), 1.0),
    (const Size(320, 640), 2.0),
  ]) {
    testWidgets('My Posts opens from the header at ${size.width}px',
        (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({
        'auth_token': 'breeder-token',
        'user_type': 'breeder',
      });
      dotenv.testLoad(fileInput: 'TEST_URL=https://example.com');
      addTearDown(dotenv.clean);
      final service =
          BreederPostsService(httpClient: MockClient((request) async {
        expect(request.url.path, '/api/breeder-posts/mine');
        return http.Response('{"success":true,"data":[]}', 200);
      }));

      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => SingleChildScrollView(
              child: BreederNewsfeed(
                posts: const [],
                onAddPost: () {},
                onManagePosts: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => BreederMyPosts(service: service),
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final myPosts = find.text('My Posts');
      final heading = tester.getRect(find.text('KLASRUM'));
      final search = tester.getRect(find.byType(TextField));
      final button = tester.getRect(
        find.ancestor(of: myPosts, matching: find.byType(InkWell)),
      );
      expect(button.right, closeTo(size.width - 16, 0.1));
      expect(button.bottom, lessThan(search.top));
      if (textScale == 1.0) {
        expect(button.left, greaterThan(heading.right));
      } else {
        expect(button.top, greaterThan(heading.bottom));
      }
      expect(
        tester.getCenter(find.byTooltip('Create post')).dy,
        closeTo(search.center.dy, 0.1),
      );
      await tester.enterText(find.byType(TextField), 'farm');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(myPosts);
      await tester.pumpAndSettle();
      expect(find.byType(BreederMyPosts), findsOneWidget);
      expect(find.text('You have no posts or drafts yet.'), findsOneWidget);
    });
  }

  testWidgets('uses blue category chip colors and filters articles',
      (tester) async {
    await pumpKlasrum(tester);
    await tester.tap(find.text('Articles'));
    await tester.pumpAndSettle();
    final all = find.text('All');
    final breeding = find.text('Breeding');

    Finder chipFill(Finder label, Color color) => find.ancestor(
          of: label,
          matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.color == color,
          ),
        );

    const selected = Color(0xFF3155B7);
    const unselected = Color(0xFFE9EFFC);
    expect(chipFill(all, selected), findsOneWidget);
    expect(chipFill(breeding, unselected), findsOneWidget);
    final inactiveChip =
        tester.widget<Material>(chipFill(breeding, unselected));
    expect(
      (inactiveChip.shape as RoundedRectangleBorder).side.color,
      const Color(0xFFA7B9EA),
    );

    await tester.tap(breeding);
    await tester.pumpAndSettle();
    expect(chipFill(breeding, selected), findsOneWidget);
    expect(find.text('No articles yet'), findsOneWidget);

    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(chipFill(all, selected), findsOneWidget);
    expect(find.text('No articles yet'), findsNothing);
  });

  testWidgets('keeps the header and tabs fixed while Klasrum content scrolls',
      (tester) async {
    final klasrum = await pumpKlasrum(tester);

    expect(find.byType(BreederNewsfeed), findsOneWidget);
    expect(find.text('Featured lesson'), findsNothing);
    expect(
      tester.getCenter(find.text('Newsfeed')).dx,
      lessThan(tester.getCenter(find.text('Articles')).dx),
    );
    await tester.tap(find.text('Articles'));
    await tester.pumpAndSettle();

    final header = find.text('Kumusta!');
    final articles = find.text('Articles');
    final newsfeed = find.text('Newsfeed');
    final scrollView = find.byType(CustomScrollView);
    final headerPosition = tester.getTopLeft(header);
    final articlesPosition = tester.getTopLeft(articles);
    final newsfeedPosition = tester.getTopLeft(newsfeed);
    final cover = find.byWidgetPredicate((widget) =>
        widget is Image &&
        widget.image is AssetImage &&
        (widget.image as AssetImage).assetName == 'assets/images/manok.png');
    final coverBounds = tester.getRect(cover.first);

    expect(coverBounds.top, tester.getRect(scrollView).top);
    expect(coverBounds.contains(tester.getCenter(header)), isFalse);
    expect(coverBounds.contains(tester.getCenter(articles)), isTrue);
    expect(coverBounds.contains(tester.getCenter(newsfeed)), isTrue);
    Iterable<Color> tabFills(Finder tab) => tester
        .widgetList<Container>(
          find.ancestor(of: tab, matching: find.byType(Container)),
        )
        .map((container) => container.decoration)
        .whereType<BoxDecoration>()
        .map((decoration) => decoration.color)
        .whereType<Color>();

    const activeBlue = Color(0xFF263F91);
    expect(tabFills(articles), containsAll([Colors.white, activeBlue]));
    expect(tabFills(newsfeed), [Colors.white]);

    double scrollOffset() => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;

    expect(find.text('Featured lesson').hitTestable(), findsOneWidget);
    await tester.drag(scrollView, const Offset(0, 370));
    await tester.pumpAndSettle();
    expect(klasrum.contentRequests, 2);

    await tester.drag(scrollView, const Offset(0, -515));
    await tester.pumpAndSettle();

    final articleOffset = scrollOffset();
    expect(articleOffset, greaterThan(0));
    expect(find.text('Featured lesson').hitTestable(), findsNothing);
    expect(tester.getTopLeft(header), headerPosition);
    expect(tester.getTopLeft(articles), articlesPosition);
    expect(tester.getTopLeft(newsfeed), newsfeedPosition);

    await tester.tap(newsfeed);
    await tester.pumpAndSettle();
    expect(tabFills(articles), [Colors.white]);
    expect(tabFills(newsfeed), containsAll([Colors.white, activeBlue]));
    expect(find.text('Sample post'), findsNothing);
    expect(
      find.text('A Simple Daily Coop Checklist'),
      findsOneWidget,
    );
    expect(find.text('Juan Dela Cruz'), findsOneWidget);
    expect(find.text('0'), findsNWidgets(2));
    expect(scrollOffset(), 0);
    expect(tester.getTopLeft(header), headerPosition);
    expect(tester.getTopLeft(articles), articlesPosition);
    expect(tester.getTopLeft(newsfeed), newsfeedPosition);

    await tester.drag(scrollView, const Offset(0, 370));
    await tester.pumpAndSettle();
    expect(klasrum.contentRequests, 3);
    expect(tester.getTopLeft(header), headerPosition);
    expect(tester.getTopLeft(newsfeed), newsfeedPosition);

    await tester.tap(articles);
    await tester.pumpAndSettle();
    expect(tabFills(articles), contains(activeBlue));
    expect(scrollOffset(), closeTo(articleOffset, 0.01));
  });

  Future<void> pumpNewsfeed(
    WidgetTester tester, {
    List<Map<String, dynamic>> posts = const [],
    VoidCallback? onLoadMore,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BreederNewsfeed(
            posts: posts,
            onLoadMore: onLoadMore,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('maps API card fields and omits empty images', (tester) async {
    await pumpKlasrum(tester);
    expect(find.text('Juan Dela Cruz'), findsOneWidget);
    expect(find.text('A Simple Daily Coop Checklist'), findsOneWidget);
    expect(find.text('Start each morning by refreshing the water.'),
        findsOneWidget);
    expect(find.text('0'), findsNWidgets(2));
    expect(find.text('Follow'), findsNothing);
    expect(find.byType(AspectRatio), findsNothing);
    final local = DateTime.parse('2026-12-18T07:00:00.000000Z').toLocal();
    expect(find.textContaining('DEC ${local.day}, 2026'), findsOneWidget);
  });

  testWidgets('shows loading and error retry states', (tester) async {
    var retries = 0;
    Future<void> show({bool loading = false, String? error}) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: BreederNewsfeed(
                      posts: const [],
                      isLoading: loading,
                      error: error,
                      onRetry: () => retries++)))));
    }

    await show(loading: true);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('No news posts yet'), findsNothing);
    await show(error: 'Unable to load news posts.');
    expect(find.text('Unable to load news posts.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
  });

  testWidgets('empty feed never shows sample posts', (tester) async {
    await pumpNewsfeed(tester);
    expect(find.text('No news posts yet'), findsOneWidget);
    expect(find.text('Sample post'), findsNothing);
  });

  testWidgets('supplied posts take priority and show missing media gracefully',
      (tester) async {
    await pumpNewsfeed(tester, posts: const [
      {
        'authorName': 'Test breeder',
        'postedLabel': 'Today',
        'title': 'Supplied post',
      },
    ]);
    expect(find.text('Sample post'), findsNothing);
    expect(find.text('Supplied post'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.byType(AspectRatio), findsNothing);
  });

  testWidgets('Newsfeed search filters only loaded posts', (tester) async {
    var loadMoreCalls = 0;
    await pumpNewsfeed(
      tester,
      onLoadMore: () => loadMoreCalls++,
      posts: const [
        {
          'author': {'name': 'Juan Dela Cruz'},
          'title': 'Farm update',
          'body': 'The new pens are ready.',
        },
        {
          'authorName': 'Maria Santos',
          'title': 'Feeding notes',
          'body': 'Fresh water every morning.',
        },
      ],
    );
    final search = find.byType(TextField);
    expect(find.text('Load more'), findsOneWidget);

    await tester.enterText(search, '  DELA CRUZ  ');
    await tester.pumpAndSettle();
    expect(find.text('Farm update'), findsOneWidget);
    expect(find.text('Feeding notes'), findsNothing);
    expect(find.text('Load more'), findsNothing);

    await tester.enterText(search, 'fresh water');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Feeding notes'), findsOneWidget);
    expect(find.text('Farm update'), findsNothing);
    expect(find.byType(BreederSearchInterface), findsNothing);
    expect(loadMoreCalls, 0);

    await tester.enterText(search, 'missing post');
    await tester.pumpAndSettle();
    expect(find.text('No matching posts'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear post search'));
    await tester.pumpAndSettle();
    expect(find.text('Farm update'), findsOneWidget);
    expect(find.text('Feeding notes'), findsOneWidget);
    expect(find.text('Load more'), findsOneWidget);
    expect(loadMoreCalls, 0);
  });
}

class _KlasrumProvider extends KlasrumProvider {
  _KlasrumProvider(
      {super.postsService, this.suppliedPosts, required this.canLike});

  final List<Map<String, dynamic>>? suppliedPosts;
  final bool canLike;
  int contentRequests = 0;

  @override
  List<Map<String, dynamic>> get posts =>
      suppliedPosts ??
      <Map<String, dynamic>>[
        {
          'id': 101,
          'author': {
            'name': 'Juan Dela Cruz',
            'avatar_url': null,
            'can_follow': false
          },
          'title': 'A Simple Daily Coop Checklist',
          'body': 'Start each morning by refreshing the water.',
          'published_at': '2026-12-18T07:00:00.000000Z',
          'images': [],
          'likes_count': 0,
          'comments_count': 0,
          'can_like': canLike,
        }
      ];

  @override
  Future<void> fetchPosts() async {}

  @override
  final categories = <Map<String, dynamic>>[
    {'id': 1, 'name': 'Breeding'},
  ];

  @override
  final featuredContent = <String, dynamic>{'title': 'Featured lesson'};

  @override
  final contents = List<Map<String, dynamic>>.generate(
    16,
    (index) => {'id': index, 'title': 'Article ${index + 1}'},
  );

  @override
  Future<void> fetchCategories() async {}

  @override
  Future<void> fetchFeatured() async {}

  @override
  Future<void> fetchContents({dynamic categoryId, String? search}) async {
    contentRequests++;
  }
}

class _BreederShops extends ShopsService {
  @override
  Future<List<Map<String, dynamic>>> fetchShops({int? limit}) async => [
        {
          'id': 700,
          'breeder_id': 25,
          'shop_name': 'Breeder farm',
          'can_follow': true,
          'is_following': false,
        },
        {
          'id': 701,
          'shop_name': 'Farm without breeder ID',
          'can_follow': true,
          'is_following': false,
        },
      ];
}

class _BadgeProvider extends BadgeProvider {
  @override
  Future<void> fetchBadges() async {}
}

class _MessageProvider extends MessageProvider {
  @override
  Future<bool> fetchUnreadCount() async => true;
}
