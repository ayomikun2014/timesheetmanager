/// Web Push configuration.
class PushConfig {
  /// The VAPID **public** key from Firebase Console → Project settings →
  /// Cloud Messaging → Web Push certificates.
  ///
  /// This is a public key by design: it ships to the browser so it can be
  /// checked against the signature on each push. Only the matching private
  /// key — which stays inside Firebase — can actually send anything, so
  /// having this in the bundle grants nobody the ability to push to users.
  ///
  /// Overridable at build time for a different Firebase project:
  ///   flutter build web --dart-define=FCM_VAPID_KEY=...
  static const String vapidKey = String.fromEnvironment(
    'FCM_VAPID_KEY',
    defaultValue:
        'BJbIizFhpRC_Nx4TpSohPFij6pAqt9QSs-wEZR4Rjc5FXKCmiPWSx77kJ8CQMwmfZaiPzggJdhaATbTqIWDsZjE',
  );

  static bool get isConfigured => vapidKey.trim().length > 20;
}
