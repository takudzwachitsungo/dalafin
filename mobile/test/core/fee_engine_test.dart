import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/fees/fee_engine.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart' show TariffType;

FeeRules table(List<Map<String, dynamic>> rules) => FeeRules.fromJson({'version': 1, 'rules': rules});

void main() {
  final rules = FeeRules.fromJson(jsonDecode(File('assets/fees/tariffs.json').readAsStringSync()) as Map<String, dynamic>);

  test('golden_cases_match_server', () {
    final cases = (jsonDecode(File('test/fixtures/fee_cases.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
    expect(cases.length, greaterThanOrEqualTo(12));
    expect(rules.version, 2026122701);
    for (final c in cases) {
      final q = quoteFee(rules, c['amount_cents'] as int, c['provider'] as String, c['kind'] as String, c['currency'] as String);
      expect(
        [q.feeCents, q.taxCents, q.totalCents, q.overLimit, q.ruleFound],
        [c['fee_cents'], c['tax_cents'], c['total_cents'], c['over_limit'], c['rule_found']],
        reason: '$c',
      );
    }
  });

  test('tiers_min_and_cap', () {
    final tiers = table([
      {'provider': 'p', 'kind': 'k', 'currency': '*', 'fee': {'tiers': [[200, 5], [500, 12]], 'percent_bp': 200}}
    ]);
    expect(quoteFee(tiers, 500, 'p', 'k', 'USD').feeCents, 12);
    expect(quoteFee(tiers, 501, 'p', 'k', 'USD').feeCents, 10);
    final min = table([
      {'provider': 'p', 'kind': 'k', 'currency': '*', 'fee': {'percent_bp': 100, 'min_cents': 50}}
    ]);
    expect(quoteFee(min, 1000, 'p', 'k', 'USD').feeCents, 50);
    final cap = table([
      {'provider': 'p', 'kind': 'k', 'currency': '*', 'fee': <String, dynamic>{}, 'tax': {'imtt_bp': 200, 'cap_cents': 100}}
    ]);
    expect(quoteFee(cap, 10000, 'p', 'k', 'USD').taxCents, 100);
  });

  test('rule_limit_is_exposed', () {
    expect(quoteFee(rules, 60000, 'ecocash', 'send', 'USD').limitCents, 50000);
  });

  test('provider_mapping_and_kinds', () {
    expect(providerFor(TariffType.imtt2Percent), 'bank');
    expect(providerFor(TariffType.ecocashUsd), 'ecocash');
    expect(providerFor(TariffType.ecocashZig), 'ecocash');
    expect(providerFor(TariffType.none), 'cash');
    expect(kindsFor('ecocash'), ['merchant', 'send', 'bill', 'cash_out']);
    expect(kindsFor('bank'), ['swipe', 'transfer']);
    expect(kindsFor('nope'), ['cash']);
    expect(kindLabel('cash_out'), 'Cash out');
  });

  test('bad_json_throws', () {
    expect(() => FeeRules.fromJson({'rules': 3}), throwsFormatException);
    expect(() => FeeRules.fromJson({'version': 'x', 'rules': []}), throwsFormatException);
  });
}
