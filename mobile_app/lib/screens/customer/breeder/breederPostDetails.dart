import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../constants/constants.dart';
import '../../../models/breeder_page.dart';
import '../../../models/breeder_post_comment.dart';
import '../../../models/breeder_post_image.dart';
import '../../../provider/breeder_pagination.dart';
import '../../../provider/klasrum_provider.dart';
import '../../../services/api_service.dart';
import '../../../utils/auth_guard.dart';
import '../../../widgets/breeder_load_more.dart';
import '../../../widgets/breeder_post_gallery.dart';
import '../../../widgets/breeder_post_reactions.dart';
import '../../../widgets/user_profile_avatar.dart';

class BreederPostDetails extends StatefulWidget {
  const BreederPostDetails({
    super.key,
    required this.post,
    this.compose = false,
  });

  final Map<String, dynamic> post;
  final bool compose;

  static bool hasThread(Map<String, dynamic> post) =>
      post['id']?.toString().trim().isNotEmpty == true &&
      post['status'] != 'draft';

  static bool canWrite(Map<String, dynamic> post) =>
      hasThread(post) && post['can_comment'] == true;

  static Future<void> open(
    BuildContext context,
    Map<String, dynamic> post, {
    bool compose = false,
  }) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => BreederPostDetails(post: post, compose: compose),
        ),
      );

  @override
  State<BreederPostDetails> createState() => _BreederPostDetailsState();
}

class _BreederPostDetailsState extends State<BreederPostDetails> {
  final _commentController = TextEditingController();
  final _focus = FocusNode();
  final _comments =
      BreederPagination<BreederPostComment>((comment) => comment.id);
  final _revision = ApiService.sessionRevision;
  late final _provider = context.read<KlasrumProvider?>();
  String? _editingId;
  String? _commentError;
  String _draft = '';
  bool _submitting = false;

  String get _postId => widget.post['id']?.toString() ?? '';
  bool get _hasThread =>
      _provider != null && BreederPostDetails.hasThread(widget.post);
  bool get _current => mounted && _revision == ApiService.sessionRevision;

  @override
  void initState() {
    super.initState();
    ApiService.sessionChanges.addListener(_onSessionChanged);
    if (_hasThread) _comments.refresh(_fetchComments);
  }

  void _onSessionChanged() {
    _comments.clear();
    _commentController.clear();
    _focus.unfocus();
  }

  @override
  void dispose() {
    ApiService.sessionChanges.removeListener(_onSessionChanged);
    _comments.dispose();
    _commentController.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<BreederPage<BreederPostComment>> _fetchComments(BreederPageKey? key) =>
      _provider!.fetchComments(_postId, continuation: key);

  bool get _canChange =>
      _current &&
      !_submitting &&
      !_comments.isLoading &&
      !_comments.refreshFailed &&
      _provider?.isUpdatingPost(_postId) == false;

  Future<void> _submit() async {
    if (!_canChange) return;
    final body = _commentController.text.trim();
    if (body.isEmpty) return;
    final editingId = _editingId;
    await _changeComment(
      () => _provider!.saveComment(_postId, body, commentId: editingId),
      onSaved: (result) {
        _comments.upsert(result.comment!);
        if (editingId == null) {
          _commentController.clear();
          _focus.unfocus();
        } else {
          _cancelEdit();
        }
      },
    );
  }

  Future<void> _changeComment(
    Future<BreederCommentChange?> Function() request, {
    required void Function(BreederCommentChange) onSaved,
  }) async {
    if (!_canChange) return;
    setState(() {
      _submitting = true;
      _commentError = null;
    });
    try {
      if (!await requireAuth(context) || !_current) return;
      final result = await request();
      if (_current && result != null) onSaved(result);
    } catch (error) {
      if (_current) {
        setState(() {
          _commentError = error is FormatException
              ? error.message
              : 'Unable to update the comment. Please try again.';
        });
      }
    } finally {
      if (_current) setState(() => _submitting = false);
    }
  }

  void _startEdit(BreederPostComment comment) {
    if (!_canChange || !comment.canEdit) return;
    if (_editingId == null) _draft = _commentController.text;
    setState(() => _editingId = comment.id);
    _commentController.text = comment.body;
    _focus.requestFocus();
  }

  void _cancelEdit() {
    setState(() => _editingId = null);
    _commentController.text = _draft;
    _draft = '';
    _focus.unfocus();
  }

  Future<void> _delete(BreederPostComment comment) async {
    if (!_canChange || !comment.canDelete) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete comment?'),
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
    if (confirmed != true || !_current) return;
    await _changeComment(
      () => _provider!.deleteComment(_postId, comment.id),
      onSaved: (result) {
        _comments.remove(result.deletedCommentId!);
        if (_editingId == comment.id) _cancelEdit();
      },
    );
  }

  String _text(List<String> keys, [String fallback = '']) {
    for (final key in keys) {
      final value = widget.post[key]?.toString().trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return fallback;
  }

  String _displayDate(DateTime? value) {
    if (value == null) return '';
    final local = value.toLocal();
    final localizations = MaterialLocalizations.of(context);
    final date = localizations.formatShortDate(local);
    final time = localizations.formatTimeOfDay(TimeOfDay.fromDateTime(local));
    return '$date · $time';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: AppColors.brandPrimary,
        foregroundColor: Colors.white,
        title: const Text('Klasrum Post'),
      ),
      body: ListenableBuilder(
        listenable: _comments,
        builder: (context, _) {
          if (!_current) {
            return const Center(child: Text('Go back and reopen the post.'));
          }
          final changingPost = context.select<KlasrumProvider?, bool>(
            (provider) => provider?.isUpdatingPost(_postId) ?? false,
          );
          final canWrite = _hasThread &&
              (BreederPostDetails.canWrite(widget.post) || _editingId != null);
          final busy = changingPost || _submitting || _comments.isLoading;
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    if (_hasThread && !busy) {
                      await _comments.refresh(_fetchComments);
                    }
                  },
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(child: _buildPost()),
                      if (_hasThread) ...[
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: Text('Comments',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ),
                        if (_comments.items.isEmpty || _comments.refreshFailed)
                          SliverToBoxAdapter(child: _threadStatus()),
                        SliverList.builder(
                          itemCount: _comments.items.length,
                          itemBuilder: (context, index) =>
                              _buildComment(_comments.items[index], !busy),
                        ),
                        if (_comments.hasMore)
                          SliverToBoxAdapter(
                            child: BreederLoadMore(
                              onPressed: busy
                                  ? null
                                  : () => _comments.loadMore(_fetchComments),
                              isLoading: _comments.isLoadingMore,
                              failed: _comments.loadMoreFailed,
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_commentError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    _commentError!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              if (canWrite) _buildComposer(busy || _comments.refreshFailed),
            ],
          );
        },
      ),
    );
  }

