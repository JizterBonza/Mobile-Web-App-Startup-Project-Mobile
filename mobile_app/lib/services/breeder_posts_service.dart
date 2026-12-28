import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'package:http_parser/http_parser.dart';
import 'package:http/http.dart' as http;
import '../models/breeder_page.dart';
import '../models/breeder_post_comment.dart';
import '../models/breeder_post_reaction.dart';
import '../utils/api_endpoints.dart';
import '../utils/auth_flow_helper.dart';
import 'api_service.dart';

class BreederPostsService {
  BreederPostsService({http.Client? httpClient}) : _httpClient = httpClient;

  final http.Client? _httpClient;

  static const breederOnlyMessage = 'Only breeder accounts can manage posts.';
  static const maxImages = 10;
  static const _uploadTimeout = Duration(seconds: 60);

  static Future<bool> canManagePosts() async {
    try {
      await _requireBreederToken(ApiService.sessionRevision);
      return true;
    } on FormatException {
      return false;
    }
  }

  static void _requireCurrentSession(int revision) {
    if (ApiService.sessionChanging || revision != ApiService.sessionRevision) {
      throw const FormatException(
          'Your session changed. Please sign in again.');
    }
  }

  static Future<String> _requireToken(int revision) async {
    _requireCurrentSession(revision);
    final token = await ApiService.getToken();
    _requireCurrentSession(revision);
    if (token == null || token.isEmpty) {
      throw const FormatException('Please sign in to continue.');
    }
    return token;
  }

  static Future<String> _requireBreederToken(int revision) async {
    final token = await _requireToken(revision);
    final userType = await ApiService.getUserType();
    _requireCurrentSession(revision);
    if (userType?.trim().toLowerCase() != AuthFlowHelper.breederUserType) {
      throw const FormatException(breederOnlyMessage);
    }
    return token;
  }

  static String? validateText(String title, String body) =>
      _validateTextField(title.trim(), 'Title', 255) ??
      _validateTextField(body.trim(), 'Body', 10000);

  static String? _validateTextField(String? value, String label, int limit) {
    if (value == null) return null;
    if (value.isEmpty) return '$label is required.';
    if (value.runes.length > limit) {
      return '$label must be at most ${limit == 10000 ? '10,000' : limit} characters.';
    }
    return null;
  }

  static String imageMimeType(XFile image) {
    final name = image.name.toLowerCase();
    if (name.endsWith('.jpg') || name.endsWith('.jpeg')) return 'image/jpeg';
    if (name.endsWith('.png')) return 'image/png';
    if (name.endsWith('.webp')) return 'image/webp';
    throw const FormatException('Select JPEG, PNG, or WebP images only.');
  }

  static Future<void> validateImages(List<XFile> images) async {
    if (images.length > maxImages) {
      throw const FormatException('Select up to $maxImages images.');
    }
    for (final image in images) {
      final mime = imageMimeType(image);
      final length = await image.length();
      if (length > 5 * 1024 * 1024) {
        throw FormatException('${image.name} exceeds the 5 MB limit.');
      }
      final bytes = await image
          .openRead(0, length < 12 ? length : 12)
          .fold<List<int>>([], (all, chunk) => all..addAll(chunk));
      final valid = switch (mime) {
        'image/jpeg' => bytes.length >= 3 &&
            bytes[0] == 0xff &&
            bytes[1] == 0xd8 &&
            bytes[2] == 0xff,
        'image/png' => bytes.length >= 8 &&
            bytes.take(8).join(',') == '137,80,78,71,13,10,26,10',
        _ => bytes.length >= 12 &&
            String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
            String.fromCharCodes(bytes.skip(8).take(4)) == 'WEBP',
      };
      if (!valid) {
        throw FormatException('${image.name} is not a supported image.');
      }
    }
  }

