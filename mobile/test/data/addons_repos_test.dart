import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/storage/app_database.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/portfolio_repository.dart';
import 'package:dalafin/data/rounds_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/portfolio.dart';
import 'package:dalafin/domain/rounds.dart';
import '../helpers/test_db.dart';

void main() {
  late AppDatabase app;
  setUp(() async => app = await openTestDb());
  tearDown(() async => app.close());

  test('portfolio_repository_round_trip', () async {
    final repo = PortfolioRepository(app);
    await repo.addLot(ShareLot(id: 'l', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 1, 2), shares: 5, priceCents: 300000, feesCents: 900));
    await repo.addSale(ShareSale(id: 's', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 2, 2), shares: 2, priceCents: 310000));
    await repo.addDividend(Dividend(id: 'd', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 3, 2), amountCents: 4000));
    await repo.setTypedPrice(TypedPrice(exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 12, 26), priceCents: 330000));
    await repo.setTypedPrice(TypedPrice(exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 12, 27), priceCents: 331000));
    expect((await repo.lots()).single.feesCents, 900);
    expect((await repo.sales()).single.shares, 2);
    expect((await repo.dividends()).single.amountCents, 4000);
    final typed = await repo.typedPrices();
    expect(typed['ZSE:DLTA']!.priceCents, 331000, reason: 'one typed price per counter, the latest');
    await repo.deleteLot('l');
    expect(await repo.lots(), isEmpty);
  });

  test('rounds_repository_and_events', () async {
    final repo = RoundsRepository(app);
    final r = Round(id: 'r', name: 'Work', members: const ['A', 'B', 'Me'], myIndex: 2, contributionCents: 5000,
        currency: 'USD', frequency: RoundFrequency.weekly, startDate: DateTime(2027, 1, 4), keepGoing: true);
    await repo.save(r);
    await repo.save(r.copyWith(name: 'Work round'));
    expect((await repo.list()).single.name, 'Work round');
    await repo.addEvent(RoundEvent(id: 'e1', roundId: 'r', periodIndex: 0, type: RoundEventType.paid,
        memberIndex: 2, amountCents: 5000, date: DateTime(2027, 1, 4), txnId: 't1'));
    await repo.addEvent(RoundEvent(id: 'e2', roundId: 'r', periodIndex: 0, type: RoundEventType.memberPaid,
        memberIndex: 0, amountCents: 5000, date: DateTime(2027, 1, 4)));
    final events = await repo.events('r');
    expect(events.map((e) => e.type), [RoundEventType.paid, RoundEventType.memberPaid]);
    expect(events.first.txnId, 't1');
    await repo.delete('r');
    expect(await repo.list(), isEmpty);
    expect(await repo.events('r'), isEmpty, reason: 'events go with their round');
  });

  test('round_contributions_are_not_spending', () async {
    await AccountRepository(app).create(testAccount('cash', opening: 50000));
    final txns = TransactionRepository(app);
    final day = DateTime(2026, 12, 27, 10);
    await txns.add(testTxn('food', TxnType.expense, 'cash', amount: 500, at: day));
    await txns.add(testTxn('round', TxnType.expense, 'cash', amount: 10000, at: day, category: 'Rounds').copyWith(kind: 'round'));
    expect(await txns.expenseSpentOn('2026-12-27'), 500);
    expect((await txns.expenseByCategory(DateTime(2026, 12, 1), DateTime(2027, 1, 1))).keys, ['Food & Dining']);
    expect(testTxn('x', TxnType.expense, 'cash').copyWith(kind: 'round').countsAsSpending, isFalse);
  });
}
