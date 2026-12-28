import 'package:flutter/foundation.dart';

import '../models/breeder_page.dart';

class BreederPagination<T> extends ChangeNotifier {
  BreederPagination(this._idOf);

  final String? Function(T) _idOf;
  List<T> _items = [];
  BreederPageKey? _next;
  final _loadedKeys = <BreederPageKey>{};
  int _request = 0;
  bool isRefreshing = false;
  bool isLoadingMore = false;
  bool refreshFailed = false;
  bool loadMoreFailed = false;

  List<T> get items => _items;
  bool get hasMore => _next != null;
  bool get isLoading => isRefreshing || isLoadingMore;

  Future<void> refresh(
    Future<BreederPage<T>> Function(BreederPageKey?) fetch, {
    void Function(List<T>)? onPage,
  }) async {
    if (isRefreshing) return;
    await _load(fetch, append: false, onPage: onPage);
  }

  Future<void> loadMore(
    Future<BreederPage<T>> Function(BreederPageKey?) fetch, {
    void Function(List<T>)? onPage,
  }) async {
    if (isLoading || !hasMore) return;
    await _load(fetch, append: true, onPage: onPage);
  }

  Future<void> _load(
    Future<BreederPage<T>> Function(BreederPageKey?) fetch, {
    required bool append,
    void Function(List<T>)? onPage,
  }) async {
    final request = ++_request;
    final key = append ? _next : null;
    isLoadingMore = append;
    isRefreshing = !append;
    if (!append) refreshFailed = false;
    loadMoreFailed = false;
    notifyListeners();
    try {
      final page = await fetch(key);
      if (request != _request) return;
      if (!append) _loadedKeys.clear();
      if (key != null) _loadedKeys.add(key);
      final items = append ? [..._items] : <T>[];
      final ids = items.map(_idOf).whereType<String>().toSet();
      final added = <T>[];
      for (final item in page.items) {
        final id = _idOf(item);
        if (id == null || ids.add(id)) added.add(item);
      }
      onPage?.call(added);
      _items = [...items, ...added];
      _next = _loadedKeys.contains(page.next) ? null : page.next;
    } catch (_) {
      if (request != _request) return;
      if (append) {
        loadMoreFailed = true;
      } else {
        refreshFailed = true;
      }
    } finally {
      if (request == _request) {
        isRefreshing = false;
        isLoadingMore = false;
        notifyListeners();
      }
    }
  }

  void upsert(T item) {
    final index = _items.indexWhere((row) => _idOf(row) == _idOf(item));
    if (index < 0) {
      _items = [..._items, item];
    } else {
      _items = [..._items]..[index] = item;
    }
    notifyListeners();
  }

  void remove(String id) {
    _items = _items.where((row) => _idOf(row) != id).toList();
    notifyListeners();
  }

  void clear() {
    _request++;
    _items = [];
    _next = null;
    _loadedKeys.clear();
    isRefreshing = false;
    isLoadingMore = false;
    refreshFailed = false;
    loadMoreFailed = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _request++;
    super.dispose();
  }
}