  Future<Map<String, dynamic>> createPost({
    required String title,
    required String body,
    String status = 'published',
    List<XFile> images = const [],
  }) async {
    final fields = _postFields(title, body, status);
    final response = await _sendPostRequest(
      'POST',
      Uri.parse(ApiEndpoints.breederPosts),
      ApiService.sessionRevision,
      fields: fields,
      images: images,
      timeout: _uploadTimeout,
    );
    if (response.statusCode == 401) {
      throw const FormatException('Your session expired. Please log in again.');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const FormatException('The server returned an invalid response.');
    }
    if ((response.statusCode != 200 && response.statusCode != 201) ||
        decoded is! Map ||
        decoded['success'] != true) {
      final errors = decoded is Map ? decoded['errors'] : null;
      final messages = errors is Map
          ? errors.values
              .expand((value) => value is List ? value : [value])
              .join('\n')
          : '';
      throw FormatException(messages.isNotEmpty
          ? messages
          : decoded is Map && decoded['message'] is String
              ? decoded['message'] as String
              : 'Unable to save post. Please try again.');
    }
    return _parsePost(decoded['data']);
  }

  static Map<String, String> _postFields(
      String? title, String? body, String? status) {
    final trimmedTitle = title?.trim();
    final trimmedBody = body?.trim();
    final error = _validateTextField(trimmedTitle, 'Title', 255) ??
        _validateTextField(trimmedBody, 'Body', 10000);
    if (error != null) throw FormatException(error);
    if (status != null && status != 'published' && status != 'draft') {
      throw const FormatException('Invalid post status.');
    }
    return {
      if (trimmedTitle != null) 'title': trimmedTitle,
      if (trimmedBody != null) 'body': trimmedBody,
      if (status != null) 'status': status,
    };
  }

  Future<BreederPage<Map<String, dynamic>>> fetchMyPosts({
    BreederPageKey? continuation,
  }) async {
    final response = await _sendPostRequest(
      'GET',
      _pageUri(ApiEndpoints.myBreederPosts, continuation),
      ApiService.sessionRevision,
    );
    final decoded = _decodeResponse(response, 'Unable to load your posts.');
    final envelope = decoded is Map ? decoded : null;
    final data =
        envelope?.containsKey('data') == true ? envelope!['data'] : decoded;
    final legacy = data is Map ? data : envelope;
    return BreederPage(
      _parsePostList(data),
      next: _nextPage(envelope?['meta'] ?? legacy?['meta'],
          legacy: legacy, currentPage: continuation?.page ?? 1),
    );
  }

  Future<Map<String, dynamic>> fetchPost(String id) async {
    final response = await _sendPostRequest(
      'GET',
      Uri.parse(ApiEndpoints.breederPost(id)),
      ApiService.sessionRevision,
    );
    return _parsePost(_responseData(response, 'Unable to load this post.'));
  }

  Future<Map<String, dynamic>> updatePost({
    required String id,
    String? title,
    String? body,
    String? status,
    List<int>? keepImageIds,
    List<XFile> images = const [],
  }) async {
    final revision = ApiService.sessionRevision;
    final fields = _postFields(title, body, status);
    if (keepImageIds != null) {
      if (keepImageIds.length + images.length > maxImages) {
        throw const FormatException('Select up to $maxImages images.');
      }
      if (keepImageIds.any((id) => id <= 0) ||
          keepImageIds.length != keepImageIds.toSet().length) {
        throw const FormatException('The retained image IDs are invalid.');
      }
    }
    final response = await _sendPostRequest(
      'PATCH',
      Uri.parse(ApiEndpoints.breederPost(id)),
      revision,
      fields: fields,
      keepImageIds: keepImageIds,
      images: images,
      timeout: images.isEmpty ? const Duration(seconds: 15) : _uploadTimeout,
    );
    if (response.statusCode != 204) {
      return _parsePost(_responseData(response, 'Unable to save changes.'));
    }
    if (keepImageIds != null || images.isNotEmpty) {
      try {
        return await fetchPost(id);
      } catch (_) {
        // The update already succeeded. My Posts can refresh the gallery again.
        _requireCurrentSession(revision);
      }
    }
    return {'id': id, ...fields};
  }

