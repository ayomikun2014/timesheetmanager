import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// Thin wrapper around the browser's `Notification` permission API — kept
/// separate from [PushNotificationService] so `dart:js_interop`/`package:web`
/// stay behind a conditional import instead of dragging every non-web build
/// (including the VM test runner) down with them.
class BrowserNotificationPermission {
  const BrowserNotificationPermission._();

  static String get current => web.Notification.permission;

  static Future<String> request() async {
    final promise = web.Notification.requestPermission();
    final jsStr = await promise.toDart;
    return jsStr.toDart;
  }
}
