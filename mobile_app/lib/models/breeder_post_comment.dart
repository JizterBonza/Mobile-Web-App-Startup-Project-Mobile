import 'breeder_post_reaction.dart';

class BreederPostComment {
  BreederPostComment.fromJson(Map json)
      : id = json['id']?.toString() ?? '',
        postId = json['post_id']?.toString() ?? '',
        body = json['body'] is String ? json['body'] as String : '',
        author = json['author'] is Map
            ? Map<String, dynamic>.from(json['author'] as Map)
            : const {},
        createdAt = DateTime.tryParse(json['created_at']?.toString() ?? ''),
        canEdit = json['can_edit'] == true,
        canDelete = json['can_delete'] == true {
    if (id.trim().isEmpty || postId.trim().isEmpty || body.trim().isEmpty) {
      throw const FormatException('The server returned an invalid comment.');
    }
  }

  final String id;
  final String postId;
  final String body;
  final Map<String, dynamic> author;
  final DateTime? createdAt;
  final bool canEdit;
  final bool canDelete;
}

class BreederCommentChange {
  const BreederCommentChange({
    required this.reaction,
    this.comment,
    this.deletedCommentId,
  });

  final BreederPostReaction reaction;
  final BreederPostComment? comment;
  final String? deletedCommentId;
}
