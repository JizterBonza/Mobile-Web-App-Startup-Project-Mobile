import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:agriconnect/models/breeder_page.dart';
import 'package:agriconnect/screens/customer/breeder/breederCreatePost.dart';
import 'package:agriconnect/screens/customer/breeder/breeder_my_posts.dart';
import 'package:agriconnect/services/breeder_posts_service.dart';
import 'package:agriconnect/widgets/breeder_post_card.dart';
import 'package:agriconnect/widgets/breeder_post_gallery.dart';
import 'package:agriconnect/widgets/breeder_post_reactions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

ImageProvider _imageSource(Image image) {
  final provider = image.image;
  return provider is ResizeImage ? provider.imageProvider : provider;
}

class _Service extends BreederPostsService {
  int calls = 0;
  String? status;
  List<XFile> images = [];
  Completer<Map<String, dynamic>>? pending;
  bool fail = false;
  @override
  Future<Map<String, dynamic>> createPost(
      {required String title,
      required String body,
      String status = 'published',
      List<XFile> images = const []}) async {
    calls++;
    this.status = status;
    this.images = List.of(images);
    if (fail) throw const FormatException('Server validation message');
    return pending?.future ??
        Future.value(
            {'id': 101, 'title': title, 'body': body, 'status': status});
  }
}

class _Picker extends ImagePicker {
  List<XFile> images = [];
  int singlePicks = 0;
  int? multiImageLimit;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    expect(source, ImageSource.gallery);
    singlePicks++;
    return images.firstOrNull;
  }

  @override
  Future<List<XFile>> pickMultiImage(
      {double? maxWidth,
      double? maxHeight,
      int? imageQuality,
      int? limit,
      bool requestFullMetadata = true}) async {
    multiImageLimit = limit;
    return images;
  }
}

class _ManagementService extends BreederPostsService {
  final post = <String, dynamic>{
    'id': '9',
    'title': 'My draft',
    'body': 'Latest saved draft.',
    'status': 'draft',
    'updated_at': '2026-08-06T07:00:00.000000Z',
  };
  bool deleted = false;
  bool rejectDelete = true;
  bool paginate = false;
  bool rejectLoadMore = true;
  List<XFile> lastUploads = [];
  int detailsRequests = 0;

  @override
  Future<BreederPage<Map<String, dynamic>>> fetchMyPosts({
    BreederPageKey? continuation,
  }) async {
    if (continuation == null) {
      return BreederPage(
        deleted ? [] : [Map.of(post)],
        next: paginate ? (cursor: 'mine-next', page: null) : null,
      );
    }
    expect(continuation.cursor, 'mine-next');
    if (rejectLoadMore) throw const FormatException('Try again');
    return const BreederPage([
      {'id': '10', 'title': 'Earlier published post', 'status': 'published'},
    ]);
  }

  @override
  Future<Map<String, dynamic>> fetchPost(String id) async {
    expect(id, post['id']);
    detailsRequests++;
    return Map.of(post);
  }

  @override
  Future<Map<String, dynamic>> updatePost({
    required String id,
    String? title,
    String? body,
    String? status,
    List<int>? keepImageIds,
    List<XFile> images = const [],
  }) async {
    expect(id, post['id']);
    post.addAll({
      if (title != null) 'title': title,
      if (body != null) 'body': body,
      if (status != null) 'status': status,
    });
    lastUploads = List.of(images);
    if (keepImageIds != null || images.isNotEmpty) {
      final current = post['images'] as List? ?? [];
      post['images'] = [
        for (final image in current)
          if (keepImageIds == null || keepImageIds.contains(image['id'])) image,
        for (final image in images)
          {'url': 'https://example.com/new/${image.name}'},
      ];
    }
    return Map.of(post);
  }

  @override
  Future<void> deletePost(String id) async {
    expect(id, post['id']);
    if (rejectDelete) throw const FormatException('Could not delete post.');
    deleted = true;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({
        'auth_token': 'breeder-token',
        'user_type': 'breeder',
      }));

