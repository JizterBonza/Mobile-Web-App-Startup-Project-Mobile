class BreederPostReaction {
  const BreederPostReaction({
    required this.isLiked,
    required this.likesCount,
    required this.commentsCount,
  });

  factory BreederPostReaction.fromPost(
    Map<String, dynamic> post, {
    int fallbackCommentsCount = 0,
  }) {
    return BreederPostReaction(
      isLiked: (post['is_liked'] ?? post['liked']) == true,
      likesCount: _count(post['likes_count'] ??
              post['reactionCount'] ??
              post['reactions_count']) ??
          0,
      commentsCount: _count(post['comments_count'] ?? post['commentCount']) ??
          fallbackCommentsCount,
    );
  }

  final bool isLiked;
  final int likesCount;
  final int commentsCount;

  static int? _count(Object? value) => switch (value) {
        num count => count.toInt(),
        String count => int.tryParse(count),
        _ => null,
      };
}
