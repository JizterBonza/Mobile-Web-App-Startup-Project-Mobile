import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/messageModel.dart';
import '../services/message_service.dart';
import '../services/api_service.dart';

/// Shared state for customer conversations and the open thread.
class MessageProvider with ChangeNotifier {
  MessageProvider({MessageService? messageService})
      : _service = messageService ?? MessageService();

  final MessageService _service;

  List<ConversationModel> _conversations = [];
  ConversationThread? _thread;
  Object? _threadOwner;
  int _threadRequest = 0;
  final _realtimeConversation = ValueNotifier<String?>(null);

  ConversationThread? get _activeThread => _thread;
  set _activeThread(ConversationThread? thread) {
    _thread = thread;
    _realtimeConversation.value =
        _threadOwner == null ? null : thread?.conversation.id?.toString();
  }

  ValueListenable<String?> get realtimeConversation => _realtimeConversation;
  bool _isLoading = false;
  bool _isSending = false;
  String? _error;
  int _unreadCount = 0;
  List<ConversationModel> get conversations => _conversations;
  ConversationThread? get activeThread => _activeThread;
  bool get isLoading => _isLoading;
  bool get isSending => _isSending;
  String? get error => _error;
  int get unreadCount => _unreadCount;

  void openThread(Object owner) {
    if (identical(_threadOwner, owner)) return;
    _threadOwner = owner;
    clearActiveThread(notify: false);
  }

  void closeThread(Object owner) {
    if (!identical(_threadOwner, owner)) return;
    _threadOwner = null;
    clearActiveThread(notify: false);
  }

  @override
  void dispose() {
    _threadRequest++;
    _realtimeConversation.dispose();
    super.dispose();
  }

  Future<bool> fetchConversations({bool silent = false}) async {
    final revision = ApiService.sessionRevision;
    if (!silent) {
      _isLoading = true;
      _error = null;
      notifyListeners();
    }

    try {
      final result = await _service.fetchConversations();
      if (revision != ApiService.sessionRevision) return false;

      if (result['success'] == true && result['data'] != null) {
        final payload = result['data'] as ConversationListResponse;
        final conversations = payload.conversations.map((item) {
          ConversationModel? previous;
          for (final existing in _conversations) {
            if (existing.id?.toString() == item.id?.toString()) {
              previous = existing;
              break;
            }
          }
          if (previous == null) return item;
          if (item.farmId != null || item.shopId != null) {
            return item.copyWith(
                avatarUrl: item.avatarUrl ?? previous.avatarUrl);
          }
          if (previous.farmId == null) {
            return item.copyWith(
                avatarUrl: item.avatarUrl ?? previous.avatarUrl);
          }
          return item.copyWith(
            farmId: previous.farmId,
            shopName:
                item.shopName.isNotEmpty ? item.shopName : previous.shopName,
            avatarUrl: item.avatarUrl ?? previous.avatarUrl,
          );
        }).toList();
        final unchanged = silent &&
            payload.unreadCount == _unreadCount &&
            _sameConversationList(conversations, _conversations);
        _conversations = conversations;
        _unreadCount = payload.unreadCount;
        _error = null;

        if (!silent) {
          _isLoading = false;
          notifyListeners();
        } else if (!unchanged) {
          notifyListeners();
        }

        return true;
      }

      _error = result['message'] ?? 'Failed to fetch conversations';

      if (!silent) {
        _isLoading = false;
        notifyListeners();
      }

      return false;
    } catch (e) {
      if (revision != ApiService.sessionRevision) return false;
      _error = e.toString();

      if (!silent) {
        _isLoading = false;
        notifyListeners();
      }

      return false;
    }
  }

