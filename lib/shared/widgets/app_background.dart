import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/theme/app_theme.dart';

/// Full-bleed decorative backdrop (soft brand-color gradient blobs on the
/// app's base tint) rendered from a tiny SVG asset for an instant, crisp
/// load. Wrap a [Scaffold] with a transparent `backgroundColor` in this to
/// give it the app's signature background.
class AppBackground extends StatelessWidget {
  final Widget child;

  const AppBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: AppTheme.background),
        Positioned.fill(
          child: SvgPicture.asset(
            'assets/backgrounds/app_background.svg',
            fit: BoxFit.cover,
          ),
        ),
        child,
      ],
    );
  }
}
