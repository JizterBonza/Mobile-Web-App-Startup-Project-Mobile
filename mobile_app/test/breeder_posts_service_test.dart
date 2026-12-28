import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:agriconnect/services/api_service.dart';
import 'package:agriconnect/services/breeder_posts_service.dart';
import 'package:agriconnect/provider/klasrum_provider.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(fileInput: 'TEST_URL=https://example.com');
  });
  group('create post', () {
    setUp(() => SharedPreferences.setMockInitialValues({
          'auth_token': 'test-token',
          'user_type': 'breeder',
        }));
    for (final status in ['published', 'draft']) {
      test('sends $status JSON and returns saved post', () async {
        final service =
            BreederPostsService(httpClient: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/breeder-posts');
          expect(request.headers['authorization'], 'Bearer test-token');
          expect(request.headers['content-type'], contains('application/json'));
          expect(jsonDecode(request.body),
              {'title': 'Title', 'body': 'Body', 'status': status});
          return http.Response(
              jsonEncode({
                'success': true,
                'data': {'id': 1, 'status': status}
              }),
              201);
        }));
        expect(
            (await service.createPost(
                title: ' Title ', body: 'Body', status: status))['id'],
            1);
      });
    }
    test('sends indexed image files with MIME types', () async {
      final service =
          BreederPostsService(httpClient: MockClient((request) async {
        expect(request.headers['content-type'],
            startsWith('multipart/form-data; boundary='));
        expect(latin1.decode(request.bodyBytes),
            contains('name="images[0]"; filename="coop.png"'));
        expect(latin1.decode(request.bodyBytes),
            contains('name="images[1]"; filename="coop.jpg"'));
        expect(latin1.decode(request.bodyBytes),
            contains('content-type: image/png'));
        expect(latin1.decode(request.bodyBytes),
            contains('content-type: image/jpeg'));
        return http.Response('{"success":true,"data":{"id":1}}', 200);
      }));
      await service.createPost(title: 'Title', body: 'Body', images: [
        XFile.fromData(
            Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 0]),
            path: 'coop.png'),
        XFile.fromData(
            Uint8List.fromList([255, 216, 255, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
            path: 'coop.jpg'),
      ]);
    });
    test('validates text and image constraints before sending', () async {
      expect(BreederPostsService.validateText('', 'Body'), isNotNull);
      expect(BreederPostsService.validateText('Title', ''), isNotNull);
      expect(BreederPostsService.validateText('a' * 256, 'Body'), isNotNull);
      expect(BreederPostsService.validateText('Title', 'a' * 10001), isNotNull);
      expect(BreederPostsService.validateText('a' * 255, 'b' * 10000), isNull);
      final png = XFile.fromData(
          Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
          path: 'a.png');
      await BreederPostsService.validateImages(List.filled(10, png));
      for (final images in [
        List.filled(11, png),
        [XFile.fromData(Uint8List(12), path: 'video.mp4')],
        [XFile.fromData(Uint8List(12), path: 'fake.png')],
        [XFile.fromData(Uint8List(5 * 1024 * 1024 + 1), path: 'large.png')],
      ]) {
        await expectLater(
            BreederPostsService.validateImages(images), throwsFormatException);
      }
    });
    for (final response in [
      http.Response('{"errors":{"title":["Title is required."]}}', 422),
      http.Response('{"message":"Unauthenticated"}', 401),
      http.Response('bad json', 201),
      http.Response('{"success":true,"data":{}}', 201),
      http.Response('{"success":false}', 500),
    ]) {
      test(
          'rejects unsuccessful or invalid create response ${response.statusCode} ${response.body}',
          () async {
        final service =
            BreederPostsService(httpClient: MockClient((_) async => response));
        await expectLater(service.createPost(title: 'Title', body: 'Body'),
            throwsFormatException);
      });
    }
    test('requires authentication', () async {
      SharedPreferences.setMockInitialValues({});
      await expectLater(
          BreederPostsService().createPost(title: 'Title', body: 'Body'),
          throwsFormatException);
    });
    testWidgets('times out submission without retry', (tester) async {
      var calls = 0;
      final service = BreederPostsService(httpClient: MockClient((_) {
        calls++;
        return Completer<http.Response>().future;
      }));
      final pending = expectLater(
          service.createPost(title: 'Title', body: 'Body'),
          throwsA(isA<TimeoutException>()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 61));
      await pending;
      expect(calls, 1);
    });
  });

  group('manage posts', () {
    setUp(() => SharedPreferences.setMockInitialValues({
          'auth_token': 'breeder-token',
          'user_type': ' Breeder ',
        }));

    test('continues the legacy numbered My Posts response', () async {
      final pages = <String?>[];
      final service =
          BreederPostsService(httpClient: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/breeder-posts/mine');
        expect(request.headers['authorization'], 'Bearer breeder-token');
        final page = request.url.queryParameters['page'];
        pages.add(page);
        final isFirstPage = page == null;
        final row = {
          'id': isFirstPage ? 9 : 7,
          'status': isFirstPage ? 'published' : 'draft'
        };
        return http.Response(
            jsonEncode(isFirstPage
                ? {
                    'success': true,
                    'data': {
                      'last_page': 2,
                      'data': [row],
                    },
                  }
                : {
                    'last_page': 2,
                    'data': [row],
                  }),
            200);
      }));

      final first = await service.fetchMyPosts();
      final second = await service.fetchMyPosts(continuation: first.next);
      expect(pages, [null, '2']);
      expect(first.items.single['status'], 'published');
      expect(second.items.single['status'], 'draft');
      expect(second.next, isNull);
    });

    test('My Posts prefers the top-level cursor to legacy metadata', () async {
      final service =
          BreederPostsService(httpClient: MockClient((request) async {
        final cursor = request.url.queryParameters['cursor'];
        expect(request.url.queryParameters.containsKey('page'), isFalse);
        expect(request.url.path, '/api/breeder-posts/mine');
        if (cursor == null) {
          return http.Response(
              '{"success":true,"data":[{"id":9,"status":"published"}],'
              '"meta":{"next_cursor":"my/+ cursor","has_more":true,"last_page":7}}',
              200);
        }
        expect(cursor, 'my/+ cursor');
        return http.Response(
            '{"success":true,"data":[{"id":7,"status":"draft"}],'
            '"meta":{"next_cursor":null,"has_more":false}}',
            200);
      }));
      final first = await service.fetchMyPosts();
      final second = await service.fetchMyPosts(continuation: first.next);
      expect(first.items.single['id'], 9);
      expect(second.items.single['id'], 7);
      expect(second.next, isNull);
    });

    test('fetches, updates and deletes a post by ID', () async {
      final methods = <String>[];
      const title = 'Updated title';
      final service =
          BreederPostsService(httpClient: MockClient((request) async {
        expect(request.url.path, '/api/breeder-posts/19');
        expect(request.headers['authorization'], 'Bearer breeder-token');
        methods.add(request.method);
        if (request.method == 'GET') {
          return http.Response(
              '{"success":true,"data":{"id":19,"status":"draft"}}', 200);
        }
        if (request.method == 'PATCH') {
          expect(request.headers['content-type'], contains('application/json'));
          expect(jsonDecode(request.body), {'title': title});
        }
        return http.Response('', 204);
      }));

      expect((await service.fetchPost('19'))['status'], 'draft');
      expect(
          (await service.updatePost(
            id: '19',
            title: ' $title ',
          ))['title'],
          title);
      await service.deletePost('19');
      expect(methods, ['GET', 'PATCH', 'DELETE']);
    });

    for (final noContent in [false, true]) {
      test(
          'sends replacement images to the existing post (${noContent ? '204' : '200'})',
          () async {
        final methods = <String>[];
        const savedPost =
            '{"success":true,"data":{"id":19,"status":"published","images":'
            '[{"id":302,"url":"https://example.com/new.png"}]}}';
        final service =
            BreederPostsService(httpClient: MockClient((request) async {
          methods.add(request.method);
          expect(request.url.path, '/api/breeder-posts/19');
          expect(request.headers['authorization'], 'Bearer breeder-token');
          if (request.method == 'GET') return http.Response(savedPost, 200);
          expect(request.method, 'POST');
          expect(request.headers['content-type'],
              startsWith('multipart/form-data; boundary='));
          final body = latin1.decode(request.bodyBytes);
          expect(body, contains('name="_method"\r\n\r\nPATCH\r\n'));
          expect(body, contains('name="title"\r\n\r\nUpdated title\r\n'));
          expect(body, contains('name="body"\r\n\r\nUpdated body\r\n'));
          expect(body, contains('name="status"\r\n\r\npublished\r\n'));
          expect(body, contains('name="keep_image_ids[0]"\r\n\r\n304\r\n'));
          expect(body, contains('name="keep_image_ids[1]"\r\n\r\n301\r\n'));
          expect(body, contains('name="images[0]"; filename="new.png"'));
          expect(body, contains('content-type: image/png'));
          return noContent
              ? http.Response('', 204)
              : http.Response(savedPost, 200);
        }));
        final post = await service.updatePost(
          id: '19',
          title: 'Updated title',
          body: 'Updated body',
          status: 'published',
          keepImageIds: [304, 301],
          images: [
            XFile.fromData(
                Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
                path: 'new.png'),
          ],
        );
        expect(post['images'], [
          {'id': 302, 'url': 'https://example.com/new.png'},
        ]);
        expect(methods, noContent ? ['POST', 'GET'] : ['POST']);
      });
    }

    for (final ids in [
      <int>[302, 301],
      <int>[]
    ]) {
      test('updates retained images with JSON PATCH for $ids', () async {
        final service =
            BreederPostsService(httpClient: MockClient((request) async {
          expect(request.url.path, '/api/breeder-posts/19');
          expect(request.method, 'PATCH');
          expect(request.headers['content-type'], contains('application/json'));
          expect(jsonDecode(request.body), {'keep_image_ids': ids});
          return http.Response('{"success":true,"data":{"id":19}}', 200);
        }));
        await service.updatePost(id: '19', keepImageIds: ids);
      });
    }

    for (final clearBeforeUpload in [false, true]) {
      test(
          'uploads images ${clearBeforeUpload ? 'after clearing' : 'by appending'}',
          () async {
        final service =
            BreederPostsService(httpClient: MockClient((request) async {
          expect(request.url.path, '/api/breeder-posts/19');
          expect(request.method, 'POST');
          final body = latin1.decode(request.bodyBytes);
          expect(body, contains('name="_method"\r\n\r\nPATCH\r\n'));
          expect(body, contains('name="images[0]"; filename="new.png"'));
          if (clearBeforeUpload) {
            expect(body, contains('name="keep_image_ids"\r\n\r\n[]\r\n'));
          } else {
            expect(body, isNot(contains('keep_image_ids')));
          }
          return http.Response('{"success":true,"data":{"id":19}}', 200);
        }));
        await service.updatePost(
          id: '19',
          keepImageIds: clearBeforeUpload ? [] : null,
          images: [
            XFile.fromData(
              Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
              path: 'new.png',
            ),
          ],
        );
      });
    }

    test('keeps a confirmed update when the gallery refetch fails', () async {
      final methods = <String>[];
      final service =
          BreederPostsService(httpClient: MockClient((request) async {
        methods.add(request.method);
        return request.method == 'PATCH'
            ? http.Response('', 204)
            : http.Response('', 500);
      }));
      final post = await service.updatePost(id: '19', keepImageIds: []);
      expect(post['id'], '19');
      expect(methods, ['PATCH', 'GET']);
    });

    test('reports a post the server forbids editing or deleting', () async {
      final service = BreederPostsService(
          httpClient: MockClient(
              (_) async => http.Response('{"message":"Forbidden"}', 403)));
      await expectLater(service.deletePost('19'), throwsFormatException);
    });

    for (final role in [null, 'customer', 'rider', 'vendor']) {
      test('blocks post requests for ${role ?? 'an unknown role'}', () async {
        SharedPreferences.setMockInitialValues({
          'auth_token': 'test-token',
          if (role != null) 'user_type': role,
        });
        final service = BreederPostsService(httpClient: MockClient((_) async {
          fail('A non-breeder must not send a post management request.');
        }));

        expect(await BreederPostsService.canManagePosts(), isFalse);
        for (final status in ['published', 'draft']) {
          await expectLater(
              service.createPost(title: 'Title', body: 'Body', status: status),
              throwsFormatException);
        }
        await expectLater(service.fetchMyPosts(), throwsFormatException);
        await expectLater(service.fetchPost('19'), throwsFormatException);
        await expectLater(
            service.updatePost(
                id: '19', title: 'Title', body: 'Body', status: 'published'),
            throwsFormatException);
        await expectLater(service.deletePost('19'), throwsFormatException);
      });
    }

    test('does not inherit breeder access when a new login omits the role',
        () async {
      expect(await BreederPostsService.canManagePosts(), isTrue);
      await ApiService.saveAuthSessionFromResponse({'token': 'another-token'});
      expect(await ApiService.getUserType(), isNull);
      expect(await BreederPostsService.canManagePosts(), isFalse);
    });
  });

  group('post likes', () {
    setUp(() => SharedPreferences.setMockInitialValues({
          'auth_token': 'customer-token',
          'user_type': 'customer',
        }));

    test('uses PUT and DELETE and returns the server reaction counts',
        () async {
      final methods = <String>[];
      final service =
          BreederPostsService(httpClient: MockClient((request) async {
        expect(request.url.path, '/api/breeder-posts/101/like');
        expect(request.headers['authorization'], 'Bearer customer-token');
        expect(request.body, isEmpty);
        methods.add(request.method);
        final liking = request.method == 'PUT';
        return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'post_id': 101,
                'is_liked': liking,
                'likes_count': liking ? 3 : 2,
                'comments_count': 1
              },
            }),
            200);
      }));

      final liked = await service.setPostLiked('101', liked: true);
      expect(liked.isLiked, isTrue);
      expect(liked.likesCount, 3);
      expect(liked.commentsCount, 1);
      final unliked = await service.setPostLiked('101', liked: false);
      expect(unliked.isLiked, isFalse);
      expect(unliked.likesCount, 2);
      expect(methods, ['PUT', 'DELETE']);
    });

    test('requires a session and rejects invalid reaction data', () async {
      final service = BreederPostsService(
          httpClient: MockClient((_) async => http.Response(
              '{"success":true,"data":{"post_id":102,"is_liked":true,"likes_count":3,"comments_count":1}}',
              200)));
      await expectLater(
          service.setPostLiked('101', liked: true),
          throwsA(
            isA<FormatException>().having((error) => error.message, 'message',
                contains('invalid reaction')),
          ));

      SharedPreferences.setMockInitialValues({});
      await expectLater(
          service.setPostLiked('101', liked: false),
          throwsA(
            isA<FormatException>().having(
                (error) => error.message, 'message', contains('sign in')),
          ));
    });

    test('a confirmed like survives an older feed refresh', () async {
      final refresh = Completer<http.Response>();
      final started = Completer<void>();
      final provider = KlasrumProvider(postsService: BreederPostsService(
        httpClient: MockClient((request) async {
          if (request.method == 'GET') {
            started.complete();
            return refresh.future;
          }
          return http.Response(
              '{"success":true,"data":{"post_id":101,"is_liked":true,"likes_count":3,"comments_count":1}}',
              200);
        }),
      ));
      addTearDown(provider.dispose);

      final pendingRefresh = provider.fetchPosts();
      await started.future;
      await provider.setPostLiked('101', liked: true);
      refresh.complete(http.Response(
          '{"success":true,"data":[{"id":101,"is_liked":false,"likes_count":2,"comments_count":0}]}',
          200));
      await pendingRefresh;
      expect(provider.postReaction('101')?.isLiked, isTrue);
      expect(provider.postReaction('101')?.likesCount, 3);
      expect(provider.postReaction('101')?.commentsCount, 1);
    });

    test('ignores a like response from a previous account', () async {
      final sent = Completer<void>();
      final response = Completer<http.Response>();
      final provider = KlasrumProvider(postsService: BreederPostsService(
        httpClient: MockClient((_) {
          sent.complete();
          return response.future;
        }),
      ));
      addTearDown(provider.dispose);

      final pending = expectLater(
          provider.setPostLiked('101', liked: true), throwsFormatException);
      await sent.future;
      await ApiService.saveAuthSessionFromResponse({
        'token': 'another-token',
        'user_type': 'breeder',
      });
      response.complete(http.Response(
          '{"success":true,"data":{"post_id":101,"is_liked":true,"likes_count":3,"comments_count":1}}',
          200));
      await pending;
      expect(provider.postReaction('101'), isNull);
      expect(provider.isUpdatingLike('101'), isFalse);
    });
  });

  const post = {'id': 101, 'title': 'Coop checklist', 'images': []};
  test('retries the same cursor and deduplicates appended posts', () async {
    final cursors = <String?>[];
    var failOnce = true;
    final provider = KlasrumProvider(postsService: BreederPostsService(
      httpClient: MockClient((request) async {
        final cursor = request.url.queryParameters['cursor'];
        cursors.add(cursor);
        expect(request.url.queryParameters['feed'], 'all');
        expect(request.url.queryParameters['per_page'], '20');
        if (cursor == null) {
          return http.Response(
              '{"success":true,"data":[{"id":101}],"meta":{"has_more":true,"next_cursor":"a+/="}}',
              200);
        }
        if (failOnce) {
          failOnce = false;
          return http.Response('', 500);
        }
        return http.Response(
            '{"success":true,"data":[{"id":"101"},{"id":102}],'
            '"meta":{"has_more":true,"next_cursor":"a+/="}}',
            200);
      }),
    ));
    addTearDown(provider.dispose);
    await provider.fetchPosts();
    expect(provider.hasMorePosts, isTrue);
    await provider.loadMorePosts();
    expect(provider.loadMorePostsFailed, isTrue);
    expect(provider.posts.map((post) => post['id']), [101]);
    await provider.loadMorePosts();
    expect(provider.posts.map((post) => post['id']), [101, 102]);
    expect(provider.loadMorePostsFailed, isFalse);
    expect(provider.hasMorePosts, isFalse);
    expect(cursors, [null, 'a+/=', 'a+/=']);
  });

  test('pull refresh supersedes an in-flight next page', () async {
    final sent = Completer<void>();
    final response = Completer<http.Response>();
    var firstPageCalls = 0;
    final provider = KlasrumProvider(postsService: BreederPostsService(
      httpClient: MockClient((request) async {
        if (request.url.queryParameters.containsKey('cursor')) {
          sent.complete();
          return response.future;
        }
        if (firstPageCalls++ == 0) {
          return http.Response(
              '{"success":true,"data":[{"id":101}],"meta":{"has_more":true,"next_cursor":"old"}}',
              200);
        }
        return http.Response('{"success":true,"data":[{"id":103}]}', 200);
      }),
    ));
    addTearDown(provider.dispose);
    await provider.fetchPosts();
    final pending = provider.loadMorePosts();
    await sent.future;
    await provider.fetchPosts();
    response.complete(http.Response(
        '{"success":true,"data":[{"id":102,"likes_count":5}]}', 200));
    await pending;
    expect(provider.posts.map((post) => post['id']), [103]);
    expect(provider.postReaction('102'), isNull);
    expect(provider.hasMorePosts, isFalse);
  });

  test(
      'a follow response from a previous account cannot update the new session',
      () async {
    SharedPreferences.setMockInitialValues({'auth_token': 'customer-token'});
    final sent = Completer<void>();
    final response = Completer<http.Response>();
    final provider = KlasrumProvider(postsService: BreederPostsService(
      httpClient: MockClient((request) {
        expect(request.headers['authorization'], 'Bearer customer-token');
        sent.complete();
        return response.future;
      }),
    ));
    addTearDown(provider.dispose);
    final pending = expectLater(
      provider.setBreederFollowed('25', followed: true),
      throwsFormatException,
    );
    await sent.future;
    expect(provider.isUpdatingFollow('25'), isTrue);
    await ApiService.saveAuthSessionFromResponse({
      'token': 'next-token',
      'user_type': 'customer',
    });
    response.complete(http.Response(
        '{"success":true,"data":{"breeder_id":25,"is_following":true}}', 200));
    await pending;
    expect(provider.breederFollow('25'), isNull);
    expect(provider.isUpdatingFollow('25'), isFalse);
  });

  for (final data in [
    post,
    [post],
    {
      'data': [post]
    }
  ]) {
    test('normalizes ${data.runtimeType} response and sends feed query',
        () async {
      final service =
          BreederPostsService(httpClient: MockClient((request) async {
        expect(request.url.path, '/api/breeder-posts');
        expect(request.url.queryParameters, {'feed': 'all', 'per_page': '20'});
        expect(request.headers['Accept'], 'application/json');
        expect(request.headers.containsKey('Authorization'), isFalse);
        return http.Response(jsonEncode({'success': true, 'data': data}), 200);
      }));
      expect((await service.fetchPosts()).items, [post]);
    });
  }
  test('sends saved bearer token', () async {
    SharedPreferences.setMockInitialValues({'auth_token': 'test-token'});
    final service = BreederPostsService(httpClient: MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer test-token');
      return http.Response('{"success":true,"data":[]}', 200);
    }));
    await service.fetchPosts();
  });
  test('empty list stays empty', () async {
    final service = BreederPostsService(
        httpClient: MockClient(
            (_) async => http.Response('{"success":true,"data":[]}', 200)));
    expect((await service.fetchPosts()).items, isEmpty);
  });
  for (final body in [
    'invalid json',
    '{"success":false}',
    '{"success":true,"data":null}',
    '{"success":true,"data":[1]}'
  ]) {
    test('rejects invalid response $body', () async {
      final service = BreederPostsService(
          httpClient: MockClient((_) async => http.Response(body, 200)));
      await expectLater(service.fetchPosts(), throwsFormatException);
    });
  }
  test('rejects HTTP failures', () async {
    final service = BreederPostsService(
        httpClient: MockClient((_) async => http.Response('', 500)));
    await expectLater(service.fetchPosts(), throwsException);
  });
  testWidgets('times out a stalled request', (tester) async {
    final service = BreederPostsService(
        httpClient: MockClient((_) => Completer<http.Response>().future));
    final pending =
        expectLater(service.fetchPosts(), throwsA(isA<TimeoutException>()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 11));
    await pending;
  });
  test('provider retains posts after failed refresh and retries', () async {
    var fail = false;
    final service = BreederPostsService(
        httpClient: MockClient((_) async => fail
            ? http.Response('', 500)
            : http.Response(
                jsonEncode({
                  'success': true,
                  'data': [post]
                }),
                200)));
    final provider = KlasrumProvider(postsService: service);
    addTearDown(provider.dispose);
    await provider.fetchPosts();
    expect(provider.posts, [post]);
    fail = true;
    await provider.fetchPosts();
    expect(provider.posts, [post]);
    expect(provider.postsError, isNotNull);
    expect(provider.isPostsLoading, isFalse);
    fail = false;
    await provider.fetchPosts();
    expect(provider.postsError, isNull);
  });
}
