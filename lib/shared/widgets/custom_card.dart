import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// A modern surface card with a soft shadow, hairline border and an optional
/// hover-lift interaction. Used as the base container across the app.
class CustomCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Gradient? gradient;
  final VoidCallback? onTap;
  final BorderSide? border;
  final bool hoverable;

  const CustomCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.backgroundColor,
    this.gradient,
    this.onTap,
    this.border,
    this.hoverable = true,
  });

  @override
  State<CustomCard> createState() => _CustomCardState();
}

class _CustomCardState extends State<CustomCard> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onTap != null;
    final lifted = widget.hoverable && _hovering && interactive;

    return MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        transform: lifted
            ? Matrix4.translationValues(0, -3, 0)
            : Matrix4.identity(),
        decoration: BoxDecoration(
          color: widget.gradient == null
              ? (widget.backgroundColor ?? AppTheme.surface)
              : null,
          gradient: widget.gradient,
          borderRadius: BorderRadius.circular(AppTheme.cardRadius),
          border: Border.fromBorderSide(
            widget.border ??
                const BorderSide(color: AppTheme.cardBorder, width: 1),
          ),
          boxShadow: lifted ? AppTheme.hoverShadow : AppTheme.cardShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );
  }
}
