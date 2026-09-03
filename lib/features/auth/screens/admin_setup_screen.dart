import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/app_background.dart';
import '../../admin/models/company_profile_model.dart';
import '../providers/auth_provider.dart';

class AdminSetupScreen extends StatefulWidget {
  const AdminSetupScreen({super.key});

  @override
  State<AdminSetupScreen> createState() => _AdminSetupScreenState();
}

class _AdminSetupScreenState extends State<AdminSetupScreen> {
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  final TextEditingController _companyController = TextEditingController(
    text: CompanyProfileModel.fallbackName,
  );

  void _handleSetup() async {
    final code = _codeController.text.trim();
    final confirm = _confirmController.text.trim();
    final company = _companyController.text.trim();

    if (code.isEmpty || confirm.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill in both code fields.')),
      );
      return;
    }

    if (code != confirm) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Admin Codes do not match!')),
      );
      return;
    }

    if (code.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Admin Code should be at least 4 characters.'),
        ),
      );
      return;
    }

    final auth = context.read<AuthProvider>();
    final success = await auth.initializeAdminCode(code, companyName: company);

    if (success && mounted) {
      if (Navigator.canPop(context)) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      } else {
        Navigator.pushReplacementNamed(context, '/admin');
      }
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
                  constraints: const BoxConstraints(maxWidth: 440),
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
                          Icons.admin_panel_settings_rounded,
                          size: 44,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'First Time Admin Setup',
                        style: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Create an Admin Code to secure your dashboard. This can only be configured once.',
                        textAlign: TextAlign.center,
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
                            if (auth.errorMessage != null) ...[
                              Text(
                                auth.errorMessage!,
                                style: const TextStyle(
                                  color: AppTheme.danger,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],

                            CustomTextField(
                              label: 'Company Name',
                              hint: 'e.g. Acme Corp',
                              controller: _companyController,
                              prefixIcon: const Icon(
                                Icons.business_rounded,
                                color: AppTheme.primary,
                              ),
                            ),
                            const SizedBox(height: 16),

                            CustomTextField(
                              label: 'Create Admin Code',
                              hint: 'Enter passcode (e.g. 123456)',
                              controller: _codeController,
                              obscureText: true,
                              prefixIcon: const Icon(
                                Icons.lock_rounded,
                                color: AppTheme.primary,
                              ),
                            ),
                            const SizedBox(height: 16),

                            CustomTextField(
                              label: 'Confirm Admin Code',
                              hint: 'Re-enter passcode',
                              controller: _confirmController,
                              obscureText: true,
                              prefixIcon: const Icon(
                                Icons.lock_outline_rounded,
                                color: AppTheme.primary,
                              ),
                            ),
                            const SizedBox(height: 24),

                            CustomButton(
                              label: 'Save Admin Code & Lock System',
                              onPressed: _handleSetup,
                              isLoading: auth.isLoading,
                              icon: Icons.shield_rounded,
                            ),
                          ],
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
