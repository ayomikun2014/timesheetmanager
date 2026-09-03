import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../../shared/widgets/app_background.dart';
import '../providers/auth_provider.dart';

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final TextEditingController _codeController = TextEditingController();

  void _handleLogin() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      await showWebAlert(
        context,
        title: 'Input Required',
        message: 'Please enter your Admin Passcode.',
        type: AlertType.warning,
      );
      return;
    }

    final auth = context.read<AuthProvider>();
    final success = await auth.loginAdmin(code);

    if (!mounted) return;

    if (success) {
      if (Navigator.canPop(context)) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      } else {
        Navigator.pushReplacementNamed(context, '/admin');
      }
    } else {
      await showWebAlert(
        context,
        title: 'Access Denied',
        message:
            auth.errorMessage ?? 'Invalid Admin Passcode. Please try again.',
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
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          gradient: AppTheme.brandGradient,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: AppTheme.softGlow(AppTheme.primary),
                        ),
                        child: const Icon(
                          Icons.shield_rounded,
                          size: 44,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'Admin Portal Login',
                        style: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Enter your secure Admin Code to access dashboard',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 32),

                      CustomCard(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            CustomTextField(
                              label: 'Admin Passcode',
                              hint: 'Enter your passcode',
                              controller: _codeController,
                              obscureText: true,
                              prefixIcon: const Icon(
                                Icons.key_rounded,
                                color: AppTheme.primary,
                              ),
                            ),
                            const SizedBox(height: 24),

                            CustomButton(
                              label: 'Unlock Dashboard',
                              onPressed: _handleLogin,
                              isLoading: auth.isLoading,
                              icon: Icons.lock_open_rounded,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      TextButton.icon(
                        onPressed: () =>
                            Navigator.pushReplacementNamed(context, '/login'),
                        icon: const Icon(Icons.badge_rounded, size: 18),
                        label: const Text('Worker Login Page'),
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
