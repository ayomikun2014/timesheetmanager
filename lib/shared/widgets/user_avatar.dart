import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// A modern gradient avatar that shows a user's initials.
///
/// The gradient is derived deterministically from [name], so the same person
/// always gets the same color. If an [imageUrl] is provided it is shown
/// instead, with the gradient initials used as a graceful fallback.
class UserAvatar extends StatelessWidget {
  final String name;
  final String? imageUrl;
  final double size;
  final double fontSize;
  final bool showRing;
  final Color ringColor;

  const UserAvatar({
    super.key,
    required this.name,
    this.imageUrl,
    this.size = 40,
    this.fontSize = 15,
    this.showRing = false,
    this.ringColor = Colors.white,
  });

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final gradient = AppTheme.avatarGradientFor(name);
    final hasValidImage = imageUrl != null && imageUrl!.trim().isNotEmpty;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: hasValidImage ? null : gradient,
        shape: BoxShape.circle,
        border: showRing ? Border.all(color: ringColor, width: 2) : null,
        boxShadow: AppTheme.softGlow(gradient.colors.last),
        image: hasValidImage
            ? DecorationImage(
                image: NetworkImage(imageUrl!.trim()),
                fit: BoxFit.cover,
                alignment: Alignment.topCenter, // Starts from top of the image
                onError: (exception, stackTrace) {},
              )
            : null,
      ),
      alignment: Alignment.center,
      child: !hasValidImage
          ? Text(
              _initials,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: fontSize,
                letterSpacing: 0.2,
              ),
            )
          : null,
    );
  }
}
