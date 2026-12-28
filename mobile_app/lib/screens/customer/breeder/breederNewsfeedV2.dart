// ignore_for_file: file_names

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../constants/constants.dart';
import '../../../models/breeder_post_image.dart';
import '../../../services/api_service.dart';
import '../../../widgets/breeder_follow_button.dart';
import '../../../widgets/breeder_newsfeed_header.dart';
import '../../../widgets/breeder_newsfeed_search.dart';
import '../../../widgets/breeder_post_access.dart';
import '../../../widgets/breeder_post_gallery.dart';
import '../../../widgets/breeder_post_reactions.dart';
import '../../common/profileScreen.dart';
import '../klasrumScreen.dart';
import 'breederCreatePost.dart';
import 'breederPostDetails.dart';
import 'breederViewProfile.dart';

/// Newsfeed content displayed below the shared Klasrum header and tabs.
///
/// Each post may contain `authorName`, `postedLabel`, `title`, `body`,
/// `mediaUrl`, `reactionCount`, and `commentCount` values.
class BreederNewsfeedV2 extends StatefulWidget {
  const BreederNewsfeedV2({
    super.key,
    required this.posts,
  });

  final List<Map<String, dynamic>> posts;

  @override
  State<BreederNewsfeedV2> createState() => _BreederNewsfeedV2State();
}

class _BreederNewsfeedV2State extends State<BreederNewsfeedV2> {
  final _searchController = TextEditingController();
  String? _userName;
  late final List<Map<String, dynamic>> _posts = List.of(widget.posts);

  @override
  void initState() {
    super.initState();
    _loadUserName();
  }

  Future<void> _loadUserName() async {
    try {
      final name = await ApiService.getUserName();
      if (mounted) setState(() => _userName = name);
    } catch (_) {
      // Keep the breeder fallback if the saved profile name is unavailable.
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openCreatePost() async {
    final result = await Navigator.of(context).push<BreederCreatePostResult>(
      MaterialPageRoute(builder: (_) => const BreederCreatePost()),
    );
    if (!mounted || result == null) return;
    if (result.isDraft) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Draft saved.')),
      );
      return;
    }

    setState(() {
      _posts.insert(0, result.cardPost);
    });
  }

  void _openProfile() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const ProfileScreen(hideBottomNavigation: true),
      ),
    );
  }

  void _openKlasrumProfile() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BreederViewProfile(
          posts: _posts,
          displayName: _userName,
        ),
      ),
    );
  }

  void _openArticles() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const KlasrumScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text;
    final isSearching = query.trim().isNotEmpty;
    final posts = filterBreederPosts(_posts, query);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildGreenHeader(context),
        _buildContentTabs(),
        BreederNewsfeedHeader(
          actionLabel: 'View Profile',
          onAction: _openKlasrumProfile,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: BreederNewsfeedSearchField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              BreederPostAccess(
                builder: (context, allowed) {
                  if (allowed != true) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Material(
                      color: AppColors.brandPrimary,
                      shape: const CircleBorder(),
                      child: InkWell(
                        onTap: _openCreatePost,
                        customBorder: const CircleBorder(),
                        child: const SizedBox(
                          width: 36,
                          height: 36,
                          child: Icon(Icons.add, size: 21, color: Colors.white),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        if (posts.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Column(
                children: [
                  Icon(Icons.wifi, size: 28, color: Colors.grey[400]),
                  const SizedBox(height: 10),
                  Text(
                    isSearching ? 'No matching posts' : 'No news posts yet',
                    style: TextStyle(
                      color: Colors.grey[700],
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
            child: Column(
              children: [
                for (final post in posts) ...[
                  _NewsfeedPostCard(key: ObjectKey(post), post: post),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildContentTabs() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _openArticles,
                child: const Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.article_outlined,
                          size: 13, color: Color(0xFF92959B)),
                      SizedBox(width: 5),
                      Text('Articles',
                          style: TextStyle(
                              fontSize: 11, color: Color(0xFF777A82))),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.brandPrimary,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.wifi, size: 13, color: Colors.white),
                      SizedBox(width: 5),
                      Text('Newsfeed',
                          style: TextStyle(
                              fontSize: 11,
                              color: Colors.white,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGreenHeader(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    return Container(
      width: double.infinity,
      color: AppColors.brandPrimary,
      padding: EdgeInsets.fromLTRB(16, topInset + 12, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openProfile,
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: Colors.white,
                    child:
                        Icon(Icons.person, color: Colors.grey[600], size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Kumusta!',
                          style: TextStyle(color: Colors.white, fontSize: 15),
                        ),
                        Text(
                          _userName?.trim().isNotEmpty == true
                              ? _userName!
                              : 'Breeder',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SvgPicture.asset(
            'assets/icons/Crate.svg',
            height: 24,
            colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
          ),
          const SizedBox(width: 14),
          SvgPicture.asset(
            'assets/icons/chat.svg',
            height: 24,
            colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
          ),
        ],
      ),
    );
  }
}

class _NewsfeedPostCard extends StatelessWidget {
  const _NewsfeedPostCard({super.key, required this.post});

  final Map<String, dynamic> post;

  String _text(String key, [String fallback = '']) {
    final value = post[key]?.toString().trim() ?? '';
    return value.isEmpty ? fallback : value;
  }

  @override
  Widget build(BuildContext context) {
    final author = post['author'];
    final authorName = author is Map && author['name'] is String
        ? author['name'] as String
        : _text('authorName', 'Klasmeyt member');
    final title = _text('title');
    final body = _text('body', _text('description'));
    final postedLabel = _text('postedLabel', 'Recently');
    final images = BreederPostImage.fromPost(post);
    return GestureDetector(
      onTap: () => BreederPostDetails.open(context, post),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE5E7EB)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x12000000),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: const Color(0xFFE5E7EB),
                  child: Icon(Icons.person, size: 18, color: Colors.grey[500]),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              authorName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (author is Map)
                            BreederFollowButton(
                              breederId: author['id'],
                              isFollowing: author['is_following'],
                              canFollow: author['can_follow'],
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        postedLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.more_horiz, size: 18, color: Colors.grey[500]),
              ],
            ),
            if (title.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ],
            if (body.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                body,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.25,
                  color: Colors.grey[600],
                ),
              ),
            ],
            if (images.isNotEmpty) ...[
              const SizedBox(height: 6),
              BreederPostGallery(images: images),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                BreederPostReactions(
                  post: post,
                  onComments: BreederPostDetails.hasThread(post)
                      ? () => BreederPostDetails.open(context, post)
                      : null,
                ),
                if (BreederPostDetails.canWrite(post))
                  TextButton(
                    onPressed: () =>
                        BreederPostDetails.open(context, post, compose: true),
                    child: const Text('Add Comment'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
