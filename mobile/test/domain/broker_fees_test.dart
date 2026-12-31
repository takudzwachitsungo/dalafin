import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/broker_fees.dart';

void main() {
  final json = jsonDecode(File('assets/fees/tariffs.json').readAsStringSync()) as Map<String, dynamic>;
  final fees = ShareFees.fromJson(json['shares']);

  test('published_totals', () {
    expect(fees.ppm('ZSE', buying: true), 16976, reason: '1.6976% to buy on the ZSE');
    expect(fees.ppm('ZSE', buying: false), 24476);
    expect(fees.ppm('VFEX', buying: true), 12830);
    expect(fees.ppm('VFEX', buying: false), 10330);
  });

  test('fee_on_a_trade', () {
    expect(fees.feeCents('ZSE', buying: true, amountCents: 100000), 1698);
    expect(fees.feeCents('VFEX', buying: false, amountCents: 5000), 52);
    expect(fees.feeCents('VFEX', buying: true, amountCents: 0), 0);
    expect(fees.feeCents('LSE', buying: true, amountCents: 100000), 0, reason: 'no rates known');
  });

  test('brokers_listed', () {
    expect(fees.brokers, contains('IH Securities'));
    expect(fees.brokers.toSet().length, fees.brokers.length);
  });

  test('a_table_without_share_fees_still_loads', () {
    for (final bad in [null, 'x', {'rates': 5}, {'brokers': 3, 'rates': {'ZSE': {'buy': [['a']]}}}]) {
      expect(ShareFees.fromJson(bad).ppm('ZSE', buying: true), 0);
    }
  });

  test('percent_text', () {
    expect(percentPpm(16976), '1.70%');
    expect(percentPpm(12830), '1.28%');
  });
}
