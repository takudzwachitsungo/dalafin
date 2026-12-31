import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/storage/app_database.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/backup_service.dart';
import 'package:dalafin/data/day_close_service.dart';
import 'package:dalafin/data/loans_repository.dart';
import 'package:dalafin/data/portfolio_repository.dart';
import 'package:dalafin/data/settings_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/loans.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/portfolio.dart';
import '../helpers/test_db.dart';

Loan sample(String id) => Loan(
    id: id, direction: LoanDirection.borrowed, person: 'Rudo', principalCents: 5000, currency: 'USD',
    startDate: DateTime(2026, 1, 2), txnId: 't-$id');

void main() {
  late AppDatabase app;
  setUp(() async => app = await openTestDb());
  tearDown(() async => app.close());

  test('saves_updates_and_deletes_with_payments', () async {
    final repo = LoansRepository(app);
    await repo.save(sample('a'));
    await repo.save(sample('a').copyWith(person: 'Rudo M'));
    await repo.addPayment(LoanPayment(id: 'p2', loanId: 'a', amountCents: 200, date: DateTime(2026, 2, 2)));
    await repo.addPayment(LoanPayment(id: 'p1', loanId: 'a', amountCents: 100, date: DateTime(2026, 1, 3)));
    expect((await repo.list()).single.person, 'Rudo M');
    expect((await repo.payments()).map((p) => p.id), ['p1', 'p2'], reason: 'oldest first');
    await repo.deletePayment('p1');
    expect((await repo.payments()).single.id, 'p2');
    await repo.delete('a');
    expect(await repo.list(), isEmpty);
    expect(await repo.payments(), isEmpty);
  });

  test('loan_money_is_not_spending', () async {
    await AccountRepository(app).create(testAccount('cash', opening: 50000));
    final txns = TransactionRepository(app);
    final day = DateTime(2026, 12, 27, 10);
    await txns.add(testTxn('food', TxnType.expense, 'cash', amount: 500, at: day));
    await txns.add(testTxn('lent', TxnType.expense, 'cash', amount: 10000, at: day, category: 'Loans').copyWith(kind: 'loan'));
    expect(await txns.expenseSpentOn('2026-12-27'), 500);
    expect((await txns.expenseByCategory(DateTime(2026, 12, 1), DateTime(2027, 1, 1))).keys, ['Food & Dining']);
    expect(testTxn('x', TxnType.expense, 'cash').copyWith(kind: 'loan').countsAsSpending, isFalse);
    expect((await AccountRepository(app).listWithBalances()).single.balanceCents, 39500, reason: 'the wallet still goes down');
  });

  test('backup_carries_loans_and_reads_one_made_before_them', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsRepository(await SharedPreferences.getInstance());
    final txns = TransactionRepository(app);
    final backup = BackupService(app, settings, DayCloseService(app, txns, settings, clock: () => DateTime(2026, 12, 31)));
    final repo = LoansRepository(app);
    await repo.save(sample('a'));
    await repo.addPayment(LoanPayment(id: 'p', loanId: 'a', amountCents: 100, date: DateTime(2026, 1, 3)));
    await PortfolioRepository(app).addLot(
        ShareLot(id: 'l', exchange: 'VFEX', symbol: 'KAV', date: DateTime(2026, 11, 1), shares: 400, priceCents: 2, priceE4: 221));
    final json = await backup.exportJson();
    await repo.delete('a');
    await backup.restoreJson(json);
    expect((await repo.list()).single.person, 'Rudo');
    expect((await repo.payments()).single.amountCents, 100);
    expect((await PortfolioRepository(app).lots()).single.priceE4, 221);

    final old = jsonDecode(json) as Map<String, dynamic>;
    final tables = old['tables'] as Map<String, dynamic>;
    tables..remove('loans')..remove('loan_payments');
    ((tables['share_lots'] as List).single as Map).remove('price_e4');
    await backup.restoreJson(jsonEncode(old));
    expect((await PortfolioRepository(app).lots()).single.priceE4, 200, reason: 'from the cents');
    expect((await repo.list()).single.id, 'a', reason: 'an older backup says nothing about loans');
  });
}
