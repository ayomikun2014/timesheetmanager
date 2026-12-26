import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/shared/utils/message_markup.dart';

/// The announcement that prompted this, verbatim — the parser has to hold up
/// against what an admin actually types, not a tidied-up sample.
const _realAnnouncement = '''
# Important Information

Please follow these guidelines at all times:

1. Log in only to the account assigned to you and only during your scheduled shift.

2. If you will be unavailable for your shift, notify the team at least **2 hours in advance**.

3. Once you pick an approved task on Handshake (HAI):

   * Start the **HAI timer immediately**.
   * **Do not click "Submit" on MultiMango (MM)** yet.
   * Go to MultiMango and begin working on the task.

4. The time recorded on **MultiMango (MM)** must match the time recorded on **Handshake (HAI)**.
''';

void main() {
  group('MessageMarkup.parseInline', () {
    test('splits bold out of surrounding text', () {
      final spans = MessageMarkup.parseInline(
        'notify the team at least **2 hours in advance**.',
      );

      expect(spans, [
        const MarkupSpan('notify the team at least '),
        const MarkupSpan('2 hours in advance', bold: true),
        const MarkupSpan('.'),
      ]);
    });

    test('handles bold at the very start of a line', () {
      final spans = MessageMarkup.parseInline('**Do not click "Submit"** yet.');

      expect(
        spans.first,
        const MarkupSpan('Do not click "Submit"', bold: true),
      );
      expect(spans.last, const MarkupSpan(' yet.'));
    });

    test('reads single asterisks as italic', () {
      final spans = MessageMarkup.parseInline('this is *emphasised* text');

      expect(spans[1], const MarkupSpan('emphasised', italic: true));
    });

    test('handles several bold runs on one line', () {
      final spans = MessageMarkup.parseInline(
        'time on **MultiMango (MM)** must match **Handshake (HAI)**.',
      );

      expect(spans.where((s) => s.bold).map((s) => s.text), [
        'MultiMango (MM)',
        'Handshake (HAI)',
      ]);
    });

    test('an unclosed marker stays literal instead of eating the line', () {
      final spans = MessageMarkup.parseInline('a lone ** marker and *text');

      expect(spans.single.bold, isFalse);
      expect(spans.single.text, 'a lone ** marker and *text');
    });

    test('an asterisk used as itself is not emphasis', () {
      // "5 * 3" and a dangling "**" both appear in real notices.
      for (final line in ['5 * 3 = 15', 'see ** below', 'a * b * c']) {
        final spans = MessageMarkup.parseInline(line);
        expect(
          spans.every((s) => !s.bold && !s.italic),
          isTrue,
          reason: 'no emphasis should be opened in: $line',
        );
        expect(spans.map((s) => s.text).join(), line);
      }
    });

    test('plain text produces one span', () {
      final spans = MessageMarkup.parseInline('nothing special here');
      expect(spans, [const MarkupSpan('nothing special here')]);
    });
  });

  group('MessageMarkup.parse', () {
    test('reads headings and their depth', () {
      final blocks = MessageMarkup.parse('# Title\n## Subtitle\n### Minor');

      expect(blocks.map((b) => b.kind), everyElement(MarkupBlockKind.heading));
      expect(blocks.map((b) => b.level), [1, 2, 3]);
      expect(blocks.first.plainText, 'Title');
    });

    test('keeps the numbers that were typed rather than renumbering', () {
      final blocks = MessageMarkup.parse('3. third\n4. fourth\n9. ninth');

      expect(blocks.map((b) => b.number), [3, 4, 9]);
      expect(blocks.map((b) => b.kind), everyElement(MarkupBlockKind.numbered));
    });

    test('indented bullets nest under their parent', () {
      final blocks = MessageMarkup.parse(
        '1. parent\n   * child\n   * child two',
      );

      expect(blocks[0].kind, MarkupBlockKind.numbered);
      expect(blocks[0].level, 0);
      expect(blocks[1].kind, MarkupBlockKind.bullet);
      expect(blocks[1].level, greaterThan(0));
      expect(blocks[2].level, blocks[1].level);
    });

    test('a bold run at line start is not mistaken for a bullet', () {
      final blocks = MessageMarkup.parse('**Do not** do this');

      expect(blocks.single.kind, MarkupBlockKind.paragraph);
      expect(blocks.single.spans.first.bold, isTrue);
    });

    test('wrapped lines join into one paragraph', () {
      final blocks = MessageMarkup.parse('one line\ncontinues here');

      expect(blocks.single.kind, MarkupBlockKind.paragraph);
      expect(blocks.single.plainText, 'one line continues here');
    });

    test('a blank line starts a new paragraph', () {
      final blocks = MessageMarkup.parse('first para\n\nsecond para');

      expect(blocks.length, 2);
      expect(blocks[0].plainText, 'first para');
      expect(blocks[1].plainText, 'second para');
    });

    test('empty content produces no blocks', () {
      expect(MessageMarkup.parse(''), isEmpty);
      expect(MessageMarkup.parse('   \n\n  '), isEmpty);
    });

    test('both list markers are recognised', () {
      final blocks = MessageMarkup.parse('- dash\n* star\n+ plus');
      expect(blocks.map((b) => b.kind), everyElement(MarkupBlockKind.bullet));
    });

    test('both ordered markers are recognised', () {
      final blocks = MessageMarkup.parse('1. dot\n2) paren');
      expect(blocks.map((b) => b.kind), everyElement(MarkupBlockKind.numbered));
      expect(blocks.map((b) => b.number), [1, 2]);
    });
  });

  group('the real announcement', () {
    final blocks = MessageMarkup.parse(_realAnnouncement);

    test('opens with the heading, not a literal hash', () {
      expect(blocks.first.kind, MarkupBlockKind.heading);
      expect(blocks.first.plainText, 'Important Information');
    });

    test('finds all four numbered rules', () {
      final numbered = blocks
          .where((b) => b.kind == MarkupBlockKind.numbered)
          .toList();

      expect(numbered.length, 4);
      expect(numbered.map((b) => b.number), [1, 2, 3, 4]);
    });

    test('finds the three sub-points, nested', () {
      final bullets = blocks
          .where((b) => b.kind == MarkupBlockKind.bullet)
          .toList();

      expect(bullets.length, 3);
      expect(bullets.every((b) => b.level > 0), isTrue);
    });

    test('no markup characters survive into the rendered text', () {
      for (final block in blocks) {
        expect(
          block.plainText,
          isNot(contains('**')),
          reason: 'bold markers must be consumed, not displayed',
        );
        expect(block.plainText, isNot(startsWith('#')));
      }
    });

    test('the emphasised phrases are actually bold', () {
      final bolded = blocks
          .expand((b) => b.spans)
          .where((s) => s.bold)
          .map((s) => s.text)
          .toList();

      expect(bolded, contains('2 hours in advance'));
      expect(bolded, contains('HAI timer immediately'));
      expect(bolded, contains('MultiMango (MM)'));
    });

    test('every line of the source survives somewhere', () {
      // Guards against a parsing branch silently dropping content — the worst
      // possible failure for a compliance notice.
      final rendered = blocks.map((b) => b.plainText).join(' ');
      for (final phrase in [
        'Please follow these guidelines at all times',
        'Log in only to the account assigned to you',
        'Go to MultiMango and begin working on the task',
        'must match the time recorded on',
      ]) {
        expect(rendered, contains(phrase));
      }
    });
  });
}