  Widget _threadStatus() {
    if (_comments.isRefreshing) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_comments.refreshFailed) {
      return Column(
        children: [
          const Text('Unable to load comments.'),
          TextButton(
            onPressed: () => _comments.refresh(_fetchComments),
            child: const Text('Retry'),
          ),
        ],
      );
    }
    if (_comments.hasMore) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.all(16),
      child: Text('No comments yet.'),
    );
  }

  Widget _buildPost() {
    final post = widget.post;
    final author = post['author'];
    final name = author is Map ? author['name']?.toString().trim() : null;
    final title = _text(['title']);
    final body = _text(['body', 'description', 'details']);
    final posted = DateTime.tryParse(
      _text(['published_at', 'created_at']),
    );
    final images = BreederPostImage.fromPost(post);
    final postedLabel = _text(['postedLabel'], _displayDate(posted));
    final embedded = post['comments'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (images.isNotEmpty) BreederPostGallery(images: images),
        ListTile(
          leading: UserProfileAvatar(
            imageUrl: author is Map ? author['avatar_url']?.toString() : null,
            size: 32,
            backgroundColor: const Color(0xFFE2E4E9),
            iconColor: const Color(0xFF51545B),
            iconSize: 19,
          ),
          title: Text(name?.isNotEmpty == true
              ? name!
              : _text(['authorName', 'author_name', 'name'], 'Klasmeyt')),
          subtitle: postedLabel.isEmpty ? null : Text(postedLabel),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title.isNotEmpty)
                Text(title, style: Theme.of(context).textTheme.titleMedium),
              if (body.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(body),
                ),
              BreederPostReactions(
                post: post,
                fallbackCommentsCount:
                    !_hasThread && embedded is List ? embedded.length : 0,
              ),
              if (!_hasThread && embedded is List)
                for (final comment in embedded)
                  Text((comment is Map
                              ? comment['body'] ??
                                  comment['comment'] ??
                                  comment['content']
                              : comment)
                          ?.toString() ??
                      ''),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildComment(BreederPostComment comment, bool enabled) {
    final name = comment.author['name']?.toString().trim();
    final date = _displayDate(comment.createdAt);
    final hasActions = comment.canEdit || comment.canDelete;
    return ListTile(
      leading: UserProfileAvatar(
        imageUrl: comment.author['avatar_url']?.toString(),
        size: 28,
        backgroundColor: const Color(0xFFE2E4E9),
        iconColor: const Color(0xFF51545B),
        iconSize: 16,
      ),
      title: Text(name?.isNotEmpty == true ? name! : 'Klasmeyt'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(comment.body),
          if (date.isNotEmpty)
            Text(date, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      trailing: hasActions
          ? PopupMenuButton<bool>(
              tooltip: 'Comment actions',
              enabled: enabled,
              onSelected: (edit) {
                if (edit) {
                  _startEdit(comment);
                } else {
                  _delete(comment);
                }
              },
              itemBuilder: (context) => [
                if (comment.canEdit)
                  const PopupMenuItem(value: true, child: Text('Edit comment')),
                if (comment.canDelete)
                  const PopupMenuItem(
                      value: false, child: Text('Delete comment')),
              ],
            )
          : null,
    );
  }

  Widget _buildComposer(bool busy) {
    final editing = _editingId != null;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: [
            if (editing)
              IconButton(
                tooltip: 'Cancel edit',
                onPressed: busy ? null : _cancelEdit,
                icon: const Icon(Icons.close),
              ),
            Expanded(
              child: TextField(
                controller: _commentController,
                focusNode: _focus,
                autofocus: widget.compose,
                readOnly: _submitting,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  hintText: editing ? 'Edit your comment' : 'Write a comment…',
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            IconButton(
              tooltip: editing ? 'Save comment' : 'Send comment',
              onPressed: busy ? null : _submit,
              icon: Icon(editing ? Icons.check : Icons.send),
            ),
          ],
        ),
      ),
    );
  }
}
