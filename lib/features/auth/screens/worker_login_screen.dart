import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../admin/models/company_profile_model.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../../shared/widgets/app_background.dart';
import '../../../shared/utils/name_utils.dart';
import '../providers/auth_provider.dart';

class WorkerLoginScreen extends StatefulWidget {
  const WorkerLoginScreen({super.key});

  @override
  State<WorkerLoginScreen> createState() => _WorkerLoginScreenState();
}

class _WorkerLoginScreenState extends State<WorkerLoginScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;

  final AbstractDatabaseService _db = FirestoreService();
  String _companyName = CompanyProfileModel.fallbackName;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final auth = context.read<AuthProvider>();
      if (auth.currentWorker != null) {
        _nameController.text = NameUtils.display(auth.currentWorker!.username);
      }
    });
    _db.getCompanyProfile().then((company) {
      if (mounted) setState(() => _companyName = company.displayName);
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _handleLogin() async {
    final nameInput = _nameController.text.trim();
    final passwordInput = _passwordController.text;

    if (nameInput.isEmpty || passwordInput.isEmpty) {
      await showWebAlert(
        context,
        title: 'Input Required',
        message: 'Please enter both your name and password.',
        type: AlertType.warning,
      );
      return;
    }

    final auth = context.read<AuthProvider>();
    final result = await auth.loginOrRegisterWorker(nameInput, passwordInput);

    if (!mounted) return;

    if (result['worker'] != null) {
      final isNew = result['isNew'] as bool;
      final worker = result['worker'];

      if (isNew) {
        await showWebAlert(
          context,
          title: 'Welcome to $_companyName!',
          message:
              'Your account for "${NameUtils.display(worker.username)}" has been created. Redirecting to your dashboard.',
          type: AlertType.success,
        );
      }

      if (mounted) {
        if (Navigator.canPop(context)) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        } else {
          Navigator.pushReplacementNamed(context, '/worker');
        }
      }
    } else {
      final errorMsg =
          result['error'] as String? ?? 'Login failed. Please try again.';
      await showWebAlert(
        context,
        title: 'Access Denied',
        message: errorMsg,
        type: AlertType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Consumer<AuthProvider>(
          builder: (context, auth, child) {
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Top App Header
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          gradient: AppTheme.primaryGradient,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: AppTheme.softGlow(AppTheme.primary),
                        ),
                        child: const Icon(
                          Icons.access_time_filled_rounded,
                          size: 44,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        _companyName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Sign in with your name and password. New here? Just pick a password to create your account.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 32),

                      // Login Card
                      CustomCard(
                        hoverable: false,
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            CustomTextField(
                              label: 'Your Name',
                              hint: 'e.g. Funsho',
                              controller: _nameController,
                              prefixIcon: const Icon(
                                Icons.person_rounded,
                                color: AppTheme.primary,
                              ),
                            ),
                            const SizedBox(height: 16),

                            CustomTextField(
                              label: 'Password',
                              hint: 'Enter your password',
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              prefixIcon: const Icon(
                                Icons.lock_rounded,
                                color: AppTheme.primary,
                              ),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_off_rounded
                                      : Icons.visibility_rounded,
                                  color: AppTheme.textMuted,
                                  size: 20,
                                ),
                                onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),

                            CustomButton(
                              label: 'Continue to Dashboard',
                              onPressed: _handleLogin,
                              isLoading: auth.isLoading,
                              icon: Icons.arrow_forward_rounded,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Admin Portal Link
                      TextButton.icon(
                        onPressed: () {
                          if (!auth.isInitialized) {
                            Navigator.pushNamed(context, '/admin/setup');
                          } else {
                            Navigator.pushNamed(context, '/admin/login');
                          }
                        },
                        icon: const Icon(
                          Icons.admin_panel_settings_rounded,
                          size: 18,
                        ),
                        label: const Text('Admin Portal Login'),
                        style: TextButton.styleFrom(
                          foregroundColor: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
