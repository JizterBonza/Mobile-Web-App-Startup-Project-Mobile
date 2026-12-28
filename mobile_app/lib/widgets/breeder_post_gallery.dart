import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/breeder_post_image.dart';

class BreederPostGallery extends StatelessWidget {
  const BreederPostGallery({
    super.key,
    required this.images,
    this.onRemove,
    this.canRemove,
    this.showAll = false,
  });

  final List<BreederPostImage> images;
  final bool Function(int index)? onRemove;
  final bool Function(BreederPostImage image)? canRemove;
  final bool showAll;

  static const _gap = 4.0;
  static const _maxHeight = 520.0;

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty) return const SizedBox.shrink();
    if (showAll) return _buildAllImages();
    final visible = math.min(images.length, 4);
    final aspectRatio = switch (visible) {
      1 => 16 / 9,
      2 => 2.0,
      3 => 4 / 3,
      _ => 1.0,
    };
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.hasBoundedWidth
          ? constraints.maxWidth
          : MediaQuery.sizeOf(context).width;
      final tiles = [
        for (var index = 0; index < visible; index++) _tile(context, index),
      ];
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => _openViewer(context, 0),
        child: SizedBox(
          width: width,
          height: math.min(width / aspectRatio, _maxHeight),
          child: switch (visible) {
            1 => tiles[0],
            2 => _row(tiles[0], tiles[1]),
            3 => _row(
                tiles[0],
                _column(tiles[1], tiles[2]),
                leftFlex: 3,
                rightFlex: 2,
              ),
            _ => _column(
                _row(tiles[0], tiles[1]),
                _row(tiles[2], tiles[3]),
              ),
          },
        ),
      );
    });
  }

  Widget _buildAllImages() => LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 420 ? 3 : 2;
        final tileSize = (width - _gap * (columns - 1)) / columns;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (var index = 0; index < images.length; index++)
              SizedBox.square(
                  dimension: tileSize, child: _tile(context, index)),
          ],
        );
      });

  void _openViewer(BuildContext context, int index) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _BreederImageViewer(
          images: images,
          initialIndex: index,
          onRemove: onRemove,
          canRemove: canRemove,
        ),
      ),
    );
  }

  Widget _row(
    Widget left,
    Widget right, {
    int leftFlex = 1,
    int rightFlex = 1,
  }) =>
      Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: leftFlex, child: left),
          const SizedBox(width: _gap),
          Expanded(flex: rightFlex, child: right),
        ],
      );

  Widget _column(Widget top, Widget bottom) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: top),
          const SizedBox(height: _gap),
          Expanded(child: bottom),
        ],
      );

  Widget _tile(BuildContext context, int index) {
    final image = images[index];
    final hiddenCount = !showAll && index == 3 ? images.length - 4 : 0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _GalleryImage(image: image, fit: BoxFit.cover),
          if (hiddenCount > 0)
            ColoredBox(
              color: const Color(0x99000000),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '+$hiddenCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            child: Tooltip(
              message: 'View image ${index + 1} of ${images.length}',
              child: InkWell(
                onTap: () => _openViewer(context, index),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          if (onRemove != null && (canRemove?.call(image) ?? true))
            Positioned(
              top: 0,
              right: 0,
              child: IconButton.filledTonal(
                tooltip: 'Remove image ${index + 1}',
                onPressed: () => onRemove!(index),
                icon: Icon(showAll ? Icons.delete_outline : Icons.close,
                    size: 18),
              ),
            ),
        ],
      ),
    );
  }
}

class _GalleryImage extends StatelessWidget {
  const _GalleryImage({required this.image, required this.fit});

