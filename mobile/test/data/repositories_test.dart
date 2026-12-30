import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/storage/app_database.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/quick_spend_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/data/wishlist_repository.dart';
import 'package:dalafin/data/settings_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/quick_spend.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import '../helpers/test_db.dart';

void main() {
  late AppDatabase app;
  late AccountRepository accounts;
  late TransactionRepository txns;

  setUp(() async {
    app = await openTestDb();
    accounts = AccountRepository(app);
    txns = TransactionRepository(app);
    await accounts.create(testAccount('A', opening: 10000));
    await accounts.create(testAccount('B'));
  });
  tearDown(() => app.close());

  Future<int> balanceOf(String id) async =>
      (await accounts.listWithBalances()).firstWhere((a) => a.account.id == id).balanceCents;

  test('balance_reflects_all_types', () async {
    await txns.add(testTxn('e', TxnType.expense, 'A', amount: 1000, fee: 25));
    await txns.add(testTxn('i', TxnType.income, 'A', amount: 5000));
    await txns.add(testTxn('t', TxnType.transfer, 'A', to: 'B', amount: 2000, fee: 40));
    expect(await balanceOf('A'), 11935);
    expect(await balanceOf('B'), 2000);
  });

  test('wallet_without_transactions_listed', () async {
    final list = await accounts.listWithBalances();
    expect(list.map((a) => a.account.id), containsAll(['A', 'B']));
    expect(await balanceOf('A'), 10000);
  });

  test('edit_and_delete_change_balance', () async {
    final e = testTxn('e', TxnType.expense, 'A', amount: 1000, fee: 25);
    await txns.add(e);
    expect(await balanceOf('A'), 8975);
    await txns.update(e.copyWith(amountCents: 500));
    expect(await balanceOf('A'), 9475);
    await txns.delete('e');
    expect(await balanceOf('A'), 10000);
    expect(await txns.byId('e'), isNull);
  });

  test('fixed_bill_spend_does_not_count_against_the_day', () async {
    final at = DateTime(2026, 11, 10, 9);
    await txns.add(testTxn('bill', TxnType.expense, 'A', amount: 579, category: 'Entertainment', at: at).copyWith(fixed: true));
    await txns.add(testTxn('kombi', TxnType.expense, 'A', amount: 100, category: 'Transport', at: at));
    expect(await txns.expenseSpentOn('2026-11-10'), 100, reason: 'the plan already took the bill off');
    final from = DateTime(2026, 11), to = DateTime(2026, 12);
    expect(await txns.expenseByCategory(from, to), {'Entertainment': 579, 'Transport': 100});
    expect(await txns.expenseByCategory(from, to, bills: false), {'Transport': 100});
    expect((await txns.byId('bill'))!.countsAsSpending, isFalse);
    expect(await balanceOf('A'), 9321, reason: 'it still leaves the wallet');
  });

  test('quick_spends_keep_their_order', () async {
    final repo = QuickSpendRepository(app);
    QuickSpend q(String id, int position) =>
        QuickSpend(id: id, label: id, amountCents: 100, category: 'Transport', accountId: 'A', position: position);
    await repo.create(q('lunch', 1));
    await repo.create(q('bread', 2));
    await repo.create(q('kombi', 0));
    expect((await repo.list()).map((q) => q.id), ['kombi', 'lunch', 'bread']);
    await repo.update(q('lunch', 1).copyWith(amountCents: 350));
    await repo.delete('kombi');
    expect((await repo.list()).map((q) => (q.id, q.amountCents)), [('lunch', 350), ('bread', 100)]);
  });

  test('negative_balance_allowed', () async {
    await txns.add(testTxn('e', TxnType.expense, 'B', amount: 300));
    expect(await balanceOf('B'), -300);
  });

  test('archived_wallet_hidden', () async {
    await accounts.archive('B');
    final ids = (await accounts.listWithBalances()).map((a) => a.account.id);
    expect(ids, isNot(contains('B')));
  });

  test('spent_on_counts_only_expenses_with_fees', () async {
    await txns.add(testTxn('e1', TxnType.expense, 'A', amount: 1000, fee: 25, at: DateTime(2026, 12, 13, 9)));
    await txns.add(testTxn('e2', TxnType.expense, 'A', amount: 200, at: DateTime(2026, 12, 13, 23, 59)));
    await txns.add(testTxn('e3', TxnType.expense, 'A', amount: 999, at: DateTime(2026, 12, 14, 0, 0)));
    await txns.add(testTxn('i', TxnType.income, 'A', amount: 5000, at: DateTime(2026, 12, 13, 9)));
    await txns.add(testTxn('t', TxnType.transfer, 'A', to: 'B', amount: 100, fee: 5, at: DateTime(2026, 12, 13, 9)));
    expect(await txns.expenseSpentOn('2026-12-13'), 1225);
  });

  test('zig_expenses_not_in_usd_spend', () async {
    await accounts.create(testAccount('Z').copyWith(currency: 'ZWG'));
    await txns.add(testTxn('u', TxnType.expense, 'A', amount: 1000, at: DateTime(2026, 12, 13, 9)));
    await txns.add(testTxn('z', TxnType.expense, 'Z', amount: 50000, at: DateTime(2026, 12, 13, 9)));
    expect(await txns.expenseSpentOn('2026-12-13'), 1000);
    expect(await txns.expenseByCategory(DateTime(2026, 12, 1), DateTime(2027, 1, 1)), {'Food & Dining': 1000});
  });

  test('in_range_and_by_category', () async {
    await txns.add(testTxn('e1', TxnType.expense, 'A', amount: 1000, fee: 25, at: DateTime(2026, 12, 1)));
    await txns.add(testTxn('e2', TxnType.expense, 'A', amount: 300, category: 'Transport', at: DateTime(2026, 12, 2)));
    await txns.add(testTxn('e3', TxnType.expense, 'A', amount: 700, at: DateTime(2026, 11, 30)));
    final dec = await txns.inRange(DateTime(2026, 12, 1), DateTime(2027, 1, 1));
    expect(dec.map((t) => t.id), ['e2', 'e1'], reason: 'newest first');
    expect(await txns.expenseByCategory(DateTime(2026, 12, 1), DateTime(2027, 1, 1)),
        {'Food & Dining': 1025, 'Transport': 300});
  });

  test('wishlist_add_list_set_status', () async {
    final wl = WishlistRepository(app);
    await wl.add(WishlistItem(id: 'w', name: 'Headphones', priceCents: 6500, cooldownDays: 30, addedAt: DateTime(2026, 12, 1)));
    await wl.setStatus('w', 'let_go', DateTime(2026, 12, 5));
    final items = await wl.list();
    expect(items.single.status, 'let_go');
    expect(items.single.resolvedAt, DateTime(2026, 12, 5));
  });

  test('settings_round_trip', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = SettingsRepository(await SharedPreferences.getInstance());
    expect(repo.load().onboarded, isFalse);
    final s = BudgetSettings(
        monthlyIncomeCents: 60000, fixedExpensesCents: 15000, savingsTargetCents: 5000, onboarded: true, startDate: DateTime(2026, 12, 13));
    await repo.save(s);
    final back = repo.load();
    expect(back.monthlyIncomeCents, 60000);
    expect(back.fixedExpensesCents, 15000);
    expect(back.savingsTargetCents, 5000);
    expect(back.onboarded, isTrue);
    expect(back.startDate, DateTime(2026, 12, 13));
  });

  test('category_limits_set_and_clear', () async {
    await txns.setCategoryLimit('Shopping', 8000);
    await txns.setCategoryLimit('Food & Dining', 18000);
    expect(await txns.getCategoryLimits(), {'Shopping': 8000, 'Food & Dining': 18000});
    await txns.setCategoryLimit('Shopping', 9000);
    await txns.setCategoryLimit('Food & Dining', 0);
    expect(await txns.getCategoryLimits(), {'Shopping': 9000});
  });

  group('wallets', () {
    final now = DateTime(2026, 12, 29, 9);

    test('create_wallet_with_two_currencies_groups_them', () async {
      final rows = await accounts.createWallet(
          name: 'EcoCash', accountType: 'mobile_money', openingByCurrency: {'ZWG': 35000, 'USD': 4000}, now: now);
      expect([for (final r in rows) r.currency], ['USD', 'ZWG']);
      expect([for (final r in rows) r.tariff], [TariffType.ecocashUsd, TariffType.ecocashZig]);
      expect(rows[0].walletId, rows[0].id);
      expect(rows[1].walletId, rows[0].id);
      expect(await balanceOf(rows[0].id), 4000);
      expect(await balanceOf(rows[1].id), 35000);
      expect(rows[1].createdAt.isAfter(rows[0].createdAt), isTrue);
    });

    test('create_wallet_with_one_currency_has_no_wallet_id', () async {
      final rows = await accounts.createWallet(name: 'Cash', accountType: 'cash', openingByCurrency: {'USD': 2500}, now: now);
      expect(rows.single.walletId, isNull);
      expect(rows.single.tariff, TariffType.none);
    });

    test('set_balance_now_keeps_transactions', () async {
      await accounts.create(testAccount('C', opening: 1000));
      await txns.add(testTxn('e', TxnType.expense, 'C', amount: 300));
      await txns.add(testTxn('i', TxnType.income, 'C', amount: 200));
      expect(await balanceOf('C'), 900);
      await accounts.setBalanceNow('C', 2500);
      expect(await balanceOf('C'), 2500);
      final c = (await accounts.listWithBalances()).firstWhere((a) => a.account.id == 'C').account;
      expect(c.openingBalanceCents, 2600);
      final kept = await txns.inRange(DateTime(2026, 1, 1), DateTime(2027, 1, 1));
      expect({for (final t in kept) t.id: t.amountCents}, {'e': 300, 'i': 200});
    });

    test('add_balance_to_old_wallet_groups_both', () async {
      final old = testAccount('eco', type: 'mobile_money');
      await accounts.create(old);
      final zig = await accounts.addBalance(old, currency: 'ZWG', openingCents: 10000, now: now);
      final rows = await accounts.listWithBalances();
      expect(rows.firstWhere((a) => a.account.id == 'eco').account.walletId, 'eco');
      expect(zig.walletId, 'eco');
      expect(zig.tariff, TariffType.ecocashZig);
      expect(zig.name, 'eco');
      expect(await balanceOf(zig.id), 10000);
    });

    test('rename_wallet_renames_every_balance', () async {
      final rows = await accounts.createWallet(
          name: 'EcoCash', accountType: 'mobile_money', openingByCurrency: {'USD': 0, 'ZWG': 0}, now: now);
      await accounts.renameWallet(rows.first.walletId!, 'My EcoCash');
      final names = {for (final a in await accounts.listWithBalances()) a.account.id: a.account.name};
      expect(names[rows[0].id], 'My EcoCash');
      expect(names[rows[1].id], 'My EcoCash');
      expect(names['A'], 'A');
    });
  });
}
