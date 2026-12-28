import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agriconnect/models/breeder_post_image.dart';
import 'package:agriconnect/screens/customer/breeder/breederPostDetails.dart';
import 'package:agriconnect/widgets/breeder_post_card.dart';
import 'package:agriconnect/widgets/breeder_post_gallery.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

String _url(int index) => 'https://example.com/coop-$index.jpg';

List<BreederPostImage> _images(int count) =>
    List.generate(count, (index) => BreederPostImage.network(_url(index)));

Finder _tile(int index, int count) =>
    find.byTooltip('View image ${index + 1} of $count');

NetworkImage _source(Image image) =>
    (image.image as ResizeImage).imageProvider as NetworkImage;

Future<void> _show(WidgetTester tester, Widget body) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: body)));
  await tester.pumpAndSettle();
}

void _galleryTest(String name, Future<void> Function(WidgetTester) run) {
  testWidgets(name, (tester) async {
    final original = debugNetworkImageHttpClientProvider;
    debugNetworkImageHttpClientProvider = _ImageClient.new;
    try {
      await run(tester);
    } finally {
      debugNetworkImageHttpClientProvider = original;
    }
  });
}

void main() {
  for (final width in [320.0, 1040.0]) {
    _galleryTest('lays out up to four tiles at width $width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _show(tester, const BreederPostGallery(images: []));
      expect(find.byType(Image), findsNothing);

      for (var count = 1; count <= 4; count++) {
        final gallery = BreederPostGallery(images: _images(count));
        await _show(tester, gallery);
        final tiles = [
          for (var index = 0; index < count; index++)
            tester.getRect(_tile(index, count)),
        ];
        expect(tiles.first.left, 0);
        expect(
          tiles.map((tile) => tile.right).reduce((a, b) => a > b ? a : b),
          width,
        );
        expect(tester.getSize(find.byWidget(gallery)).height,
            lessThanOrEqualTo(520));
        expect(
            tester.widgetList<Image>(find.byType(Image)).map((image) {
              expect(image.fit, BoxFit.cover);
              return _source(image).url;
            }),
            [for (var index = 0; index < count; index++) _url(index)]);

        if (count == 1) {
          expect(tiles[0].width, width);
        }
        if (count >= 2) {
          expect(tiles[1].left, closeTo(tiles[0].right + 4, 0.1));
          expect(tiles[1].top, tiles[0].top);
        }
        if (count == 2) {
          expect(tiles[1].size, tiles[0].size);
        }
        if (count == 3) {
          expect(tiles[0].width, greaterThan(tiles[1].width));
          expect(tiles[0].bottom, tiles[2].bottom);
          expect(tiles[2].size, tiles[1].size);
          expect(tiles[2].left, tiles[1].left);
          expect(tiles[2].top, closeTo(tiles[1].bottom + 4, 0.1));
        }
        if (count == 4) {
          expect(tiles.map((tile) => tile.size).toSet(), {tiles[0].size});
          expect(tiles[2].top, closeTo(tiles[0].bottom + 4, 0.1));
          expect(tiles[2].left, tiles[0].left);
          expect(tiles[3].left, tiles[1].left);
          expect(tiles[3].top, tiles[2].top);
        }
        expect(tester.takeException(), isNull);
      }
    });
  }

  _galleryTest('shows the overflow count on the fourth tile', (tester) async {
    for (final count in [5, 8, 12]) {
      await _show(tester, BreederPostGallery(images: _images(count)));
      final overlay = find.text('+${count - 4}');
      expect(overlay, findsOneWidget);
      expect(
        tester.getCenter(overlay),
        tester.getCenter(_tile(3, count)),
      );
      expect(tester.widget<Text>(overlay).style?.color, Colors.white);
      expect(find.byType(Image), findsNWidgets(4));
      expect(_tile(4, count), findsNothing);
    }
  });

  _galleryTest('viewer starts on the tapped tile and navigates every photo',
      (tester) async {
    const count = 8;
    await _show(tester, BreederPostGallery(images: _images(count)));

    Future<void> openTile(int index) async {
      await tester.tap(_tile(index, count));
      await tester.pumpAndSettle();
    }

    void expectPage(int index) {
      expect(find.text('${index + 1} of $count'), findsOneWidget);
      final photo = find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.fit == BoxFit.contain &&
            _source(widget) == NetworkImage(_url(index)),
      );
      expect(tester.getCenter(photo), tester.getCenter(find.byType(PageView)));
    }

    await openTile(1);
    expectPage(1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expectPage(0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsNothing);

    await openTile(3);
    expectPage(3);
    await tester.fling(find.byType(PageView), const Offset(-500, 0), 1200);
    await tester.pumpAndSettle();
    expectPage(4);
    for (var index = 5; index < count; index++) {
      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();
      expectPage(index);
    }
    expect(find.byTooltip('Next image'), findsNothing);
    await tester.tap(find.byTooltip('Previous image'));
    await tester.pumpAndSettle();
    expectPage(6);
    await tester.tap(find.byTooltip('Close image viewer'));
    await tester.pumpAndSettle();
    expect(find.text('+4'), findsOneWidget);

    final firstTile = tester.getRect(_tile(0, count));
    await tester.tapAt(Offset(firstTile.right + 2, firstTile.center.dy));
    await tester.pumpAndSettle();
    expectPage(0);
  });

  _galleryTest('post cards and details use the supplied attachment order',
      (tester) async {
    final post = {
      'images': [
        for (final index in [2, 1, 0]) {'url': _url(index), 'position': index},
      ],
      'mediaUrl': 'https://example.com/legacy.jpg',
    };
    List<String> displayedUrls() => tester
        .widgetList<Image>(find.byType(Image))
        .map((image) => _source(image).url)
        .toList();

    await _show(
        tester, SingleChildScrollView(child: BreederPostCard(post: post)));
    expect(displayedUrls(), [_url(2), _url(1), _url(0)]);
    await tester.pumpWidget(
      MaterialApp(home: BreederPostDetails(post: post)),
    );
    await tester.pumpAndSettle();
    expect(displayedUrls(), [_url(2), _url(1), _url(0)]);
  });

  _galleryTest('a broken image keeps its tile and can be opened',
      (tester) async {
    await _show(
      tester,
      BreederPostGallery(images: [
        BreederPostImage.network('https://example.com/broken.jpg'),
        BreederPostImage.network(_url(1)),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    expect(tester.getSize(_tile(0, 2)), tester.getSize(_tile(1, 2)));
    await tester.tap(_tile(0, 2));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });

  _galleryTest('removing the only photo closes the viewer', (tester) async {
    var removed = false;
    await _show(
      tester,
      BreederPostGallery(
        images: _images(1),
        onRemove: (index) {
          removed = index == 0;
          return removed;
        },
      ),
    );
    await tester.tap(_tile(0, 1));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Next image'), findsNothing);
    await tester.tap(find.byTooltip('Remove current image'));
    await tester.pumpAndSettle();
    expect(removed, isTrue);
    expect(find.byType(PageView), findsNothing);
  });
}

class _ImageClient extends Fake implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _ImageRequest(url.path == '/broken.jpg' ? 404 : 200);
}

class _ImageRequest extends Fake implements HttpClientRequest {
  _ImageRequest(this.status);

  final int status;

  @override
  Future<HttpClientResponse> close() async => _ImageResponse(status);
}

class _ImageResponse extends StreamView<List<int>>
    implements HttpClientResponse {
  _ImageResponse(this.statusCode) : super(Stream.value(_png));

  static final _png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNwCF4MAAINATelPoiCAAAAAElFTkSuQmCC');

  @override
  final int statusCode;

  @override
  int get contentLength => _png.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