  final BreederPostImage image;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final provider = image.provider;
    if (provider != null) return _render(provider);
    if (!image.hasLocalFile) return _placeholder(broken: true);
    return FutureBuilder<ImageProvider>(
      key: ObjectKey(image),
      future: image.loadLocal(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return _placeholder(broken: true);
        final loaded = snapshot.data;
        return loaded == null ? _placeholder() : _render(loaded);
      },
    );
  }

  Widget _render(ImageProvider provider) =>
      LayoutBuilder(builder: (context, constraints) {
        final scale = MediaQuery.devicePixelRatioOf(context);
        int pixels(double size) =>
            math.max(1, (size * scale).clamp(0, 4096).ceil());
        final longest = constraints.biggest.longestSide;
        final decodeWidth =
            fit == BoxFit.cover ? longest : constraints.maxWidth;
        final decodeHeight =
            fit == BoxFit.cover ? longest : constraints.maxHeight;
        return Image(
          image: ResizeImage(
            provider,
            width: pixels(decodeWidth),
            height: pixels(decodeHeight),
            policy: ResizeImagePolicy.fit,
          ),
          fit: fit,
          excludeFromSemantics: true,
          loadingBuilder: (context, child, progress) =>
              progress == null ? child : _placeholder(),
          errorBuilder: (context, error, stackTrace) =>
              _placeholder(broken: true),
        );
      });

  Widget _placeholder({bool broken = false}) => ColoredBox(
        color: fit == BoxFit.cover ? const Color(0xFFE4E7EC) : Colors.black,
        child: broken
            ? Center(
                child: Icon(
                  Icons.broken_image_outlined,
                  color: fit == BoxFit.cover ? Colors.black54 : Colors.white70,
                ),
              )
            : const SizedBox.expand(),
      );
}

class _BreederImageViewer extends StatefulWidget {
  const _BreederImageViewer({
    required this.images,
    required this.initialIndex,
    this.onRemove,
    this.canRemove,
  });

  final List<BreederPostImage> images;
  final int initialIndex;
  final bool Function(int index)? onRemove;
  final bool Function(BreederPostImage image)? canRemove;

  @override
  State<_BreederImageViewer> createState() => _BreederImageViewerState();
}

class _BreederImageViewerState extends State<_BreederImageViewer> {
  late final _images = List.of(widget.images);
  late int _index = widget.initialIndex;
  late final _pages = PageController(initialPage: _index);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _move(int offset) {
    final target = _index + offset;
    if (!_pages.hasClients || target < 0 || target >= _images.length) return;
    _pages.animateToPage(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  void _remove() {
    if (widget.onRemove?.call(_index) != true) return;
    if (_images.length == 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _images.removeAt(_index);
      _index = math.min(_index, _images.length - 1);
    });
    _pages.jumpToPage(_index);
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _move(-1);
      case LogicalKeyboardKey.arrowRight:
        _move(1);
      case LogicalKeyboardKey.escape:
        Navigator.of(context).pop();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            tooltip: 'Close image viewer',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
          ),
          centerTitle: true,
          title: _images.length > 1
              ? Text('${_index + 1} of ${_images.length}')
              : null,
          actions: [
            if (widget.onRemove != null &&
                (widget.canRemove?.call(_images[_index]) ?? true))
              IconButton(
                tooltip: 'Remove current image',
                onPressed: _remove,
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              PageView.builder(
                controller: _pages,
                itemCount: _images.length,
                onPageChanged: (index) {
                  if (index < _images.length && index != _index) {
                    setState(() => _index = index);
                  }
                },
                itemBuilder: (context, index) => _GalleryImage(
                  image: _images[index],
                  fit: BoxFit.contain,
                ),
              ),
              if (_index > 0)
                _navigationButton(
                  alignment: Alignment.centerLeft,
                  tooltip: 'Previous image',
                  icon: Icons.chevron_left,
                  onPressed: () => _move(-1),
                ),
              if (_index < _images.length - 1)
                _navigationButton(
                  alignment: Alignment.centerRight,
                  tooltip: 'Next image',
                  icon: Icons.chevron_right,
                  onPressed: () => _move(1),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navigationButton({
    required Alignment alignment,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) =>
      Align(
        alignment: alignment,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: IconButton(
            style: IconButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: const Color(0x99000000),
            ),
            tooltip: tooltip,
            onPressed: onPressed,
            icon: Icon(icon),
          ),
        ),
      );
}
