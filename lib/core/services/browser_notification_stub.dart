/// Non-web fallback. The browser Notification permission API is a web-only
/// concept — [PushNotificationService] already gates every call behind
/// `kIsWeb`, so these never actually run on other platforms; they exist so
/// the conditional import has something to resolve to when compiling for a
/// non-web target (including the VM used to run tests).
class BrowserNotificationPermission {
  const BrowserNotificationPermission._();

  static String get current => 'unsupported';

  static Future<String> request() async => 'unsupported';
}
