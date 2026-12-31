import 'dart:io';
import 'package:dalafin/core/ui/tokens.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every size and weight comes from the named styles in tokens.dart, so the same
/// kind of text looks the same on every screen.
void main() {
  test('screens use the shared text styles, not their own sizes and weights', () {
    final own = RegExp(r'fontSize:|fontWeight:|letterSpacing:|FontWeight\.|(?<![A-Za-z])TextStyle\(');
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') || path.endsWith('core/ui/tokens.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (own.hasMatch(lines[i])) found.add('$path:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(found, isEmpty, reason: found.join('\n'));
  });

  test('every style sets its own letter spacing', () {
    // Left out, text picks up Android's wide default (0.25 to 0.5) next to our tight headings.
    final styles = {
      'amount': DT.amount, 'display': DT.display, 'hero': DT.hero, 'headline': DT.headline, 'title': DT.title,
      'heading': DT.heading, 'section': DT.section, 'cardNumber': DT.cardNumber, 'button': DT.button,
      'input': DT.input, 'body': DT.body, 'bodyStrong': DT.bodyStrong, 'label': DT.label,
      'caption': DT.caption, 'captionStrong': DT.captionStrong,
    };
    for (final e in styles.entries) {
      expect(e.value.letterSpacing, isNotNull, reason: e.key);
      expect(e.value.letterSpacing, lessThanOrEqualTo(0), reason: e.key);
    }
  });
}
