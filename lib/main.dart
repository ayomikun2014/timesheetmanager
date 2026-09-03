import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_preview/device_preview.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'firebase_options.dart';
import 'core/theme/app_theme.dart';
import 'core/routes/app_routes.dart';
import 'shared/widgets/skeleton.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/auth/screens/worker_login_screen.dart';
import 'features/admin/screens/admin_layout.dart';
import 'features/worker/screens/worker_dashboard_screen.dart';
import 'features/worker/providers/job_submission_provider.dart';
import 'features/admin/providers/payroll_provider.dart';
import 'features/payroll/providers/payroll_distribution_provider.dart';
import 'features/schedule/providers/schedule_provider.dart';
import 'features/projects/providers/project_provider.dart';
import 'features/notifications/models/app_notification_model.dart';
import 'features/notifications/providers/notification_provider.dart';
import 'core/services/push_notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Backs every shift's "is it on right now" and "what time does this show
  // as" — both need a real IANA database, not just the device's own offset.
  tz_data.initializeTimeZones();

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // The Firestore web SDK's default transport (WebChannel) can time out
    // under some networks and browser extensions — ad blockers, corporate
    // proxies, antivirus software that buffers streaming connections. When
    // it does, the web plugin has a known bug surfacing that as a raw
    // TypeError ("TimeoutException is not a subtype of JavaScriptObject")
    // instead of a catchable Firestore exception, which is what showed up
    // as "Could Not Save" with that exact message. Auto-detecting
    // long-polling is the documented workaround: Firestore falls back to it
    // only when the streaming transport actually needs it, so this has no
    // effect on a normal connection.
    FirebaseFirestore.instance.settings = const Settings(
      webExperimentalAutoDetectLongPolling: true,
    );
  } catch (e) {
    debugPrint('Firebase initialization notice: $e');
  }

  runApp(
    DevicePreview(
      enabled: !kReleaseMode,
      builder: (context) => const WeeklyJobPayrollApp(),
    ),
  );
}

class WeeklyJobPayrollApp extends StatelessWidget {
  const WeeklyJobPayrollApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => ProjectProvider()),
        ChangeNotifierProvider(create: (_) => JobSubmissionProvider()),
        ChangeNotifierProvider(create: (_) => PayrollProvider()),
        ChangeNotifierProvider(create: (_) => PayrollDistributionProvider()),
        ChangeNotifierProvider(create: (_) => ScheduleProvider()),

        // Follows the session: whoever is signed in gets their own inbox, and
        // logging out clears it rather than leaving the last one on screen.
        ChangeNotifierProxyProvider<AuthProvider, NotificationProvider>(
          create: (_) => NotificationProvider(),
          update: (_, auth, notifications) {
            final provider = notifications ?? NotificationProvider();
            _bindSession(auth, provider);
            return provider;
          },
        ),
      ],
      child: MaterialApp(
        title: 'Time Sheet Manager',
        theme: AppTheme.lightTheme,
        debugShowCheckedModeBanner: false,
        locale: DevicePreview.locale(context),
        builder: DevicePreview.appBuilder,
        home: const AuthWrapper(),
        routes: AppRoutes.routes,
      ),
    );
  }
}

/// Points the notification inbox — and this browser's push registration — at
/// whoever is currently signed in.
///
/// Admins share one inbox ([AppNotificationModel.adminAudience]) but read
/// receipts are per person, hence the separate viewer id; for a worker the two
/// are the same thing.
void _bindSession(AuthProvider auth, NotificationProvider notifications) {
  if (auth.isAdminLoggedIn) {
    notifications.bind(
      recipientId: AppNotificationModel.adminAudience,
      viewerId: 'admin',
    );
    // Silent unless the browser has already been given permission — the
    // prompt itself is behind the button in Settings.
    PushNotificationService.instance.registerIfAlreadyGranted(
      AppNotificationModel.adminAudience,
    );
    return;
  }

  final worker = auth.currentWorker;
  if (worker != null) {
    notifications.bind(recipientId: worker.workerId, viewerId: worker.workerId);
    PushNotificationService.instance.registerIfAlreadyGranted(worker.workerId);
    return;
  }

  notifications.unbind();
}

/// Decides the landing screen from the restored session.
///
/// [AuthProvider] rehydrates any saved session on boot, so a signed-in user
/// goes straight to their panel and only ever sees the login screen again
/// after logging out (or clearing site data). The brief restore window shows
/// a skeleton rather than the login form, so a returning user never sees a
/// login screen flash past.
class AuthWrapper extends StatelessWidget {
  const AuthWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AuthProvider>(
      builder: (context, auth, child) {
        if (auth.isBootstrapping) {
          return const Scaffold(body: AppPageSkeleton());
        }

        if (auth.isAdminLoggedIn) return const AdminLayout();
        if (auth.currentWorker != null) return const WorkerDashboardScreen();

        return const WorkerLoginScreen();
      },
    );
  }
}
