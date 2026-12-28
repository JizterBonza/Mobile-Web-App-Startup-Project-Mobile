import 'package:flutter/material.dart';

import '../models/breeder_post_image.dart';
import '../screens/customer/breeder/breederPostDetails.dart';
import 'breeder_follow_button.dart';
import 'breeder_post_gallery.dart';
import 'breeder_post_reactions.dart';
import 'user_profile_avatar.dart';

class BreederPostCard extends StatelessWidget {
  const BreederPostCard({super.key, required this.post})
      : _managed = false,
        actions = null;

  const BreederPostCard.managed({
    super.key,
    required this.post,
    this.actions,
  }) : _managed = true;

  final bool _managed;
  final Widget? actions;

  final Map<String, dynamic> post;

  String _text(String key, [String fallback = '']) {
    final value = post[key]?.toString().trim() ?? '';
    return value.isEmpty ? fallback : value;
  }

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF161B2E);
    const muted = Color(0xFF566074);
    final authorData = post['author'] is Map ? post['author'] as Map : const {};
    final author = authorData['name']?.toString() ??
        _text('authorName', _text('author_name', 'Klasmeyt member'));
    final title = _text('title', _managed ? 'Untitled post' : '');
    final body = _text('body', _text('description'));
    final postStatus = post['status'];
    final status = switch (postStatus) {
      'draft' => 'Draft',
      'published' => 'Published',
      _ => '',
    };
    final dateTime = DateTime.tryParse(
      _text(_managed && postStatus == 'draft' ? 'updated_at' : 'published_at'),
    )?.toLocal();
    const months = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC'
    ];
    final date = dateTime == null
        ? _text('postedDateLabel')
        : '${months[dateTime.month - 1]} ${dateTime.day.toString().padLeft(2, '0')}, ${dateTime.year}';
    final time = dateTime == null
        ? _text('postedTimeLabel')
        : '${(dateTime.hour % 12 == 0 ? 12 : dateTime.hour % 12).toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}${dateTime.hour < 12 ? 'AM' : 'PM'}';
    final timestamp = switch ((date.isNotEmpty, time.isNotEmpty)) {
      (true, true) => '$date   |   $time',
      (true, false) => date,
      (false, true) => time,
      (false, false) => _text('postedLabel', _managed ? '' : 'Recently'),
    };
    final timestampLabel = Text(
      timestamp,
      style: const TextStyle(
        color: muted,
        fontSize: 10,
        letterSpacing: 0.4,
      ),
    );
    final images = BreederPostImage.fromPost(post);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 5,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              UserProfileAvatar(
                  size: 28,
                  imageUrl: authorData['avatar_url']?.toString(),
                  backgroundColor: const Color(0xFFC2C2C2),
                  iconColor: muted,
                  iconSize: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!_managed)
                      BreederFollowButton(
                        breederId: authorData['id'],
                        isFollowing: authorData['is_following'],
                        canFollow: authorData['can_follow'],
                      ),
                  ],
                ),
              ),
              if (!_managed)
                const Icon(Icons.more_vert, size: 18, color: muted)
              else if (actions != null)
                actions!,
            ],
          ),
          if (_managed && status.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F0F0),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      status,
                      style: const TextStyle(
                        color: muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (timestamp.isNotEmpty) timestampLabel,
              ],
            ),
          ] else if (timestamp.isNotEmpty) ...[
            const SizedBox(height: 10),
            timestampLabel,
          ],
          if (title.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                color: ink,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                height: 1.2,
              ),
            ),
          ],
          if (body.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              body,
              style: const TextStyle(color: muted, fontSize: 12, height: 1.3),
            ),
          ],
          if (images.isNotEmpty || !_managed) const SizedBox(height: 8),
          if (images.isNotEmpty) BreederPostGallery(images: images),
          if (!_managed) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                BreederPostReactions(
                  post: post,
                  iconSize: 20,
                  onComments: BreederPostDetails.hasThread(post)
                      ? () => BreederPostDetails.open(context, post)
                      : null,
                ),
                if (BreederPostDetails.canWrite(post)) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextButton(
                      onPressed: () =>
                          BreederPostDetails.open(context, post, compose: true),
                      style: TextButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        backgroundColor: const Color(0xFFF0F0F0),
                        foregroundColor: muted,
                        textStyle: const TextStyle(fontSize: 11),
                      ),
                      child: const Text('Add Comment'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
