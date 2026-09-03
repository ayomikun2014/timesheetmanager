import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../utils/message_markup.dart';

/// Renders an admin-written announcement with its formatting applied.
///
/// Announcements are typed with headings, numbered rules and sub-points; drawn
/// into a single [Text] they arrive as one unbroken wall with the markers
/// showing as literal characters. This lays them out so they can actually be
/// read and followed.
class FormattedMessage extends StatelessWidget {
  final String content;

  /// Base colour for body text. Headings sit a shade darker.
  final Color color;
  final double fontSize;

  const FormattedMessage({
    super.key,
    required this.content,
    this.color = AppTheme.textSecondary,
    this.fontSize = 13.5,
  });

  @override
  Widget build(BuildContext context) {
    final blocks = MessageMarkup.parse(content);

    if (blocks.isEmpty) {
      return Text(
        content,
        style: TextStyle(fontSize: fontSize, color: color, height: 1.55),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < blocks.length; i++)
          Padding(
            padding: EdgeInsets.only(top: _spacingBefore(blocks, i)),
            child: _block(blocks[i]),
          ),
      ],
    );
  }

  /// Headings need air above them, but not when they open the message.
  double _spacingBefore(List<MarkupBlock> blocks, int index) {
    if (index == 0) return 0;
    final block = blocks[index];
    final previous = blocks[index - 1];

    if (block.kind == MarkupBlockKind.heading) return 16;
    if (previous.kind == MarkupBlockKind.heading) return 8;

    final bothListItems =
        _isListItem(block.kind) && _isListItem(previous.kind);
    return bothListItems ? 7 : 10;
  }

  static bool _isListItem(MarkupBlockKind kind) =>
      kind == MarkupBlockKind.bullet || kind == MarkupBlockKind.numbered;

  Widget _block(MarkupBlock block) {
    switch (block.kind) {
      case MarkupBlockKind.heading:
        return _RichLine(
          spans: block.spans,
          style: TextStyle(
            fontSize: switch (block.level) {
              1 => fontSize + 3.5,
              2 => fontSize + 1.5,
              _ => fontSize + 0.5,
            },
            fontWeight: block.level == 1 ? FontWeight.w800 : FontWeight.w700,
            color: AppTheme.textPrimary,
            height: 1.35,
            letterSpacing: -0.2,
          ),
        );

      case MarkupBlockKind.paragraph:
        return _RichLine(
          spans: block.spans,
          style: TextStyle(fontSize: fontSize, color: color, height: 1.55),
        );

      case MarkupBlockKind.bullet:
      case MarkupBlockKind.numbered:
        final isNumbered = block.kind == MarkupBlockKind.numbered;
        final marker = isNumbered ? '${block.number ?? 1}.' : '•';

        return Padding(
          padding: EdgeInsets.only(left: block.level * 16.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Fixed width so the text of every item in a list starts on the
              // same column, however wide the marker is.
              SizedBox(
                width: isNumbered ? 24 : 16,
                child: Text(
                  marker,
                  style: TextStyle(
                    fontSize: fontSize,
                    height: 1.55,
                    fontWeight: isNumbered ? FontWeight.w700 : FontWeight.w400,
                    color: isNumbered ? AppTheme.primary : AppTheme.textMuted,
                  ),
                ),
              ),
              Expanded(
                child: _RichLine(
                  spans: block.spans,
                  style: TextStyle(
                    fontSize: fontSize,
                    color: color,
                    height: 1.55,
                  ),
                ),
              ),
            ],
          ),
        );
    }
  }
}

class _RichLine extends StatelessWidget {
  final List<MarkupSpan> spans;
  final TextStyle style;

  const _RichLine({required this.spans, required this.style});

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: style,
        children: [
          for (final span in spans)
            TextSpan(
              text: span.text,
              style: TextStyle(
                fontWeight: span.bold ? FontWeight.w800 : null,
                fontStyle: span.italic ? FontStyle.italic : null,
                // Bold inside body text is doing real work in these notices
                // (deadlines, prohibitions), so it also gets a darker colour.
                color: span.bold ? AppTheme.textPrimary : null,
              ),
            ),
        ],
      ),
    );
  }
}
