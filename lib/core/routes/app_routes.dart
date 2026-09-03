import 'package:flutter/material.dart';
import '../../features/auth/screens/worker_login_screen.dart';
import '../../features/auth/screens/admin_login_screen.dart';
import '../../features/auth/screens/admin_setup_screen.dart';
import '../../features/worker/screens/worker_dashboard_screen.dart';
import '../../features/admin/screens/admin_layout.dart';

class AppRoutes {
  static Map<String, WidgetBuilder> get routes {
    return {
      '/login': (context) => const WorkerLoginScreen(),
      '/worker': (context) => const WorkerDashboardScreen(),
      '/admin/setup': (context) => const AdminSetupScreen(),
      '/admin/login': (context) => const AdminLoginScreen(),
      '/admin': (context) => const AdminLayout(),
    };
  }
}