  Future<void> deletePost(String id) async {
    final response = await _sendPostRequest(
      'DELETE',
      Uri.parse(ApiEndpoints.breederPost(id)),
      ApiService.sessionRevision,
    );
    if (response.statusCode == 204) return;
    _responseData(response, 'Unable to delete this post.');
  }

  Future<BreederPostReaction> setPostLiked(String id,
      {required bool liked}) async {
    final response = await _sendPostRequest(
      liked ? 'PUT' : 'DELETE',
      Uri.parse(ApiEndpoints.breederPostLike(id)),
      ApiService.sessionRevision,
      breederOnly: false,
    );
    final data = _responseData(response, 'Unable to update the like.');
    return _parseReaction(data, id);
  }

  Future<BreederPage<BreederPostComment>> fetchComments(
    String postId, {
    BreederPageKey? continuation,
  }) async {
    final response = await _sendPostRequest(
      'GET',
      _pageUri(ApiEndpoints.breederPostComments(postId), continuation),
      ApiService.sessionRevision,
      breederOnly: false,
      optionalAuth: true,
    );
    final envelope = _listEnvelope(response, 'Unable to load comments.');
    final data = envelope['data'];
    if (data is! List) {
      throw const FormatException(
          'The server returned an invalid comment list.');
    }
    return BreederPage(
      data.map((comment) => _parseComment(comment, postId)).toList(),
      next: _nextPage(envelope['meta']),
    );
  }

  Future<BreederCommentChange> createComment(String postId, String body) =>
      _changeComment('POST', postId, body: body);

  Future<BreederCommentChange> updateComment(
    String postId,
    String commentId,
    String body,
  ) =>
      _changeComment('PATCH', postId, commentId: commentId, body: body);

  Future<BreederCommentChange> deleteComment(String postId, String commentId) =>
      _changeComment('DELETE', postId, commentId: commentId);

  Future<BreederCommentChange> _changeComment(
    String method,
    String postId, {
    String? commentId,
    String? body,
  }) async {
    final text = body?.trim();
    if (text != null && text.isEmpty) {
      throw const FormatException('Write a comment first.');
    }
    final deleting = method == 'DELETE';
    final response = await _sendPostRequest(
      method,
      Uri.parse(commentId == null
          ? ApiEndpoints.breederPostComments(postId)
          : ApiEndpoints.breederPostComment(postId, commentId)),
      ApiService.sessionRevision,
      fields: text == null ? null : {'body': text},
      breederOnly: false,
    );
    final data = _responseData(
      response,
      deleting
          ? 'Unable to delete the comment.'
          : 'Unable to save the comment.',
      forbidden: 'You do not have permission to change this comment.',
    );
    final reaction = _parseReaction(data, postId);
    final result = data as Map;
    if (deleting) {
      final deletedId = result['deleted_comment_id']?.toString();
      if (deletedId == null || deletedId != commentId) {
        throw const FormatException('The server returned an invalid comment.');
      }
      return BreederCommentChange(
          reaction: reaction, deletedCommentId: deletedId);
    }
    final comment = _parseComment(result['comment'], postId);
    if (commentId != null && comment.id != commentId) {
      throw const FormatException('The server returned an invalid comment.');
    }
    return BreederCommentChange(reaction: reaction, comment: comment);
  }

  Future<bool> setBreederFollowed(String id, {required bool followed}) async {
    final response = await _sendPostRequest(
      followed ? 'PUT' : 'DELETE',
      Uri.parse(ApiEndpoints.breederFollow(id)),
      ApiService.sessionRevision,
      breederOnly: false,
    );
    final data = _responseData(response, 'Unable to update the follow.',
        forbidden: 'You cannot follow or unfollow this breeder.');
    if (data is! Map ||
        data['breeder_id']?.toString() != id ||
        data['is_following'] is! bool) {
      throw const FormatException(
          'The server returned an invalid follow status.');
    }
    return data['is_following'] as bool;
  }

