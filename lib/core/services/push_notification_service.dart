import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../constants/push_config.dart';
import 'abstract_db_service.dart';
import 'browser_notification_stub.dart'
    if (dart.library.js_interop) 'browser_notification_web.dart';
import 'firestore_service.dart';

/// Where push registration currently stands, so the UI can say something
/// truthful instead of silently doing nothing.
enum PushPermissionState {
  /// Not asked yet — the browser will show its prompt on the next attempt.
  notRequested,

  /// Registered; this browser will receive push.
  granted,

  /// The user said no. Only they can undo this, in browser site settings.
  denied,

  /// No service worker, no VAPID key, or a platform without web push.
  unsupported,
}

/// Registers this browser for Firebase Cloud Messaging web push, so an admin
/// is alerted even with the site closed.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  final AbstractDatabaseService _db = FirestoreService();

  StreamSubscription<String>? _refreshSubscription;
  String? _token;
  String? _recipientId;
  PushPermissionState _state = PushPermissionState.notRequested;

  String? get token => _token;
  PushPermissionState get state => _state;

  /// Web push only.
  bool get isSupportedPlatform => kIsWeb && PushConfig.isConfigured;

  /// Registers [recipientId] for push if permission is already granted.
  Future<PushPermissionState> registerIfAlreadyGranted(
    String recipientId,
  ) async {
    if (!isSupportedPlatform) {
      return _state = PushPermissionState.unsupported;
    }

    if (_state == PushPermissionState.granted && _recipientId == recipientId) {
      return _state;
    }

    if (kIsWeb) {
      final perm = BrowserNotificationPermission.current;
      if (perm == 'denied') {
        return _state = PushPermissionState.denied;
      }

      if (perm == 'granted') {
        return _completeRegistration(recipientId);
      }

      return _state = PushPermissionState.notRequested;
    }

    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings()
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              throw TimeoutException('getNotificationSettings timed out');
            },
          );
      switch (settings.authorizationStatus) {
        case AuthorizationStatus.authorized:
        case AuthorizationStatus.provisional:
          return _completeRegistration(recipientId);
        case AuthorizationStatus.denied:
          return _state = PushPermissionState.denied;
        case AuthorizationStatus.notDetermined:
          return _state = PushPermissionState.notRequested;
      }
    } catch (e) {
      debugPrint('Push: could not read permission state — $e');
      return _state = PushPermissionState.notRequested;
    }
  }

  /// Asks the browser for permission, then registers. Must be called from a
  /// user gesture (a button press), which is what browsers expect.
  Future<PushPermissionState> requestAndRegister(String recipientId) async {
    if (!isSupportedPlatform) {
      return _state = PushPermissionState.unsupported;
    }

    if (kIsWeb) {
      try {
        if (BrowserNotificationPermission.current == 'denied') {
          return _state = PushPermissionState.denied;
        }

        if (BrowserNotificationPermission.current == 'granted') {
          return _completeRegistration(recipientId);
        }

        // A generous timeout, not a short one — this is only reachable from
        // a button press, so there is no loop to protect against a slow
        // answer. Edge in particular can take noticeably longer than Chrome
        // to render its own permission prompt (it also has to clear Windows'
        // own notification settings first), and 5 seconds was cutting that
        // off before a real, slower-but-genuine "Allow" ever landed —
        // exactly the "unavailable or timed out" false negative reported on
        // Edge. 30 seconds still guarantees this never hangs forever if the
        // browser truly never answers.
        final String res =
            await () async {
              try {
                return await BrowserNotificationPermission.request();
              } catch (_) {
                return BrowserNotificationPermission.current;
              }
            }().timeout(
              const Duration(seconds: 30),
              onTimeout: () => BrowserNotificationPermission.current,
            );

        debugPrint('Push: requestPermission() = $res');

        if (res == 'granted') {
          return _completeRegistration(recipientId);
        } else if (res == 'denied') {
          return _state = PushPermissionState.denied;
        } else {
          return _state = PushPermissionState.notRequested;
        }
      } catch (e) {
        debugPrint('Push: requestAndRegister error — $e');
        if (BrowserNotificationPermission.current == 'granted') {
          return _completeRegistration(recipientId);
        }
        if (BrowserNotificationPermission.current == 'denied') {
          return _state = PushPermissionState.denied;
        }
      }
    }

    return _state = PushPermissionState.notRequested;
  }

  Future<PushPermissionState> _completeRegistration(String recipientId) async {
    _state = PushPermissionState.granted;

    // Run token fetching asynchronously so UI immediately completes without hanging
    unawaited(() async {
      try {
        String? token;
        try {
          token = await FirebaseMessaging.instance
              .getToken(
                vapidKey: PushConfig.isConfigured ? PushConfig.vapidKey : null,
              )
              .timeout(const Duration(seconds: 10), onTimeout: () => null);
        } catch (e) {
          debugPrint('Push: getToken with vapidKey failed — $e');
        }

        if (token != null && token.isNotEmpty) {
          _token = token;
          _recipientId = recipientId;
          await _db.saveDeviceToken(token: token, recipientId: recipientId);

          await _refreshSubscription?.cancel();
          _refreshSubscription = FirebaseMessaging.instance.onTokenRefresh
              .listen((fresh) async {
                final previous = _token;
                _token = fresh;
                try {
                  await _db.saveDeviceToken(
                    token: fresh,
                    recipientId: recipientId,
                  );
                  if (previous != null && previous != fresh) {
                    await _db.deleteDeviceToken(previous);
                  }
                } catch (e) {
                  debugPrint('Push: token refresh not saved — $e');
                }
              });
        }
      } catch (e) {
        debugPrint('Push: async registration failed — $e');
      }
    }());

    return _state;
  }

  /// Drops this browser's registration on logout, so the next person to sign
  /// in here doesn't inherit the previous user's alerts.
  Future<void> unregister() async {
    await _refreshSubscription?.cancel();
    _refreshSubscription = null;

    final token = _token;
    _token = null;
    _recipientId = null;
    _state = PushPermissionState.notRequested;

    if (token == null) return;
    try {
      await _db.deleteDeviceToken(token);
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Push: unregister failed — $e');
    }
  }

  /// Messages that arrive while the tab is focused. The service worker
  /// deliberately stays quiet in that case — the in-app bell is already live
  /// off Firestore, and a system banner over a page you are looking at is
  /// noise.
  Stream<RemoteMessage> get onForegroundMessage =>
      isSupportedPlatform ? FirebaseMessaging.onMessage : const Stream.empty();

  /// Who this browser is currently registered as, for diagnostics.
  String? get registeredRecipientId => _recipientId;
}
