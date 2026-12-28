import 'dart:async';

import 'package:flutter/material.dart';

import '../models/breeder_page.dart';
import '../models/breeder_post_comment.dart';
import '../models/breeder_post_reaction.dart';
import '../services/api_service.dart';
import '../services/breeder_posts_service.dart';
import '../services/klasrum_service.dart';
import 'breeder_pagination.dart';

enum _PostMutation { like, comment }

class KlasrumProvider with ChangeNotifier {
  KlasrumProvider({BreederPostsService? postsService})
      : _postsService = postsService ?? BreederPostsService() {
    ApiService.sessionChanges.addListener(_onPostSessionChanged);
    _feed.addListener(notifyListeners);
  }

  final BreederPostsService _postsService;
  final _feed = BreederPagination<Map<String, dynamic>>(
    (post) => post['id']?.toString(),
  );
  List<Map<String, dynamic>> get posts => _feed.items;
  bool get isPostsLoading => _feed.isRefreshing;
  bool get hasMorePosts => _feed.hasMore;
  bool get isLoadingMorePosts => _feed.isLoadingMore;
  bool get loadMorePostsFailed => _feed.loadMoreFailed;
  String? get postsError => _feed.refreshFailed
      ? 'Unable to load news posts. Please try again.'
      : null;
  final _postReactions = <String, BreederPostReaction>{};
  final _postMutations = <String, _PostMutation>{};
  final _breederFollows = <String, bool>{};
  final _updatingFollows = <String>{};
  bool _hasRequestedPosts = false;
  bool _disposed = false;

  BreederPostReaction? postReaction(String id) => _postReactions[id];
  bool isUpdatingLike(String id) => _postMutations[id] == _PostMutation.like;
  bool isUpdatingPost(String id) => _postMutations.containsKey(id);
  bool? breederFollow(String id) => _breederFollows[id];
  bool isUpdatingFollow(String id) => _updatingFollows.contains(id);

  bool _isCurrent(int revision) =>
      !_disposed && revision == ApiService.sessionRevision;

