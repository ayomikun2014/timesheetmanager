/// Parses the light markup admins write into announcements.
///
/// Deliberately a small, fixed subset rather than full Markdown: headings,
/// bold, italic, bullet lists and numbered lists, with nesting by indentation.
/// That covers how announcements are actually written — a title, some numbered
/// rules, sub-points under them, and emphasis on the parts that matter — while
/// staying dependency-free and predictable.
///
/// Pure Dart with no Flutter imports, so the parsing is unit-testable on its
/// own and the rendering stays a separate concern.
library;

enum MarkupBlockKind { heading, paragraph, bullet, numbered }

/// A run of text sharing one style.
class MarkupSpan {
  final String text;
  final bool bold;
  final bool italic;

  const MarkupSpan(this.text, {this.bold = false, this.italic = false});

  @override
  bool operator ==(Object other) =>
      other is MarkupSpan &&
      other.text == text &&
      other.bold == bold &&
      other.italic == italic;

  @override
  int get hashCode => Object.hash(text, bold, italic);

  @override
  String toString() =>
      'MarkupSpan("$text"${bold ? ', bold' : ''}${italic ? ', italic' : ''})';
}

/// One rendered line-level element.
class MarkupBlock {
  final MarkupBlockKind kind;
  final List<MarkupSpan> spans;

  /// Heading depth (1–3) for [MarkupBlockKind.heading], otherwise the list
  /// nesting depth, where 0 is top level.
  final int level;

  /// The number an ordered item was written with, so a list that restarts or
  /// skips is rendered the way it was typed rather than silently renumbered.
  final int? number;

  const MarkupBlock({
    required this.kind,
    required this.spans,
    this.level = 0,
    this.number,
  });

  /// The block's text with all styling stripped — used for previews.
  String get plainText => spans.map((s) => s.text).join();
}

class MessageMarkup {
  const MessageMarkup._();

  static final _heading = RegExp(r'^(#{1,6})\s+(.*)$');
  static final _bullet = RegExp(r'^(\s*)[-*+]\s+(.*)$');
  static final _numbered = RegExp(r'^(\s*)(\d+)[.)]\s+(.*)$');

  /// Two spaces per level matches how these are typed in practice, and the cap
  /// keeps a deeply indented paste from marching off the side of a phone.
  static int _depthFrom(String indent) {
    final level = indent.replaceAll('\t', '  ').length ~/ 2;
    return level > 3 ? 3 : level;
  }

  /// Splits [source] into renderable blocks.
  ///
  /// Consecutive plain lines join into one paragraph, so text wrapped by the
  /// editor does not become a stack of orphan lines; a blank line starts a new
  /// paragraph.
  static List<MarkupBlock> parse(String source) {
    final blocks = <MarkupBlock>[];
    final paragraph = <String>[];

    void flushParagraph() {
      if (paragraph.isEmpty) return;
      final text = paragraph.join(' ').trim();
      paragraph.clear();
      if (text.isEmpty) return;
      blocks.add(
        MarkupBlock(kind: MarkupBlockKind.paragraph, spans: parseInline(text)),
      );
    }

    for (final rawLine in source.split('\n')) {
      final line = rawLine.trimRight();

      if (line.trim().isEmpty) {
        flushParagraph();
        continue;
      }

      final heading = _heading.firstMatch(line);
      if (heading != null) {
        flushParagraph();
        final hashes = heading.group(1)!.length;
        blocks.add(
          MarkupBlock(
            kind: MarkupBlockKind.heading,
            spans: parseInline(heading.group(2)!.trim()),
            level: hashes > 3 ? 3 : hashes,
          ),
        );
        continue;
      }

      // Checked before bullets: "1." would otherwise fall through as text.
      final numbered = _numbered.firstMatch(line);
      if (numbered != null) {
        flushParagraph();
        blocks.add(
          MarkupBlock(
            kind: MarkupBlockKind.numbered,
            spans: parseInline(numbered.group(3)!.trim()),
            level: _depthFrom(numbered.group(1)!),
            number: int.tryParse(numbered.group(2)!),
          ),
        );
        continue;
      }

      final bullet = _bullet.firstMatch(line);
      if (bullet != null) {
        flushParagraph();
        blocks.add(
          MarkupBlock(
            kind: MarkupBlockKind.bullet,
            spans: parseInline(bullet.group(2)!.trim()),
            level: _depthFrom(bullet.group(1)!),
          ),
        );
        continue;
      }

      paragraph.add(line.trim());
    }

    flushParagraph();
    return blocks;
  }

  static bool _isSpace(String ch) => ch.trim().isEmpty;

  /// Splits one line into styled runs, handling `**bold**` and `*italic*`.
  ///
  /// An unclosed marker is treated as literal text rather than swallowing the
  /// rest of the line — a stray asterisk in an announcement should show up as
  /// an asterisk, not silently restyle everything after it.
  static List<MarkupSpan> parseInline(String text) {
    final spans = <MarkupSpan>[];
    final buffer = StringBuffer();

    void flush() {
      if (buffer.isEmpty) return;
      spans.add(MarkupSpan(buffer.toString()));
      buffer.clear();
    }

    var i = 0;
    while (i < text.length) {
      final isBold = text.startsWith('**', i);
      final isItalic = !isBold && text[i] == '*';

      if (isBold || isItalic) {
        final marker = isBold ? '**' : '*';
        final open = i + marker.length;
        final close = text.indexOf(marker, open);

        // A marker only opens emphasis when it is followed by, and closed
        // directly after, a non-space character. Without that rule an
        // asterisk used as itself — "5 * 3", or a stray "** " — would start
        // emphasis and restyle the text that followed it.
        if (close > open &&
            !_isSpace(text[open]) &&
            !_isSpace(text[close - 1])) {
          flush();
          spans.add(
            MarkupSpan(
              text.substring(open, close),
              bold: isBold,
              italic: isItalic,
            ),
          );
          i = close + marker.length;
          continue;
        }
      }

      buffer.write(text[i]);
      i++;
    }

    flush();
    return spans;
  }
}
