import 'package:flutter/painting.dart';
import 'package:image_picker/image_picker.dart';

import '../utils/media_url.dart';

class BreederPostImage {
  BreederPostImage.network(String url) : this._(provider: NetworkImage(url));

  BreederPostImage.file(XFile file) : this._(file: file);

  BreederPostImage._({this.provider, XFile? file, this.serverData})
      : _file = file;

  final ImageProvider? provider;
  final XFile? _file;
  final Map<Object?, Object?>? serverData;
  Future<ImageProvider>? _localProvider;

  bool get hasLocalFile => _file != null;

  int? get id {
    final value = int.tryParse(serverData?['id']?.toString() ?? '');
    return value != null && value > 0 ? value : null;
  }

  Future<ImageProvider> loadLocal() =>
      _localProvider ??= _file!.readAsBytes().then(MemoryImage.new);

  static List<BreederPostImage> fromPost(
    Map<String, dynamic> post, {
    bool includeUnavailable = false,
  }) {
    final entries = post['images'];
    if (entries is List) {
      final images = entries.map(_fromEntry).toList();
      if (includeUnavailable || images.isEmpty) return images;
      final available =
          images.where((image) => image.provider != null).toList();
      if (available.isNotEmpty) return available;
    } else {
      final url = resolveItemImageUrl(entries);
      if (url != null) return [BreederPostImage.network(url)];
    }

    final localPath = post['localMediaPath']?.toString().trim();
    if (localPath != null && localPath.isNotEmpty) {
      return [BreederPostImage.file(XFile(localPath))];
    }

    final media = resolveItemImageUrls(post['media']);
    if (media.isNotEmpty) return media.map(BreederPostImage.network).toList();

    final url = resolveMediaUrl(post['mediaUrl']?.toString()) ??
        resolveMediaUrl(post['media_url']?.toString());
    return url == null ? [] : [BreederPostImage.network(url)];
  }

  static BreederPostImage _fromEntry(Object? entry) {
    final url = resolveItemImageUrl([entry]);
    return BreederPostImage._(
      provider: url == null ? null : NetworkImage(url),
      serverData: entry is Map ? entry : null,
    );
  }
}