  Future<void> open(WidgetTester tester, BreederPostsService service,
      {ImagePicker? picker,
      Map<String, dynamic>? existingPost,
      double textScale = 1,
      void Function(BreederCreatePostResult?)? onResult}) async {
    await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScale),
              ),
              child: child!,
            ),
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      final result = await Navigator.of(context)
                          .push<BreederCreatePostResult>(MaterialPageRoute(
                              builder: (_) => BreederCreatePost(
                                    service: service,
                                    imagePicker: picker,
                                    existingPost: existingPost,
                                  )));
                      onResult?.call(result);
                    },
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField).first, 'Coop checklist');
    await tester.enterText(
        find.byType(TextFormField).last, 'Refresh the water.');
  }

  Future<void> tapVisible(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Finder addImagesButton() => find.ancestor(
        of: find.text('Add images'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );

  for (final (size, textScale) in [
    (const Size(390, 844), 1.0),
    (const Size(320, 568), 2.0),
  ]) {
    testWidgets('composer layout at ${size.width}px and ${textScale}x text',
        (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await open(tester, _Service(), textScale: textScale);

      final title = find.byType(TextFormField).first;
      final body = find.byType(TextFormField).last;
      final draft = find.text('Save Draft');
      final post = find.text('Post');
      expect(tester.getSize(body).height,
          greaterThan(tester.getSize(title).height * 3));
      expect(draft.hitTestable(), findsOneWidget);
      expect(post.hitTestable(), findsOneWidget);
      final actionsY = tester.getCenter(post).dy;

      final selectFiles = find.text('Select files');
      await tester.ensureVisible(selectFiles);
      await tester.pumpAndSettle();
      expect(selectFiles.hitTestable(), findsOneWidget);
      expect(tester.getCenter(post).dy, actionsY);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('requires title and body for both actions', (tester) async {
    final service = _Service();
    await open(tester, service);
    for (final action in ['Post', 'Save Draft']) {
      await tester.tap(find.text(action));
      await tester.pump();
      expect(find.text('Title is required.'), findsOneWidget);
      expect(find.text('Body is required.'), findsOneWidget);
    }
    expect(service.calls, 0);
  });
  for (final draft in [false, true]) {
    testWidgets(
        'submits ${draft ? 'draft' : 'published'} once and returns saved result',
        (tester) async {
      final service = _Service()..pending = Completer<Map<String, dynamic>>();
      BreederCreatePostResult? result;
      await open(tester, service, onResult: (value) => result = value);
      await fill(tester);
      await tester.tap(find.text(draft ? 'Save Draft' : 'Post'));
      await tester.pump();
      expect(service.status, draft ? 'draft' : 'published');
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
          tester
              .widget<ButtonStyleButton>(find
                  .ancestor(
                      of: find.text('Post'),
                      matching: find.byWidgetPredicate(
                          (widget) => widget is ButtonStyleButton))
                  .first)
              .onPressed,
          isNull);
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .enabled,
          isFalse);
      await tester.tap(find.text('Post'));
      expect(service.calls, 1);
      service.pending!.complete({'id': 101, 'status': service.status});
      await tester.pumpAndSettle();
      expect(find.byType(BreederCreatePost), findsNothing);
      expect(result!.post['id'], 101);
      expect(result!.isDraft, draft);
    });
  }
  testWidgets('keeps form and images on failure; allows removal and retry',
      (tester) async {
    final service = _Service()..fail = true;
    final picker = _Picker()
      ..images = [
        XFile.fromData(
            base64Decode(
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aP1sAAAAASUVORK5CYII='),
            path: 'coop.png')
      ];
    await open(tester, service, picker: picker);
    await fill(tester);
    await tester.ensureVisible(find.text('Select files'));
    await tester.tap(find.text('Select files'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove image 1'), findsOneWidget);
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();
    expect(find.text('Server validation message'), findsOneWidget);
    expect(find.text('Coop checklist'), findsOneWidget);
    expect(find.byTooltip('Remove image 1'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Remove image 1'));
    await tester.tap(find.byTooltip('Remove image 1'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove image 1'), findsNothing);
    service.fail = false;
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();
    expect(service.calls, 2);
    expect(service.images, isEmpty);
  });
  testWidgets('cancel does not submit', (tester) async {
    final service = _Service();
    await open(tester, service);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(service.calls, 0);
  });
  testWidgets('rejects unsupported selected files', (tester) async {
    final picker = _Picker()
      ..images = [XFile.fromData(Uint8List(12), path: 'clip.mp4')];
    await open(tester, _Service(), picker: picker);
    await tester.ensureVisible(find.text('Select files'));
    await tester.tap(find.text('Select files'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Select JPEG, PNG, or WebP'), findsOneWidget);
    expect(find.byTooltip('Remove image 1'), findsNothing);
  });

  testWidgets('regular customers cannot use the composer directly',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'auth_token': 'customer-token',
      'user_type': 'customer',
    });
    final service = _Service();
    await open(tester, service);
    expect(find.text(BreederPostsService.breederOnlyMessage), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Save Draft'), findsNothing);
    expect(find.text('Post'), findsNothing);
    expect(service.calls, 0);
  });

  testWidgets('My Posts loads the draft, publishes it and handles delete retry',
      (tester) async {
    final service = _ManagementService();
    await tester
        .pumpWidget(MaterialApp(home: BreederMyPosts(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('My draft'), findsOneWidget);
    expect(find.text('Draft'), findsOneWidget);
    expect(find.text('Latest saved draft.'), findsOneWidget);
    expect(find.byType(BreederPostCard), findsOneWidget);
    expect(find.byType(AspectRatio), findsNothing);
    final updated =
        DateTime.parse(service.post['updated_at'] as String).toLocal();
    expect(find.textContaining('AUG ${updated.day.toString().padLeft(2, '0')}'),
        findsOneWidget);

    Future<void> selectAction(String label) async {
      await tester.tap(find.byTooltip('Post actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await selectAction('Edit post');
    expect(service.detailsRequests, 1);
    expect(find.text('Latest saved draft.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Published title');
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(find.text('Published title'), findsOneWidget);
    expect(find.text('Published'), findsOneWidget);
    expect(service.lastUploads, isEmpty);

    Future<void> confirmDelete() async {
      await selectAction('Delete post');
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
    }

    await confirmDelete();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Published title'), findsOneWidget);
    expect(service.deleted, isFalse);

    service.rejectDelete = false;
    await confirmDelete();
    expect(find.text('Published title'), findsNothing);
    expect(find.text('You have no posts or drafts yet.'), findsOneWidget);
  });

  const currentUrl = 'https://example.com/coop.jpg';
  const secondUrl = 'https://example.com/pens.jpg';
  const thirdUrl = 'https://example.com/brooder.jpg';
  const uploadedImages = [
    {'id': 301, 'url': currentUrl},
    {'id': 302, 'url': secondUrl},
    {'id': 300, 'url': thirdUrl},
  ];
  const retainedImages = [
    {'id': 301, 'url': currentUrl},
    {'id': 300, 'url': thirdUrl},
  ];
  for (final returnsImages in [true, false]) {
    testWidgets(
        'Edit Post retries a single replacement and handles '
        '${returnsImages ? 'the saved gallery' : 'a sparse response'}',
        (tester) async {
      dotenv.testLoad(fileInput: 'TEST_URL=https://example.com');
      addTearDown(dotenv.clean);
      const updatedBody = 'Updated draft body.';
      final savedPost = {
        'id': 9,
        'title': 'My draft',
        'body': updatedBody,
        'status': 'draft',
        if (returnsImages)
          'images': [
            ...retainedImages,
            {'id': 303, 'url': 'https://example.com/replacement.png'},
          ],
      };
      var rejectSave = true;
      var updateRequests = 0;
      final service =
          BreederPostsService(httpClient: MockClient((request) async {
        expect(request.url.path, '/api/breeder-posts/9');
        expect(request.method, 'POST');
        updateRequests++;
        final body = latin1.decode(request.bodyBytes);
        expect(body, contains('name="_method"\r\n\r\nPATCH\r\n'));
        expect(body, contains('name="keep_image_ids[0]"\r\n\r\n301\r\n'));
        expect(body, contains('name="keep_image_ids[1]"\r\n\r\n300\r\n'));
        expect(body, isNot(contains('name="keep_image_ids[2]"')));
        expect(body, contains('name="body"\r\n\r\n$updatedBody\r\n'));
        expect(body, isNot(contains('name="title"')));
        expect(body, isNot(contains('name="status"')));
        expect(body, contains('name="images[0]"; filename="replacement.png"'));
        if (rejectSave) {
          return http.Response(
              '{"success":false,"errors":{"images":["Could not save photos."]}}',
              422);
        }
        return http.Response(
            jsonEncode({'success': true, 'data': savedPost}), 200);
      }));
      final picker = _Picker()
        ..images = [
          XFile.fromData(
              base64Decode(
                  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNwCF4MAAINATelPoiCAAAAAElFTkSuQmCC'),
              path: 'replacement.png'),
        ];
      BreederCreatePostResult? result;
      await open(tester, service,
          picker: picker,
          existingPost: {
            ...savedPost,
            'body': 'Original body.',
            'images': uploadedImages
          },
          onResult: (value) => result = value);

      Finder uploaded(String url) => find.byWidgetPredicate(
            (widget) =>
                widget is Image && _imageSource(widget) == NetworkImage(url),
          );
      expect(uploaded(currentUrl), findsOneWidget);
      expect(uploaded(secondUrl), findsOneWidget);
      expect(uploaded(thirdUrl), findsOneWidget);
      expect(find.text('Replace images'), findsNothing);
      await tester.enterText(find.byType(TextFormField).last, updatedBody);

      final addImages = find.text('Add images');
      final removeSelected = find.byTooltip('Remove image 4');
      await tapVisible(tester, addImages);
      expect(uploaded(secondUrl), findsOneWidget);
      await tapVisible(tester, removeSelected);
      expect(removeSelected, findsNothing);
      expect(uploaded(currentUrl), findsOneWidget);

      final removeMiddle = find.byTooltip('Remove image 2');
      expect(find.byIcon(Icons.delete_outline), findsNWidgets(3));
      await tapVisible(tester, removeMiddle);
      expect(uploaded(secondUrl), findsNothing);
      await tapVisible(tester, addImages);
      await tester.tap(find.text('Save Draft'));
      await tester.pumpAndSettle();
      expect(find.text('Could not save photos.'), findsOneWidget);
      expect(find.text(updatedBody), findsOneWidget);
      expect(uploaded(currentUrl), findsOneWidget);
      expect(uploaded(secondUrl), findsNothing);
      expect(uploaded(thirdUrl), findsOneWidget);
      expect(find.byTooltip('Remove image 3'), findsOneWidget);
      expect(result, isNull);

      rejectSave = false;
      await tester.tap(find.text('Save Draft'));
      await tester.pumpAndSettle();
      expect(find.byType(BreederCreatePost), findsNothing);
      expect(find.text('Open'), findsOneWidget);
      expect(result?.post, {
        ...savedPost,
        if (!returnsImages) 'images': retainedImages,
      });
      expect(updateRequests, 2);
    });
  }

  testWidgets('the editor limit counts retained photos and selected uploads',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final service = _ManagementService();
    final post = {
      ...service.post,
      'status': 'published',
      'images': [
        for (var i = 1; i <= 10; i++)
          {'id': i, 'url': 'https://example.com/photo-$i.png'},
      ],
    };
    service.post.addAll(post);
    final picker = _Picker()
      ..images = [
        for (final name in ['new.png', 'second.png', 'extra.png'])
          XFile.fromData(
            base64Decode(
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNwCF4MAAINATelPoiCAAAAAElFTkSuQmCC'),
            path: name,
          ),
      ];
    await open(tester, service, picker: picker, existingPost: post);
    final addImages = addImagesButton();
    expect(find.text('10 of 10 images'), findsOneWidget);
    expect(tester.widget<FilledButton>(addImages).onPressed, isNull);
    await tapVisible(tester, find.byTooltip('Remove image 10'));
    expect(find.text('9 of 10 images'), findsOneWidget);
    expect(tester.widget<FilledButton>(addImages).onPressed, isNotNull);
    await tapVisible(tester, addImages);
    expect(picker.singlePicks, 1);
    expect(find.text('10 of 10 images'), findsOneWidget);
    expect(tester.widget<FilledButton>(addImages).onPressed, isNull);

    await tapVisible(tester, find.byTooltip('Remove image 10'));
    await tapVisible(tester, find.byTooltip('Remove image 9'));
    expect(find.text('8 of 10 images'), findsOneWidget);
    await tapVisible(tester, addImages);
    expect(picker.multiImageLimit, 2);
    expect(find.text('Select up to 10 images.'), findsOneWidget);
    expect(find.text('10 of 10 images'), findsOneWidget);
    expect(find.byTooltip('Remove image 10'), findsOneWidget);
    expect(find.byTooltip('Remove image 11'), findsNothing);
    expect(tester.widget<FilledButton>(addImages).onPressed, isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(BreederCreatePost), findsNothing);
    await open(tester, service, picker: picker, existingPost: post);
    expect(tester.widget<FilledButton>(addImages).onPressed, isNull);
    expect(find.byTooltip('View image 10 of 10'), findsOneWidget);
    expect(service.lastUploads, isEmpty);

    await tapVisible(tester, find.byTooltip('Remove image 10'));
    await tapVisible(tester, addImages);
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.byType(BreederCreatePost), findsNothing);
    expect(service.lastUploads.map((image) => image.name), ['new.png']);
    final savedImages = service.post['images'] as List;
    expect(savedImages, hasLength(10));
    expect(savedImages.take(9).map((image) => image['id']),
        [1, 2, 3, 4, 5, 6, 7, 8, 9]);
    expect(savedImages.last['url'], 'https://example.com/new/new.png');
  });

  testWidgets('editing protects saved images if an attachment ID is missing',
      (tester) async {
    final service = _ManagementService();
    await open(tester, service, existingPost: {
      ...service.post,
      'images': [
        {'id': 301, 'url': currentUrl},
        {'url': secondUrl},
      ],
    });
    expect(find.byTooltip('View image 1 of 2'), findsOneWidget);
    expect(find.byTooltip('View image 2 of 2'), findsOneWidget);
    expect(find.byTooltip('Remove image 1'), findsNothing);
    expect(find.byTooltip('Remove image 2'), findsNothing);
    expect(tester.widget<FilledButton>(addImagesButton()).onPressed, isNotNull);
  });

  testWidgets('My Posts shows the gallery saved by a published post edit',
      (tester) async {
    final service = _ManagementService();
    service.post.addAll({'status': 'published', 'images': uploadedImages});
    await tester
        .pumpWidget(MaterialApp(home: BreederMyPosts(service: service)));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byTooltip('Post actions'));
    await tapVisible(tester, find.text('Edit post'));
    await tapVisible(tester, find.byTooltip('Remove image 2'));
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    expect(find.byType(BreederCreatePost), findsNothing);
    expect(find.text('Published'), findsOneWidget);
    final gallery = tester.widget<BreederPostGallery>(
      find.byType(BreederPostGallery),
    );
    expect(gallery.images.map((image) => image.id), [301, 300]);
  });

  testWidgets('composer removes a hidden attachment and keeps upload order',
      (tester) async {
    final service = _Service();
    final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNwCF4MAAINATelPoiCAAAAAElFTkSuQmCC');
    final picker = _Picker()
      ..images = [
        for (var index = 1; index <= 6; index++)
          XFile.fromData(png, path: 'photo-$index.png'),
      ];
    await open(tester, service, picker: picker);
    await fill(tester);
    await tester.ensureVisible(find.text('Select files'));
    await tester.tap(find.text('Select files'));
    await tester.pumpAndSettle();
    expect(find.text('+2'), findsOneWidget);
    expect(find.byTooltip('Remove image 5'), findsNothing);

    final overlay = find.text('+2');
    await tester.ensureVisible(overlay);
    await tester.tapAt(tester.getCenter(overlay));
    await tester.pumpAndSettle();
    expect(find.text('4 of 6'), findsOneWidget);
    await tester.tap(find.byTooltip('Next image'));
    await tester.pumpAndSettle();
    expect(find.text('5 of 6'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove current image'));
    await tester.pumpAndSettle();
    expect(find.text('5 of 5'), findsOneWidget);
    await tester.tap(find.byTooltip('Close image viewer'));
    await tester.pumpAndSettle();
    expect(find.text('+1'), findsOneWidget);

    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();
    expect(service.images.map((image) => image.name), [
      'photo-1.png',
      'photo-2.png',
      'photo-3.png',
      'photo-4.png',
      'photo-6.png',
    ]);
  });

  testWidgets('My Posts previews published media and respects menu permissions',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const imageUrl = 'https://example.com/coop.jpg';
    final service = _ManagementService()
      ..post.addAll({
        'author': {
          'id': 25,
          'name': 'Juan Dela Cruz',
          'can_follow': true,
          'is_following': false,
        },
        'title': 'Farm update',
        'body': 'The new pens are ready.',
        'status': 'published',
        'published_at': '2026-08-05T07:00:00.000000Z',
        'images': [
          {'url': imageUrl}
        ],
        'can_edit': false,
        'can_delete': true,
        'can_like': true,
        'can_comment': true,
      });
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.6)),
        child: child!,
      ),
      home: BreederMyPosts(service: service),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Juan Dela Cruz'), findsOneWidget);
    expect(find.text('Farm update'), findsOneWidget);
    expect(find.text('The new pens are ready.'), findsOneWidget);
    expect(find.text('Published'), findsOneWidget);
    expect(find.byType(BreederPostGallery), findsOneWidget);
    expect(_imageSource(tester.widget<Image>(find.byType(Image))),
        const NetworkImage(imageUrl));
    expect(find.byType(BreederPostReactions), findsNothing);
    expect(find.text('Follow'), findsNothing);
    expect(find.text('Add Comment'), findsNothing);

    await tester.tap(find.byTooltip('Post actions'));
    await tester.pumpAndSettle();
    expect(find.text('Edit post'), findsNothing);
    expect(find.text('Delete post'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('My Posts keeps the first page while retrying an older page',
      (tester) async {
    final service = _ManagementService()..paginate = true;
    await tester.pumpWidget(
      MaterialApp(home: BreederMyPosts(service: service)),
    );
    await tester.pumpAndSettle();
    expect(find.text('My draft'), findsOneWidget);
    expect(find.text('Earlier published post'), findsNothing);
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.text('My draft'), findsOneWidget);
    expect(find.text('Unable to load more.'), findsOneWidget);
    service.rejectLoadMore = false;
    await tester.tap(find.text('Retry loading more'));
    await tester.pumpAndSettle();
    expect(find.text('My draft'), findsOneWidget);
    expect(find.text('Earlier published post'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });
}
