import 'package:flutter/material.dart';
import '../services/notification_service.dart';
import '../services/api_service.dart';
import '../models/notificationModel.dart';

/// Provider for managing notifications state with pagination support
class NotificationProvider with ChangeNotifier {
  NotificationProvider({NotificationService? notificationService})
      : _notificationService = notificationService ?? NotificationService();

  final NotificationService _notificationService;
  final Set<Object> _listOwners = {};
  int _pageRequest = 0;
  int _listRevision = 0;
  bool _refreshingList = false;

  void openList(Object owner) => _listOwners.add(owner);
  void closeList(Object owner) {
    if (_listOwners.remove(owner) && _listOwners.isEmpty) _listRevision++;
  }

  List<NotificationModel> _notifications = [];
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _error;
  int _unreadCount = 0;
  int _currentPage = 1;
  int _lastPage = 1;
  int _total = 0;
  bool _hasMorePages = false;

  // Getters
  List<NotificationModel> get notifications => _notifications;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  String? get error => _error;
  int get unreadCount => _unreadCount;
  int get currentPage => _currentPage;
  int get lastPage => _lastPage;
  int get total => _total;
  bool get hasMorePages => _hasMorePages;

  /// Get notifications grouped by read status
  List<NotificationModel> get unreadNotifications =>
      _notifications.where((n) => !n.read).toList();

  List<NotificationModel> get readNotifications =>
      _notifications.where((n) => n.read).toList();

  /// Fetch notifications (first page or refresh)
  Future<void> fetchNotifications({
    String? type,
    String? category,
    bool refresh = false,
  }) =>
      _fetchNotifications(type: type, category: category, refresh: refresh);

