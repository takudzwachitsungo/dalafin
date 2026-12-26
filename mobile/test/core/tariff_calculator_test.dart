import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';

void expectFee(int amt, TariffType t, int fee) {
  final r = TariffCalculator.calculate(amt, t);
  expect(r.feeCents, fee, reason: '$amt ${t.key}');
  expect(r.totalCents, amt + fee);
}

void main() {
  test('ecocash_usd_tiers', () {
    expectFee(200, TariffType.ecocashUsd, 5);
    expectFee(201, TariffType.ecocashUsd, 12);
    expectFee(1000, TariffType.ecocashUsd, 25);
    expectFee(10000, TariffType.ecocashUsd, 185);
    expectFee(10001, TariffType.ecocashUsd, 200);
    expectFee(20000, TariffType.ecocashUsd, 400);
  });

  test('percent_tariffs_round_half_up', () {
    expectFee(1234, TariffType.imtt2Percent, 25);
    expectFee(1000, TariffType.ecocashZig, 25);
  });

  test('none_and_zero', () {
    expectFee(5000, TariffType.none, 0);
    expect(TariffCalculator.calculate(0, TariffType.ecocashUsd).totalCents, 0);
    expect(TariffCalculator.calculate(0, TariffType.ecocashUsd).feeCents, 0);
  });

  test('regression_total_is_amount_plus_fee', () {
    expect(TariffCalculator.calculate(1000, TariffType.ecocashUsd).totalCents, 1025);
  });

  test('key_round_trip', () {
    for (final t in TariffType.values) {
      expect(TariffType.fromKey(t.key), t);
    }
    expect(TariffType.fromKey('bogus'), TariffType.none);
  });
}
