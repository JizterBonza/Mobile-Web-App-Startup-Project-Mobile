import 'package:flutter/material.dart';

import '../../constants/constants.dart';
import '../../widgets/breeder_load_more.dart';
import '../../widgets/breeder_newsfeed_header.dart';
import '../../widgets/breeder_newsfeed_search.dart';
import '../../widgets/breeder_post_card.dart';

/// Newsfeed content displayed below the shared Klasrum header and tabs.
///
/// API posts use nested author data and published_at timestamps.
/// Legacy posts may contain `authorName`, `postedLabel`, `postedDateLabel`,
/// `postedTimeLabel`, `title`, `body`, `mediaUrl`, `reactionCount`, and
/// `commentCount` values.
class BreederNewsfeed extends StatefulWidget {
  const BreederNewsfeed({
    super.key,
    required this.posts,
    this.onAddPost,
    this.onManagePosts,
    this.isLoading = false,
    this.error,
    this.onRetry,
    this.onLoadMore,
    this.isLoadingMore = false,
    this.loadMoreFailed = false,
  });

  final List<Map<String, dynamic>> posts;
  final VoidCallback? onAddPost;
  final VoidCallback? onManagePosts;
  final bool isLoading;
  final String? error;
  final VoidCallback? onRetry;
  final VoidCallback? onLoadMore;
  final bool isLoadingMore;
  final bool loadMoreFailed;

  @override
  State<BreederNewsfeed> createState() => _BreederNewsfeedState();
}

class _BreederNewsfeedState extends State<BreederNewsfeed> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text;
    final isSearching = query.trim().isNotEmpty;
    final posts = filterBreederPosts(widget.posts, query);
    final onAddPost = widget.onAddPost;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BreederNewsfeedHeader(
          actionLabel: 'My Posts',
          onAction: widget.onManagePosts,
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
              if (onAddPost != null) ...[
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Create post',
                  onPressed: onAddPost,
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.brandPrimary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(36, 36),
                  ),
                  icon: const Icon(Icons.add, size: 21),
                ),
              ],
            ],
          ),
        ),
        if (widget.isLoading && widget.posts.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (widget.error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Text(widget.error!),
              TextButton(
                  onPressed: widget.isLoading ? null : widget.onRetry,
                  child: const Text('Retry')),
            ]),
          ),
        if (posts.isEmpty &&
            !widget.isLoading &&
            widget.error == null &&
            (isSearching || widget.onLoadMore == null))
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final post in posts) ...[
                  BreederPostCard(post: post),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        if (!isSearching && widget.onLoadMore != null)
          BreederLoadMore(
            onPressed: widget.isLoading ? null : widget.onLoadMore,
            isLoading: widget.isLoadingMore,
            failed: widget.loadMoreFailed,
          ),
      ],
    );
  }
}
