import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/money/money.dart';

void main() {
  test('parse_valid', () {
    expect(parseToCents('12'), 1200);
    expect(parseToCents('12.5'), 1250);
    expect(parseToCents('0.05'), 5);
    expect(parseToCents('7.'), 700);
  });

  test('parse_rejects_junk', () {
    for (final s in ['', '.', 'abc', '1.234', '-3', ' 1', '99999999999999999999', '1234567890123.00']) {
      expect(parseToCents(s), isNull, reason: s);
    }
    expect(parseToCents('0'), 0);
    expect(parseToCents('0.00'), 0);
  });

  test('format', () {
    expect(formatCents(1025), r'$10.25');
    expect(formatCents(-50), r'-$0.50');
    expect(formatCents(0), r'$0.00');
    expect(formatCents(123456), r'$1,234.56');
  });

  test('format_with_currency', () {
    expect(formatMoney(1025, 'USD'), r'$10.25');
    expect(formatMoney(-1025, 'ZWG'), 'ZiG -10.25');
    expect(formatMoney(123456, 'ZWG'), 'ZiG 1,234.56');
  });
}