  Future<List<NotificationModel>?> refreshOpenList({
    bool includeSnapshot = false,
  }) async {
    if (_listOwners.isNotEmpty) return _fetchNotifications(silent: true);
    if (!includeSnapshot) return null;

    final revision = ApiService.sessionRevision;
    try {
      final result = await _notificationService.fetchNotifications(page: 1);
      final page = result['data'];
      if (revision == ApiService.sessionRevision &&
          result['success'] == true &&
          page is NotificationPaginatedResponse) {
        return page.notifications;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<List<NotificationModel>?> _fetchNotifications({
    String? type,
    String? category,
    bool refresh = false,
    bool silent = false,
  }) async {
    if (silent && _listOwners.isEmpty) return null;
    final revision = ApiService.sessionRevision;
    final request = ++_pageRequest;
    final listRevision = _listRevision;
    bool isCurrent() =>
        revision == ApiService.sessionRevision && request == _pageRequest;
    final wasLoading = _isLoading;
    final wasLoadingMore = _isLoadingMore;
    var updated = false;
    _isLoadingMore = false;
    _refreshingList = true;

    if (!silent) {
      if (refresh) {
        _currentPage = 1;
        _notifications = [];
      }
      _isLoading = true;
      _error = null;
      notifyListeners();
    }

    try {
      final result = await _notificationService.fetchNotifications(
        page: 1,
        type: type,
        category: category,
      );
      if (!isCurrent()) return null;

      if (result['success'] == true && result['data'] != null) {
        final page = result['data'] as NotificationPaginatedResponse;
        if (!silent || listRevision == _listRevision) {
          _notifications = page.notifications;
          _currentPage = page.currentPage;
          _lastPage = page.lastPage;
          _total = page.total;
          _hasMorePages = page.hasMorePages;
          _error = null;
          updated = true;
        }
        return List.of(page.notifications);
      } else if (!silent || (listRevision == _listRevision && wasLoading)) {
        _error = result['message'] ?? 'Failed to fetch notifications';
      }
    } catch (e) {
      if (isCurrent() && (!silent || wasLoading)) _error = e.toString();
    } finally {
      if (isCurrent()) {
        _refreshingList = false;
        _isLoading = false;
        if (updated || !silent || wasLoading || wasLoadingMore) {
          notifyListeners();
        }
      }
    }
    return null;
  }

  /// Load more notifications (pagination)
  Future<void> loadMoreNotifications({
    String? type,
    String? category,
  }) async {
    if (_refreshingList || _isLoadingMore || !_hasMorePages) return;
    final revision = ApiService.sessionRevision;
    final request = _pageRequest;
    bool isCurrent() =>
        revision == ApiService.sessionRevision && request == _pageRequest;

    _isLoadingMore = true;
    notifyListeners();

    try {
      final nextPage = _currentPage + 1;
      final result = await _notificationService.fetchNotifications(
        page: nextPage,
        type: type,
        category: category,
      );

      if (!isCurrent()) return;
      if (result['success'] == true && result['data'] != null) {
        final paginatedResponse =
            result['data'] as NotificationPaginatedResponse;
        _notifications.addAll(paginatedResponse.notifications);
        _currentPage = paginatedResponse.currentPage;
        _lastPage = paginatedResponse.lastPage;
        _total = paginatedResponse.total;
        _hasMorePages = paginatedResponse.hasMorePages;
      }
    } catch (e) {
      debugPrint('Error loading more notifications: $e');
    } finally {
      if (isCurrent()) {
        _isLoadingMore = false;
        notifyListeners();
      }
    }
  }

  /// Fetch unread count from API
  Future<int?> fetchUnreadCount() async {
    final revision = ApiService.sessionRevision;
    try {
      final result = await _notificationService.getUnreadCount();
      if (revision == ApiService.sessionRevision && result['success'] == true) {
        _unreadCount = result['data'] as int? ?? 0;
        notifyListeners();
        return _unreadCount;
      }
    } catch (e) {
      debugPrint('Error fetching notification unread count');
    }
    return null;
  }

  /// Mark a single notification as read
  Future<bool> markAsRead(int notificationId) async {
    final revision = ApiService.sessionRevision;
    try {
      final result = await _notificationService.markAsRead(notificationId);
      if (revision != ApiService.sessionRevision) return false;

      if (result['success'] == true) {
        // Update local state
        final index = _notifications.indexWhere((n) => n.id == notificationId);
        if (index != -1) {
          final previous = _notifications[index];
          _notifications[index] = previous.copyWith(
            read: true,
            readAt: DateTime.now().toUtc(),
          );
          if (!previous.read && _unreadCount > 0) _unreadCount--;
          notifyListeners();
        }
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error marking notification as read: $e');
      return false;
    }
  }

  /// Mark all notifications as read
  Future<bool> markAllAsRead() async {
    final revision = ApiService.sessionRevision;
    try {
      final result = await _notificationService.markAllAsRead();
      if (revision != ApiService.sessionRevision) return false;

      if (result['success'] == true) {
        // Update local state
        _notifications = _notifications.map((n) {
          return n.copyWith(read: true, readAt: DateTime.now().toUtc());
        }).toList();
        _unreadCount = 0;
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error marking all notifications as read: $e');
      return false;
    }
  }

  /// Delete a single notification
  Future<bool> deleteNotification(int notificationId) async {
    final revision = ApiService.sessionRevision;
    final pageRequest = _pageRequest;
    final deletedIndex = _notifications.indexWhere((n) => n.id == notificationId);
    if (deletedIndex == -1) return false;
    final deletedNotification = _notifications[deletedIndex];

    // Optimistic update
    _notifications.removeWhere((n) => n.id == notificationId);
    _total = _total > 0 ? _total - 1 : 0;
    if (!deletedNotification.read) {
      _unreadCount = _unreadCount > 0 ? _unreadCount - 1 : 0;
    }
    notifyListeners();

    try {
      final result =
          await _notificationService.deleteNotification(notificationId);
      if (revision != ApiService.sessionRevision) return false;

      if (result['success'] != true) {
        if (pageRequest != _pageRequest) return false;
        // Rollback on failure
        _notifications.insert(
          deletedIndex.clamp(0, _notifications.length),
          deletedNotification,
        );
        _total += 1;
        if (!deletedNotification.read) {
          _unreadCount += 1;
        }
        notifyListeners();
        return false;
      }
      return true;
    } catch (e) {
      if (revision != ApiService.sessionRevision || pageRequest != _pageRequest) {
        return false;
      }
      // Rollback on error
      _notifications.insert(
          deletedIndex.clamp(0, _notifications.length),
          deletedNotification,
        );
      _total += 1;
      if (!deletedNotification.read) {
        _unreadCount += 1;
      }
      notifyListeners();
      debugPrint('Error deleting notification: $e');
      return false;
    }
  }

  /// Clear all read notifications
  Future<bool> clearReadNotifications() async {
    final revision = ApiService.sessionRevision;
    final pageRequest = _pageRequest;
    // Store for potential rollback
    final readNotifications = _notifications.where((n) => n.read).toList();

    // Optimistic update
    _notifications.removeWhere((n) => n.read);
    _total = _notifications.length;
    notifyListeners();

    try {
      final result = await _notificationService.clearReadNotifications();
      if (revision != ApiService.sessionRevision) return false;

      if (result['success'] != true) {
        if (pageRequest != _pageRequest) return false;
        // Rollback on failure
        _notifications.addAll(readNotifications);
        _notifications.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        _total = _notifications.length;
        notifyListeners();
        return false;
      }
      return true;
    } catch (e) {
      if (revision != ApiService.sessionRevision || pageRequest != _pageRequest) {
        return false;
      }
      // Rollback on error
      _notifications.addAll(readNotifications);
      _notifications.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _total = _notifications.length;
      notifyListeners();
      debugPrint('Error clearing read notifications: $e');
      return false;
    }
  }

  /// Clear all cached notifications
  void clearCache() {
    _pageRequest++;
    _refreshingList = false;
    _isLoading = false;
    _isLoadingMore = false;
    _notifications = [];
    _currentPage = 1;
    _lastPage = 1;
    _total = 0;
    _hasMorePages = false;
    _unreadCount = 0;
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _pageRequest++;
    _listOwners.clear();
    super.dispose();
  }

  /// Get notification by ID
  NotificationModel? getNotificationById(int id) {
    try {
      return _notifications.firstWhere((n) => n.id == id);
    } catch (e) {
      return null;
    }
  }

  /// Filter notifications by type
  List<NotificationModel> getNotificationsByType(String type) {
    return _notifications.where((n) => n.type == type).toList();
  }

  /// Filter notifications by category
  List<NotificationModel> getNotificationsByCategory(String category) {
    return _notifications.where((n) => n.category == category).toList();
  }
}
