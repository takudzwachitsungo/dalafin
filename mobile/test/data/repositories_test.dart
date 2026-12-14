import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/storage/app_database.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/data/wishlist_repository.dart';
import 'package:dalafin/data/settings_repository.dart';
import 'package:dalafin/domain/models.dart';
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
}