  static BreederPostComment _parseComment(dynamic data, String postId) {
    if (data is Map) {
      final comment = BreederPostComment.fromJson(data);
      if (comment.postId == postId) return comment;
    }
    throw const FormatException('The server returned an invalid comment.');
  }

  static BreederPostReaction _parseReaction(dynamic data, String id) {
    if (data is! Map || data['post_id']?.toString() != id) {
      throw const FormatException('The server returned an invalid reaction.');
    }
    final isLiked = data['is_liked'];
    final likesCount = data['likes_count'];
    final commentsCount = data['comments_count'];
    if (isLiked is! bool ||
        likesCount is! int ||
        likesCount < 0 ||
        commentsCount is! int ||
        commentsCount < 0) {
      throw const FormatException('The server returned an invalid reaction.');
    }
    return BreederPostReaction(
      isLiked: isLiked,
      likesCount: likesCount,
      commentsCount: commentsCount,
    );
  }

  Future<http.Response> _sendPostRequest(
    String method,
    Uri uri,
    int revision, {
    Map<String, String>? fields,
    List<int>? keepImageIds,
    List<XFile> images = const [],
    Duration timeout = const Duration(seconds: 15),
    bool breederOnly = true,
    bool optionalAuth = false,
  }) async {
    _requireCurrentSession(revision);
    final token = await (optionalAuth
        ? ApiService.getToken()
        : breederOnly
            ? _requireBreederToken(revision)
            : _requireToken(revision));
    final http.BaseRequest request;
    if (images.isEmpty) {
      final jsonRequest = http.Request(method, uri);
      if (fields != null || keepImageIds != null) {
        jsonRequest.headers['Content-Type'] = 'application/json';
        jsonRequest.body = jsonEncode({
          ...?fields,
          if (keepImageIds != null) 'keep_image_ids': keepImageIds,
        });
      }
      request = jsonRequest;
    } else {
      request = await _multipartPostRequest(
          method, uri, fields ?? const {}, images, keepImageIds);
    }
    _requireCurrentSession(revision);
    request.headers.addAll({
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    });
    final client = _httpClient ?? http.Client();
    try {
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
      _requireCurrentSession(revision);
      return response;
    } finally {
      if (_httpClient == null) client.close();
    }
  }

  Future<http.MultipartRequest> _multipartPostRequest(
    String method,
    Uri uri,
    Map<String, String> fields,
    List<XFile> images,
    List<int>? keepImageIds,
  ) async {
    await validateImages(images);
    // Laravel parses uploaded files from POST and routes the update via _method.
    final request = http.MultipartRequest('POST', uri);
    if (method == 'PATCH') request.fields['_method'] = method;
    request.fields.addAll(fields);
    if (keepImageIds != null) {
      if (keepImageIds.isEmpty) request.fields['keep_image_ids'] = '[]';
      for (var i = 0; i < keepImageIds.length; i++) {
        request.fields['keep_image_ids[$i]'] = keepImageIds[i].toString();
      }
    }
    for (var i = 0; i < images.length; i++) {
      final image = images[i];
      request.files.add(http.MultipartFile.fromBytes(
        'images[$i]',
        await image.readAsBytes(),
        filename: image.name,
        contentType: MediaType.parse(imageMimeType(image)),
      ));
    }
    return request;
  }

  static dynamic _responseData(
    http.Response response,
    String fallback, {
    String forbidden = 'You do not have access to this post.',
  }) {
    final decoded = _decodeResponse(response, fallback, forbidden: forbidden);
    return decoded is Map && decoded.containsKey('data')
        ? decoded['data']
        : decoded;
  }

