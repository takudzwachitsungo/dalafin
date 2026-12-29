import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/wallets.dart';

AccountWithBalance row(String id, String currency, int balance, {String? walletId, String name = 'EcoCash', String type = 'mobile_money'}) =>
    AccountWithBalance(
      Account(
        id: id,
        name: name,
        accountType: type,
        currency: currency,
        openingBalanceCents: balance,
        createdAt: DateTime(2026, 12, 1),
        walletId: walletId,
      ),
      balance,
    );

void main() {
  test('rows_sharing_wallet_id_become_one_wallet', () {
    final wallets = groupWallets([row('e1', 'USD', 4000, walletId: 'e1'), row('e2', 'ZWG', 35000, walletId: 'e1')]);
    expect(wallets, hasLength(1));
    expect(wallets.single.id, 'e1');
    expect(wallets.single.isDual, isTrue);
    expect(wallets.single.currencies, ['USD', 'ZWG']);
    expect(wallets.single.balanceIn('ZWG')!.balanceCents, 35000);
    expect(wallets.single.balanceIn('ZAR'), isNull);
  });

  test('row_without_wallet_id_stands_alone', () {
    final wallets = groupWallets([row('cash', 'USD', 500, name: 'Cash', type: 'cash'), row('e1', 'USD', 4000)]);
    expect([for (final w in wallets) w.id], ['cash', 'e1']);
    expect(wallets.first.isDual, isFalse);
    expect(wallets.first.name, 'Cash');
    expect(wallets.first.accountType, 'cash');
  });

  test('balances_order_usd_then_zig_then_others', () {
    final w = groupWallets([
      row('a', 'ZAR', 1, walletId: 'w'),
      row('b', 'ZWG', 2, walletId: 'w'),
      row('c', 'USD', 3, walletId: 'w'),
    ]).single;
    expect(w.currencies, ['USD', 'ZWG', 'ZAR']);
  });

  test('wallet_order_follows_first_row', () {
    final wallets = groupWallets([
      row('e1', 'USD', 1, walletId: 'e1'),
      row('cash', 'USD', 1, name: 'Cash'),
      row('e2', 'ZWG', 1, walletId: 'e1'),
    ]);
    expect([for (final w in wallets) w.id], ['e1', 'cash']);
  });

  test('total_in_sums_one_currency', () {
    final rows = [row('a', 'USD', 4000), row('b', 'ZWG', 35000), row('c', 'USD', 2500)];
    expect(totalIn(rows, 'USD'), 6500);
    expect(totalIn(rows, 'ZWG'), 35000);
    expect(totalIn(rows, 'ZAR'), 0);
  });

  test('default_tariff_by_type_and_currency', () {
    expect(defaultTariff('mobile_money', 'USD'), TariffType.ecocashUsd);
    expect(defaultTariff('mobile_money', 'ZWG'), TariffType.ecocashZig);
    expect(defaultTariff('bank', 'USD'), TariffType.imtt2Percent);
    expect(defaultTariff('bank', 'ZWG'), TariffType.imtt2Percent);
    expect(defaultTariff('cash', 'USD'), TariffType.none);
    expect(defaultTariff('cash', 'ZWG'), TariffType.none);
    expect(defaultTariff('investment', 'USD'), TariffType.none);
  });
}
