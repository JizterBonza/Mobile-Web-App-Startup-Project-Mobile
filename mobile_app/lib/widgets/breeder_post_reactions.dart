import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../models/breeder_post_reaction.dart';
import '../provider/klasrum_provider.dart';
import '../services/api_service.dart';
import '../utils/auth_guard.dart';
import '../utils/snackbar_helper.dart';

class BreederPostReactions extends StatelessWidget {
  const BreederPostReactions({
    super.key,
    required this.post,
    this.iconSize = 16,
    this.fallbackCommentsCount = 0,
    this.onComments,
  });

  final Map<String, dynamic> post;
  final double iconSize;
  final int fallbackCommentsCount;
  final VoidCallback? onComments;

  Future<void> _setLiked(
    BuildContext context,
    KlasrumProvider provider,
    String id, {
    required bool liked,
  }) async {
    final revision = ApiService.sessionRevision;
    if (!await requireAuth(context) ||
        !context.mounted ||
        revision != ApiService.sessionRevision) {
      return;
    }
    try {
      await provider.setPostLiked(id, liked: liked);
    } catch (error) {
      if (!context.mounted || revision != ApiService.sessionRevision) return;
      final message = error is FormatException
          ? error.message
          : 'Unable to update the like. Please try again.';
      SnackbarHelper.showError(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = post['id']?.toString();
    final provider = context.read<KlasrumProvider?>();
    final (currentReaction, updating, busy) =
        context.select<KlasrumProvider?, (BreederPostReaction?, bool, bool)>(
      (provider) => provider == null || id == null
          ? (null, false, false)
          : (
              provider.postReaction(id),
              provider.isUpdatingLike(id),
              provider.isUpdatingPost(id)
            ),
    );
    final reaction = currentReaction ??
        BreederPostReaction.fromPost(post,
            fallbackCommentsCount: fallbackCommentsCount);
    final canLike = provider != null &&
        id != null &&
        id.isNotEmpty &&
        post['can_like'] != false &&
        post['status'] != 'draft' &&
        !busy;
    const muted = Color(0xFF566074);
    const countStyle = TextStyle(fontSize: 11, color: muted);
    final actionLabel = reaction.isLiked ? 'Unlike post' : 'Like post';
    final comments = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SvgPicture.asset(
          'assets/icons/comment.svg',
          width: iconSize - 1,
          height: iconSize - 1,
        ),
        const SizedBox(width: 4),
        Text(_compact(reaction.commentsCount), style: countStyle),
      ],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: actionLabel,
          child: Semantics(
            button: true,
            enabled: canLike,
            toggled: reaction.isLiked,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: canLike
                    ? () => _setLiked(context, provider, id,
                        liked: !reaction.isLiked)
                    : null,
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (updating)
                        SizedBox.square(
                          dimension: iconSize,
                          child:
                              const CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        SvgPicture.asset(
                          'assets/icons/like.svg',
                          width: iconSize,
                          height: iconSize,
                          colorFilter: reaction.isLiked
                              ? const ColorFilter.mode(
                                  Colors.red, BlendMode.srcIn)
                              : null,
                        ),
                      const SizedBox(width: 4),
                      Text(_compact(reaction.likesCount), style: countStyle),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (onComments == null)
          comments
        else
          Tooltip(
            message: 'View comments',
            child: InkWell(
              onTap: onComments,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                child: Center(child: comments),
              ),
            ),
          ),
      ],
    );
  }

  String _compact(int count) {
    if (count < 1000) return '$count';
    final thousands = (count / 1000).toStringAsFixed(1);
    return '${thousands.replaceFirst(RegExp(r'\.0$'), '')} K';
  }
}
