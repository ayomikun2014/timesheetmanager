class AppConstants {
  static const String appName = 'Weekly Job & Payroll Manager';
  static const String appVersion = '2.0.0';

  // SharedPreferences Keys
  static const String keyWorkerCode = 'saved_worker_code';
  static const String keyUsername = 'saved_username';
  static const String keyIsAdmin = 'is_admin_logged_in';

  // Default accounts / clients. Editable by the admin from Settings.
  static const List<String> defaultAccounts = ['Mary', 'Lumi', 'Tolu', 'John'];

  // Default projects. Editable by the admin from Settings.
  static const List<String> defaultProjects = ['Project Hedgehog'];
}
