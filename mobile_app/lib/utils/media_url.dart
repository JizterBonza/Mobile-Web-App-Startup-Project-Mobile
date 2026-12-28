import 'url.dart';

/// Resolves a raw media path or URL to an absolute URL suitable for [Image.network].
String? resolveMediaUrl(String? raw) {
  if (raw == null) return null;
  final path = raw.trim();
  if (path.isEmpty || path.toLowerCase() == 'null') return null;
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return path;
  }
  final baseUrl = Url.getUrl().replaceAll(RegExp(r'/+$'), '');
  final normalized = path.startsWith('/') ? path : '/$path';
  return '$baseUrl$normalized';
}

/// Resolves shop `logo_url` / `banner_url` (absolute URL or storage-relative path).
String? resolveShopMediaUrl(dynamic raw) {
  if (raw == null) return null;
  final path = raw.toString().trim();
  if (path.isEmpty || path.toLowerCase() == 'null') return null;
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return path;
  }
  var normalized = path.startsWith('/') ? path : '/$path';
  if (!normalized.startsWith('/storage/')) {
    normalized = '/storage$normalized';
  }
  final base = Url.getUrl()
      .replaceFirst(RegExp(r'/+$'), '')
      .replaceFirst(RegExp(r'/api$'), '');
  return '$base$normalized';
}

/// Resolves [item_images] from API responses (string, list, or map entry).
String? resolveItemImageUrl(dynamic itemImages) {
  if (itemImages is String) {
    return resolveMediaUrl(itemImages);
  }

  if (itemImages is List && itemImages.isNotEmpty) {
    return _resolveItemImageEntry(itemImages.first);
  }

  return null;
}

/// Resolves every image in an item's or post's media list.
List<String> resolveItemImageUrls(dynamic itemImages) {
  if (itemImages is List) {
    return itemImages.map(_resolveItemImageEntry).whereType<String>().toList();
  }
  final url = resolveItemImageUrl(itemImages);
  return url == null ? const [] : [url];
}

String? _resolveItemImageEntry(dynamic image) {
  if (image is Map) {
    final raw = image['url'] ?? image['image_url'] ?? image['path'];
    return resolveMediaUrl(raw?.toString());
  }
  return resolveMediaUrl(image?.toString());
}