  Future<bool> fetchUnreadCount() async {
    final revision = ApiService.sessionRevision;
    try {
      final result = await _service.fetchUnreadCount();
      if (revision != ApiService.sessionRevision) return false;

      if (result['success'] == true && result['data'] != null) {
        final next = result['data'] as int;

        if (_unreadCount != next) {
          _unreadCount = next;
          notifyListeners();
        }

        return true;
      }

      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> loadConversation(dynamic conversationId) async {
    final revision = ApiService.sessionRevision;
    final request = ++_threadRequest;
    bool isCurrent() =>
        revision == ApiService.sessionRevision && request == _threadRequest;
    _isLoading = true;
    _isSending = false;
    _error = null;
    notifyListeners();

    try {
      final result = await _service.fetchConversation(conversationId);
      if (!isCurrent()) return false;

      if (result['success'] == true && result['data'] != null) {
        // Use the thread returned by the API without carrying over
        // shop details from the previously opened conversation.
        _activeThread = result['data'] as ConversationThread;
        _error = null;

        _markConversationRead(_activeThread!.conversation.id);
        _syncConversationPreview(_activeThread!);

        return true;
      }

      _error = result['message'] ?? 'Failed to load conversation';
      return false;
    } catch (e) {
      if (!isCurrent()) return false;
      _error = e.toString();
      return false;
    } finally {
      if (isCurrent()) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Starts or resumes a conversation with the selected shop.
  Future<bool> startOrResumeConversation({
    required dynamic shopId,
    String? body,
    List<File> attachments = const [],
    dynamic itemId,
  }) async {
    final revision = ApiService.sessionRevision;
    final request = ++_threadRequest;
    bool isCurrent() =>
        revision == ApiService.sessionRevision && request == _threadRequest;
    final requestedShopId = shopId.toString().trim();

    if (requestedShopId.isEmpty || requestedShopId == '0') {
      _error = 'Invalid shop ID.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    _isSending = false;
    _error = null;

    // Prevent stale shop details from the previous conversation.
    _activeThread = null;
    notifyListeners();

    try {
      final result = await _service.startConversation(
        shopId: shopId,
        body: body,
        attachments: attachments,
        itemId: itemId,
      );
      if (!isCurrent()) return false;

      if (result['success'] == true && result['data'] != null) {
        final incoming = result['data'] as ConversationThread;

        // This model exposes shop details through incoming.shop.
        final returnedShopId = incoming.shop?.id;

        if (returnedShopId != null &&
            returnedShopId.toString().trim() != requestedShopId) {
          _error = 'The conversation does not match the selected shop.';
        } else {
          _activeThread = incoming;
          _error = null;

          _markConversationRead(_activeThread!.conversation.id);
          _syncConversationPreview(
            _activeThread!,
            bumpTimestamp: itemId != null,
          );

          return true;
        }
      }

      // Look for an existing conversation for this exact shop only.
      await fetchConversations(silent: true);
      if (!isCurrent()) return false;

      ConversationModel? existing;

      for (final conversation in _conversations) {
        if (conversation.shopId?.toString().trim() == requestedShopId) {
          existing = conversation;
          break;
        }
      }

      if (existing?.id != null) {
        return loadConversation(existing!.id);
      }

      _activeThread = null;
      _error ??= result['message'] ?? 'Failed to start conversation';
      return false;
    } catch (e) {
      if (!isCurrent()) return false;
      _activeThread = null;
      _error = e.toString();
      return false;
    } finally {
      if (isCurrent()) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> startOrResumeFarmConversation({
    required dynamic farmId,
    String? farmName,
    String? body,
    List<File> attachments = const [],
    dynamic itemId,
  }) async {
    final revision = ApiService.sessionRevision;
    final request = ++_threadRequest;
    bool isCurrent() =>
        revision == ApiService.sessionRevision && request == _threadRequest;
    _isLoading = true;
    _isSending = false;
    _error = null;
    notifyListeners();

    try {
      final result = await _service.startFarmConversation(
        farmId,
        body: body,
        attachments: attachments,
        itemId: itemId,
      );
      if (!isCurrent()) return false;
      if (result['success'] != true || result['data'] is! ConversationThread) {
        _error = result['message'] ?? 'Failed to start farm conversation';
        return false;
      }
      var thread = result['data'] as ConversationThread;
      if (thread.conversation.id == null) {
        _error = 'Farm conversation has no ID';
        return false;
      }
      if (thread.farm == null &&
          farmName != null &&
          farmName.trim().isNotEmpty) {
        thread = thread.copyWith(
          farm: MessageShopInfo(id: farmId, shopName: farmName.trim()),
        );
      }
      _activeThread = _mergeThread(thread);
      _markConversationRead(_activeThread!.conversation.id);
      _syncConversationPreview(
        _activeThread!,
        bumpTimestamp: itemId != null ||
            (body?.trim().isNotEmpty ?? false) ||
            attachments.isNotEmpty,
      );
      return true;
    } catch (e) {
      if (!isCurrent()) return false;
      _error = e.toString();
      return false;
    } finally {
      if (isCurrent()) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> sendMessage({
    required dynamic conversationId,
    String? body,
    List<File> attachments = const [],
    dynamic itemId,
  }) async {
    final revision = ApiService.sessionRevision;
    final request = ++_threadRequest;
    bool isCurrent() =>
        revision == ApiService.sessionRevision && request == _threadRequest;
    _isSending = true;
    _error = null;
    notifyListeners();

    try {
      final result = await _service.sendMessage(
        conversationId: conversationId,
        body: body,
        attachments: attachments,
        itemId: itemId,
      );
      if (!isCurrent()) return false;

      if (result['success'] == true && result['data'] != null) {
        final incoming = result['data'] as ConversationThread;
        _activeThread = _mergeThread(incoming);
        _error = null;

        _syncConversationPreview(
          _activeThread!,
          bumpTimestamp: true,
        );

        return true;
      }

      _error = result['message'] ?? 'Failed to send message';
      return false;
    } catch (e) {
      if (!isCurrent()) return false;
      _error = e.toString();
      return false;
    } finally {
      if (isCurrent()) {
        _isSending = false;
        notifyListeners();
      }
    }
  }

  Future<bool> sendProductMessage({
    required dynamic shopId,
    dynamic conversationId,
    required dynamic itemId,
  }) async {
    if (conversationId != null) {
      return sendMessage(
        conversationId: conversationId,
        itemId: itemId,
      );
    }

    return startOrResumeConversation(
      shopId: shopId,
      itemId: itemId,
    );
  }

  Future<bool> refreshActiveThread() =>
      _refreshActiveThread(updatePreview: true);

  Future<bool> refreshRealtimeThread(String conversationId) async {
    if (_realtimeConversation.value != conversationId) return false;
    return _refreshActiveThread();
  }

  Future<bool> _refreshActiveThread({bool updatePreview = false}) async {
    final original = _activeThread;
    final id = original?.conversation.id?.toString();
    if (id == null) return false;
    final revision = ApiService.sessionRevision;
    final request = _threadRequest;

    try {
      final result = await _service.fetchConversation(id);
      if (revision != ApiService.sessionRevision ||
          request != _threadRequest ||
          !identical(original, _activeThread) ||
          result['success'] != true ||
          result['data'] is! ConversationThread) {
        return false;
      }
      final incoming = result['data'] as ConversationThread;
      if (incoming.conversation.id?.toString() != id) return false;

      final ids = <String>{};
      _activeThread = _mergeThread(incoming.copyWith(
        messages: [
          for (final message in incoming.messages)
            if (message.isDate ||
                message.id == null ||
                ids.add(message.id.toString()))
              message,
        ],
      ));
      _error = null;
      if (updatePreview) _syncConversationPreview(_activeThread!);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void clearActiveThread({bool notify = true}) {
    _threadRequest++;
    _isLoading = false;
    _isSending = false;
    _activeThread = null;
    if (notify) notifyListeners();
  }

  void clear() {
    _threadOwner = null;
    clearActiveThread(notify: false);
    _conversations = [];
    _unreadCount = 0;
    _error = null;
    notifyListeners();
  }

  void _markConversationRead(dynamic id) {
    if (id == null) return;

    final index = _conversations.indexWhere(
      (item) => item.id?.toString() == id.toString(),
    );

    if (index < 0) return;

    final current = _conversations[index];
    if (!current.unread) return;

    _conversations[index] = current.copyWith(
      unread: false,
      unreadCount: 0,
    );

    if (_unreadCount > 0) {
      _unreadCount -= 1;
    }
  }

  ConversationThread _mergeThread(ConversationThread incoming) {
    final previous = _activeThread;
    if (previous == null ||
        previous.conversation.id?.toString() !=
            incoming.conversation.id?.toString()) return incoming;
    if (incoming.shop != null || incoming.farm != null) return incoming;
    return incoming.copyWith(
      shop: previous.shop,
      farm: previous.farm,
    );
  }

  bool _sameConversationList(
    List<ConversationModel> incoming,
    List<ConversationModel> current,
  ) {
    if (incoming.length != current.length) return false;

    for (var i = 0; i < incoming.length; i++) {
      final a = incoming[i];
      final b = current[i];

      if (a.id?.toString() != b.id?.toString()) return false;
      if (a.shopName != b.shopName || a.farmId != b.farmId) return false;
      if (a.avatarUrl != b.avatarUrl) return false;
      if (a.lastMessage != b.lastMessage) return false;
      if (a.unread != b.unread) return false;
      if (a.unreadCount != b.unreadCount) return false;
      if (a.lastMessageSide != b.lastMessageSide) return false;
      if (a.lastMessageAt != b.lastMessageAt) return false;
    }

    return true;
  }

  void _syncConversationPreview(
    ConversationThread thread, {
    bool bumpTimestamp = false,
  }) {
    final id = thread.conversation.id;
    if (id == null) return;

    ConversationModel? existing;

    for (final item in _conversations) {
      if (item.id?.toString() == id.toString()) {
        existing = item;
        break;
      }
    }

    String lastMessage = existing?.lastMessage ?? '';
    String? lastMessageSide = existing?.lastMessageSide;

    for (final message in thread.messages.reversed) {
      if (message.isDate) continue;

      if (message.displayText.isEmpty &&
          message.attachments.isEmpty &&
          !message.isProduct) {
        continue;
      }

      final preview = message.previewText;

      if (preview.isNotEmpty) {
        lastMessage = preview;
      }

      if (message.side.isNotEmpty) {
        lastMessageSide = message.side;
      }

      break;
    }

    if (bumpTimestamp) {
      lastMessageSide = 'outgoing';
    }

    _upsertConversation(
      ConversationModel(
        id: id,
        shopId: thread.shop?.id ?? existing?.shopId,
        farmId: thread.farm?.id ?? existing?.farmId,
        shopName: thread.displayName.isNotEmpty
            ? thread.displayName
            : (existing?.shopName ?? ''),
        avatarUrl: thread.avatarUrl ?? existing?.avatarUrl,
        lastMessage: lastMessage,
        lastMessageAt: bumpTimestamp
            ? DateTime.now().toUtc()
            : (existing?.lastMessageAt ?? DateTime.now().toUtc()),
        unread: false,
        unreadCount: 0,
        lastMessageSide: lastMessageSide,
      ),
    );
  }

  void _upsertConversation(ConversationModel conversation) {
    _conversations.removeWhere(
      (item) => item.id?.toString() == conversation.id?.toString(),
    );

    _conversations.insert(0, conversation);
  }
}
