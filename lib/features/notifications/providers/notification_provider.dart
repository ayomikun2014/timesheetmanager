import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../models/app_notification_model.dart';

/// Backs the notification bell for whoever is signed in.
///
/// One provider serves both roles: the admin panel binds it to the shared
/// [AppNotificationModel.adminAudience] inbox, a worker binds it to their own
/// id. [bind] is what switches between them, so a logout followed by a
/// different login never leaves the previous inbox on screen.
class NotificationProvider extends ChangeNotifier {
  final AbstractDatabaseService _db;

  NotificationProvider({AbstractDatabaseService? db})
    : _db = db ?? FirestoreService();

  StreamSubscription<List<AppNotificationModel>>? _subscription;

  /// Whose inbox is being streamed — a worker id, or the admin audience.
  String? _recipientId;

  /// Who is looking at it. Differs from [_recipientId] for admins, because the
  /// admin inbox is shared but read receipts are per person.
  String _viewerId = '';

  List<AppNotificationModel> _items = const [];
  bool _isLoading = false;
  String? _error;

  List<AppNotificationModel> get items => _items;
  bool get isLoading => _isLoading;
  String? get error => _error;
  String? get recipientId => _recipientId;
  String get viewerId => _viewerId;

  int get unreadCount => _items.where((n) => !n.isReadBy(_viewerId)).length;
  bool get hasUnread => unreadCount > 0;

  /// Points the provider at one inbox. Safe to call on every rebuild — it
  /// no-ops unless the target actually changed, so it can be driven straight
  /// from a proxy provider without resubscribing on every auth notification.
  void bind({required String? recipientId, required String viewerId}) {
    if (_recipientId == recipientId && _viewerId == viewerId) return;

    _subscription?.cancel();
    _subscription = null;
    _recipientId = recipientId;
    _viewerId = viewerId;
    _items = const [];
    _error = null;

    if (recipientId == null || recipientId.isEmpty) {
      _isLoading = false;
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();

    _subscription = _db
        .streamNotifications(recipientId)
        .listen(
          (list) {
            _items = list;
            _isLoading = false;
            _error = null;
            notifyListeners();
          },
          onError: (Object e) {
            // A failing inbox must not take the panel down with it; the bell
            // just shows empty and the reason is available for the panel.
            _items = const [];
            _isLoading = false;
            _error = e.toString();
            notifyListeners();
          },
        );
  }

  /// Clears the current binding, e.g. on logout.
  void unbind() => bind(recipientId: null, viewerId: '');

  Future<void> markRead(AppNotificationModel notification) async {
    if (_viewerId.isEmpty || notification.isReadBy(_viewerId)) return;
    try {
      await _db.markNotificationRead(notification.notificationId, _viewerId);
    } catch (_) {
      // The stream is the source of truth; a failed receipt just means the
      // item stays unread, which is the safe direction to fail in.
    }
  }

  Future<void> markAllRead() async {
    final target = _recipientId;
    if (target == null || target.isEmpty || _viewerId.isEmpty) return;
    if (!hasUnread) return;
    try {
      await _db.markAllNotificationsRead(target, _viewerId);
    } catch (_) {
      // Same reasoning as markRead.
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
