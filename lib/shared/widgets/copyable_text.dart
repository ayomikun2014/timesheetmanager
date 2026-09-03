import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_theme.dart';

/// Text paired with a copy button, for values the admin retypes elsewhere
/// (account numbers, amounts). Copying by hand is where transfer mistakes
/// come from, so the exact value is put on the clipboard instead.
///
/// [copyValue] defaults to [text], but can differ where the displayed form
/// isn't the useful one — a salary shows as "₦311,456.66" yet should paste
/// into a bank field as "311456.66".
class CopyableText extends StatelessWidget {
  final String text;
  final String? copyValue;
  final TextStyle? style;

  /// Names the value in the confirmation, e.g. "Account number copied".
  final String label;

  const CopyableText({
    super.key,
    required this.text,
    required this.label,
    this.copyValue,
    this.style,
  });

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await Clipboard.setData(ClipboardData(text: copyValue ?? text));
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('$label copied'),
        duration: const Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
        width: 220,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        const SizedBox(width: 4),
        Tooltip(
          message: 'Copy $label',
          child: InkWell(
            onTap: () => _copy(context),
            borderRadius: BorderRadius.circular(6),
            child: const Padding(
              padding: EdgeInsets.all(3),
              child: Icon(
                Icons.copy_rounded,
                size: 13,
                color: AppTheme.textMuted,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