  static dynamic _decodeResponse(
    http.Response response,
    String fallback, {
    String forbidden = 'You do not have access to this post.',
  }) {
    if (response.statusCode == 401) {
      throw const FormatException('Your session expired. Please log in again.');
    }
    if (response.statusCode == 403) {
      throw FormatException(forbidden);
    }
    final dynamic decoded;
    try {
      decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      throw FormatException(fallback);
    }
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        (decoded is Map && decoded['success'] == false)) {
      final errors = decoded is Map ? decoded['errors'] : null;
      if (response.statusCode == 422 && errors is Map) {
        final messages = errors.values
            .expand((value) => value is List ? value : [value])
            .whereType<String>()
            .join('\n');
        if (messages.isNotEmpty) throw FormatException(messages);
      }
      final message = decoded is Map ? decoded['message'] : null;
      throw FormatException(message is String ? message : fallback);
    }
    return decoded;
  }

  static Map<String, dynamic> _parsePost(dynamic data) {
    if (data is! Map || data['id'] == null) {
      throw const FormatException('The server returned an invalid post.');
    }
    return Map<String, dynamic>.from(data);
  }

  Future<BreederPage<Map<String, dynamic>>> fetchPosts({
    BreederPageKey? continuation,
  }) async {
    final revision = ApiService.sessionRevision;
    _requireCurrentSession(revision);
    final token = await ApiService.getToken();
    _requireCurrentSession(revision);
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final uri = _pageUri(ApiEndpoints.breederPosts, continuation,
        query: {'feed': 'all', 'per_page': '20'});
    final response = await (_httpClient?.get(uri, headers: headers) ??
            http.get(uri, headers: headers))
        .timeout(const Duration(seconds: 10));
    _requireCurrentSession(revision);
    if (response.statusCode != 200) {
      throw Exception('Unable to load breeder posts: ${response.statusCode}');
    }
    final envelope = _listEnvelope(response, 'Invalid breeder posts response');
    return BreederPage(
      _parsePostList(envelope['data']),
      next: _nextPage(envelope['meta']),
    );
  }

  static Uri _pageUri(String url, BreederPageKey? key,
      {Map<String, String> query = const {}}) {
    final cursor = key?.cursor;
    final page = key?.page;
    return Uri.parse(url).replace(queryParameters: {
      ...query,
      if (cursor != null) 'cursor': cursor,
      if (page != null) 'page': '$page',
    });
  }

  static Map _listEnvelope(http.Response response, String failure) {
    final decoded = _decodeResponse(response, failure);
    if (decoded is! Map || decoded['success'] != true) {
      throw FormatException(failure);
    }
    return decoded;
  }

  static BreederPageKey? _nextPage(dynamic meta,
      {Map? legacy, int currentPage = 1}) {
    if (meta is Map &&
        (meta.containsKey('has_more') || meta.containsKey('next_cursor'))) {
      if (meta['has_more'] == false) return null;
      final cursor = meta['next_cursor'];
      if (cursor is String && cursor.trim().isNotEmpty) {
        return (cursor: cursor, page: null);
      }
      if (meta['has_more'] == true) {
        throw const FormatException('The server did not return the next page.');
      }
      return null;
    }
    if (legacy == null) return null;
    final lastPage = int.tryParse(
        '${legacy['last_page'] ?? (meta is Map ? meta['last_page'] : null)}');
    if (lastPage == null || currentPage >= lastPage) return null;
    return (cursor: null, page: currentPage + 1);
  }

  static List<Map<String, dynamic>> _parsePostList(dynamic data) {
    if (data is Map && data['data'] is List) data = data['data'];
    if (data is Map && data.containsKey('id')) data = [data];
    if (data is! List || data.any((post) => post is! Map)) {
      throw const FormatException('Invalid breeder posts list');
    }
    return data.map((post) => Map<String, dynamic>.from(post as Map)).toList();
  }
}