  void _onPostSessionChanged() {
    _postReactions.clear();
    _postMutations.clear();
    _breederFollows.clear();
    _updatingFollows.clear();
    _feed.clear();
    if (_hasRequestedPosts && !ApiService.sessionChanging) {
      unawaited(fetchPosts());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ApiService.sessionChanges.removeListener(_onPostSessionChanged);
    _feed.dispose();
    super.dispose();
  }

  Future<void> fetchPosts() async {
    if (_disposed || ApiService.sessionChanging) return;
    _hasRequestedPosts = true;
    await _loadFeed(append: false);
  }

  Future<void> loadMorePosts() async {
    if (_disposed || ApiService.sessionChanging) return;
    await _loadFeed(append: true);
  }

  Future<void> _loadFeed({required bool append}) {
    final reactionsAtStart = Map.of(_postReactions);
    Future<BreederPage<Map<String, dynamic>>> fetch(BreederPageKey? key) =>
        _postsService.fetchPosts(continuation: key);
    void applyReactions(List<Map<String, dynamic>> posts) {
      for (final post in posts) {
        final id = post['id']?.toString();
        if (id == null ||
            isUpdatingPost(id) ||
            !identical(reactionsAtStart[id], _postReactions[id])) {
          continue;
        }
        _postReactions[id] = BreederPostReaction.fromPost(post);
      }
    }

    return append
        ? _feed.loadMore(fetch, onPage: applyReactions)
        : _feed.refresh(fetch, onPage: applyReactions);
  }

  Future<void> setPostLiked(String id, {required bool liked}) async {
    if (_postReactions[id]?.isLiked == liked) return;
    await _changePost(id, _PostMutation.like,
        () => _postsService.setPostLiked(id, liked: liked), (result) => result);
  }

  Future<BreederPage<BreederPostComment>> fetchComments(
    String id, {
    BreederPageKey? continuation,
  }) =>
      _postsService.fetchComments(id, continuation: continuation);

  Future<BreederCommentChange?> saveComment(String postId, String body,
          {String? commentId}) =>
      _changePost(
        postId,
        _PostMutation.comment,
        () => commentId == null
            ? _postsService.createComment(postId, body)
            : _postsService.updateComment(postId, commentId, body),
        (result) => result.reaction,
      );

  Future<BreederCommentChange?> deleteComment(
          String postId, String commentId) =>
      _changePost(
        postId,
        _PostMutation.comment,
        () => _postsService.deleteComment(postId, commentId),
        (result) => result.reaction,
      );

  Future<T?> _changePost<T>(
    String id,
    _PostMutation mutation,
    Future<T> Function() request,
    BreederPostReaction Function(T) reactionOf,
  ) async {
    if (_disposed || ApiService.sessionChanging || isUpdatingPost(id)) {
      return null;
    }
    final revision = ApiService.sessionRevision;
    _postMutations[id] = mutation;
    notifyListeners();
    try {
      final result = await request();
      if (!_isCurrent(revision)) return null;
      _postReactions[id] = reactionOf(result);
      return result;
    } finally {
      if (_isCurrent(revision)) {
        _postMutations.remove(id);
        notifyListeners();
      }
    }
  }

  Future<void> setBreederFollowed(String id, {required bool followed}) async {
    if (_disposed ||
        ApiService.sessionChanging ||
        _breederFollows[id] == followed ||
        !_updatingFollows.add(id)) {
      return;
    }
    final revision = ApiService.sessionRevision;
    notifyListeners();
    try {
      final isFollowing =
          await _postsService.setBreederFollowed(id, followed: followed);
      if (_isCurrent(revision)) _breederFollows[id] = isFollowing;
    } finally {
      if (_isCurrent(revision)) {
        _updatingFollows.remove(id);
        notifyListeners();
      }
    }
  }

  final KlasrumService _service = KlasrumService();

  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _contents = [];
  List<Map<String, dynamic>> _featured = [];
  bool _isCategoriesLoading = false;
  bool _isContentsLoading = false;
  bool _isFeaturedLoading = false;
  String? _categoriesError;
  String? _contentsError;
  String? _featuredError;

  List<Map<String, dynamic>> get categories => _categories;
  List<Map<String, dynamic>> get contents => _contents;
  List<Map<String, dynamic>> get featured => _featured;
  Map<String, dynamic>? get featuredContent =>
      _featured.isNotEmpty ? _featured.first : null;
  bool get isCategoriesLoading => _isCategoriesLoading;
  bool get isContentsLoading => _isContentsLoading;
  bool get isFeaturedLoading => _isFeaturedLoading;
  String? get categoriesError => _categoriesError;
  String? get contentsError => _contentsError;
  String? get featuredError => _featuredError;

  Future<void> fetchCategories() async {
    _isCategoriesLoading = true;
    _categoriesError = null;
    notifyListeners();

    try {
      _categories = await _service.fetchCategories();
      _categoriesError = null;
    } catch (e) {
      _categoriesError = e.toString();
      if (_categories.isEmpty) {
        _categories = [];
      }
    } finally {
      _isCategoriesLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchContents({
    dynamic categoryId,
    String? search,
  }) async {
    _isContentsLoading = true;
    _contentsError = null;
    notifyListeners();

    try {
      _contents = await _service.fetchContents(
        categoryId: categoryId,
        search: search,
      );
      _contentsError = null;
    } catch (e) {
      _contentsError = e.toString();
      if (_contents.isEmpty) {
        _contents = [];
      }
    } finally {
      _isContentsLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchFeatured() async {
    _isFeaturedLoading = true;
    _featuredError = null;
    notifyListeners();

    try {
      _featured = await _service.fetchFeatured();
      _featuredError = null;
    } catch (e) {
      _featuredError = e.toString();
      if (_featured.isEmpty) {
        _featured = [];
      }
    } finally {
      _isFeaturedLoading = false;
      notifyListeners();
    }
  }
}
