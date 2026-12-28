import 'package:flutter/widgets.dart';

import 'api_service.dart';

final riderOrdersRouteObserver = RouteObserver<PageRoute<dynamic>>();

/// Tracks the visible rider orders screen for the session's Reverb client.
class RiderOrdersRealtime {
  RiderOrdersRealtime({VoidCallback? onListenerChanged})
      : _onListenerChanged = onListenerChanged;

  final VoidCallback? _onListenerChanged;
  VoidCallback? _onChanged;
  int? _sessionRevision;

  VoidCallback? get listener =>
      _sessionRevision == ApiService.sessionRevision ? _onChanged : null;

  VoidCallback watch(VoidCallback onChanged) {
    _onChanged = onChanged;
    _sessionRevision = ApiService.sessionRevision;
    _onListenerChanged?.call();
    return () {
      if (!identical(_onChanged, onChanged)) return;
      _onChanged = null;
      _sessionRevision = null;
      _onListenerChanged?.call();
    };
  }
}
