import 'package:flutter/material.dart';

import '../../../models/breeder_page.dart';
import '../../../provider/breeder_pagination.dart';
import '../../../services/api_service.dart';
import '../../../services/breeder_posts_service.dart';
import '../../../widgets/breeder_load_more.dart';
import '../../../widgets/breeder_post_access.dart';
import '../../../widgets/breeder_post_card.dart';
import 'breederCreatePost.dart';

enum _PostAction { edit, delete }

class BreederMyPosts extends StatelessWidget {
  const BreederMyPosts({super.key, this.service});

  final BreederPostsService? service;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Posts')),
      body: BreederPostAccess(
        builder: (context, allowed) => switch (allowed) {
          true => _MyPostList(
              key: ValueKey(ApiService.sessionRevision),
              service: service ?? BreederPostsService(),
            ),
          false =>
            const Center(child: Text(BreederPostsService.breederOnlyMessage)),
          null => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _MyPostList extends StatefulWidget {
  const _MyPostList({super.key, required this.service});

  final BreederPostsService service;

  @override
  State<_MyPostList> createState() => _MyPostListState();
}

class _MyPostListState extends State<_MyPostList> {
  final int _sessionRevision = ApiService.sessionRevision;
  final _posts = BreederPagination<Map<String, dynamic>>(
    (post) => post['id']?.toString(),
  );
  bool _busy = false;

  bool get _hasCurrentSession =>
      mounted && _sessionRevision == ApiService.sessionRevision;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _posts.dispose();
    super.dispose();
  }

  Future<BreederPage<Map<String, dynamic>>> _fetch(BreederPageKey? key) =>
      widget.service.fetchMyPosts(continuation: key);

  Future<void> _reload() async {
    if (!_hasCurrentSession) return;
    await _posts.refresh(_fetch);
  }

  void _showMessage(String message) {
    if (_hasCurrentSession) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _edit(String id, Map<String, dynamic> summary) async {
    if (_busy || _posts.isLoading || !_hasCurrentSession) return;
    setState(() => _busy = true);
    try {
      final details = await widget.service.fetchPost(id);
      if (!mounted || _sessionRevision != ApiService.sessionRevision) return;
      final post = {...summary, ...details};
      final result = await Navigator.of(context).push<BreederCreatePostResult>(
        MaterialPageRoute(
          builder: (_) =>
              BreederCreatePost(service: widget.service, existingPost: post),
        ),
      );
      if (!_hasCurrentSession || result == null) return;
      _posts.upsert({
        ...post,
        ...result.cardPost,
        'id': id,
        'status': result.isDraft ? 'draft' : 'published'
      });
      _showMessage(result.isDraft ? 'Draft saved.' : 'Post saved.');
      await _reload();
    } on FormatException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('Unable to open this post. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(String id) async {
    if (_busy || _posts.isLoading || !_hasCurrentSession) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete post?'),
        content: const Text('This permanently deletes the post.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || _busy || !_hasCurrentSession) return;
    setState(() => _busy = true);
    try {
      await widget.service.deletePost(id);
      if (!_hasCurrentSession) return;
      _posts.remove(id);
      _showMessage('Post deleted.');
      await _reload();
    } on FormatException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('Unable to delete this post. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget? _postActions(Map<String, dynamic> post, {required bool enabled}) {
    final id = post['id']?.toString();
    final canEdit = post['can_edit'] != false;
    final canDelete = post['can_delete'] != false;
    if (id == null || id.trim().isEmpty || (!canEdit && !canDelete)) {
      return null;
    }
    return PopupMenuButton<_PostAction>(
      tooltip: 'Post actions',
      enabled: enabled,
      icon: const Icon(Icons.more_vert, size: 18, color: Color(0xFF566074)),
      onSelected: (action) {
        switch (action) {
          case _PostAction.edit:
            _edit(id, post);
          case _PostAction.delete:
            _delete(id);
        }
      },
      itemBuilder: (context) => [
        if (canEdit)
          const PopupMenuItem(
              value: _PostAction.edit, child: Text('Edit post')),
        if (canDelete)
          const PopupMenuItem(
            value: _PostAction.delete,
            child: Text('Delete post'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _posts,
      builder: (context, _) {
        final posts = _posts.items;
        if (_posts.isRefreshing && posts.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        final disabled = _busy || _posts.isLoading;
        final showEmpty =
            posts.isEmpty && !_posts.refreshFailed && !_posts.hasMore;
        return Column(
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_posts.refreshFailed)
              Column(
                children: [
                  const Text('Unable to load your posts.'),
                  TextButton(
                    onPressed: disabled ? null : _reload,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  if (!_busy) await _reload();
                },
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
                  itemCount:
                      posts.length + (showEmpty || _posts.hasMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (showEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                            child: Text('You have no posts or drafts yet.')),
                      );
                    }
                    if (index == posts.length) {
                      return BreederLoadMore(
                        onPressed:
                            disabled ? null : () => _posts.loadMore(_fetch),
                        isLoading: _posts.isLoadingMore,
                        failed: _posts.loadMoreFailed,
                      );
                    }
                    final post = posts[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: BreederPostCard.managed(
                        post: post,
                        actions: _postActions(post, enabled: !disabled),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
