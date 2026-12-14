import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/providers.dart';
import 'package:dalafin/core/storage/app_database.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/day_close_service.dart';
import 'package:dalafin/data/settings_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import '../helpers/test_db.dart';

void main() {
  late AppDatabase app;
  late TransactionRepository txns;
  late SettingsRepository settings;
  late DateTime now;
  late DayCloseService service;

  Future<List<DayClose>> closes() async {
    final db = await app.db;
    return (await db.query('day_closes', orderBy: 'date')).map(DayClose.fromMap).toList();
  }

  setUp(() async {
    app = await openTestDb();
    txns = TransactionRepository(app);
    SharedPreferences.setMockInitialValues({});
    settings = SettingsRepository(await SharedPreferences.getInstance());
    await settings.save(BudgetSettings(
        monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 12, 3)));
    await AccountRepository(app).create(testAccount('A'));
    now = DateTime(2026, 12, 13, 12);
    service = DayCloseService(app, txns, settings, clock: () => now);
  });
  tearDown(() => app.close());

  test('catch_up_many_days', () async {
    await service.catchUp();
    final c = await closes();
    expect(c.length, 10);
    expect(c.first.date, '2026-12-03');
    expect(c.last.date, '2026-12-12');
    expect(c.every((x) => x.limitCents == 1451), isTrue);
    expect(c[1].rolloverInCents, 1451);
    expect(c.last.rolloverOutCents, 4353, reason: 'capped at 3 x limit');
    final today = await service.today();
    expect(today.streak, 10);
    expect(today.rolloverCents, 4353);
    expect(today.limitCents, 1451);
    expect(today.availableCents, 1451 + 4353);
  });

  test('catch_up_idempotent', () async {
    await service.catchUp();
    final first = (await closes()).map((c) => c.toMap()).toList();
    await service.catchUp();
    expect((await closes()).map((c) => c.toMap()).toList(), first);
  });

  test('catch_up_continues_from_last_close', () async {
    await service.catchUp();
    now = DateTime(2026, 12, 15, 8);
    await service.catchUp();
    final c = await closes();
    expect(c.length, 12);
    expect(c.last.date, '2026-12-14');
  });

  test('clock_moved_backwards', () async {
    await service.catchUp();
    now = DateTime(2026, 12, 5, 9);
    await service.catchUp();
    expect((await closes()).length, 10);
    await service.today();
  });

  test('not_onboarded_does_nothing', () async {
    await settings.save(const BudgetSettings());
    await service.catchUp();
    expect(await closes(), isEmpty);
  });

  test('today_spent_includes_fees', () async {
    await txns.add(testTxn('e', TxnType.expense, 'A', amount: 1000, fee: 25, at: DateTime(2026, 12, 13, 9)));
    final t = await service.today();
    expect(t.spentCents, 1025);
  });

  test('recompute_from_backdated_edit', () async {
    await service.catchUp();
    await txns.add(testTxn('e', TxnType.expense, 'A', amount: 99999, at: DateTime(2026, 12, 10, 9)));
    await service.recomputeFrom('2026-12-10');
    final c = await closes();
    expect(c.length, 10);
    final dec10 = c.firstWhere((x) => x.date == '2026-12-10');
    expect(dec10.wasSafe, isFalse);
    expect(dec10.rolloverOutCents, 0);
    expect(c.firstWhere((x) => x.date == '2026-12-11').rolloverInCents, 0);
    expect(c.firstWhere((x) => x.date == '2026-12-09').wasSafe, isTrue, reason: 'earlier days untouched');
    expect((await service.today()).streak, 2);
  });

  test('recompute_keeps_historical_limits', () async {
    await service.catchUp(); // Dec 3..12 closed at (600-150)/31 = 1451
    await settings.save(settings.load().copyWith(monthlyIncomeCents: 300000));
    await txns.add(testTxn('e', TxnType.expense, 'A', amount: 5000, at: DateTime(2026, 12, 5, 9)));
    await service.recomputeFrom('2026-12-05');
    final c = await closes();
    expect(c.map((x) => x.limitCents).toSet(), {1451}, reason: 'closed days keep the limit they had');
    expect(c.firstWhere((x) => x.date == '2026-12-05').wasSafe, isFalse, reason: '50.00 > 14.51 + 29.02 rollover');
    now = DateTime(2026, 12, 14, 12);
    await service.catchUp();
    expect((await closes()).last.limitCents, (300000 - 15000) ~/ 31, reason: 'new settings apply to newly closed days');
  });

  test('recent_closes_newest_first', () async {
    await service.catchUp();
    final recent = await service.recentCloses(3);
    expect(recent.map((c) => c.date), ['2026-12-12', '2026-12-11', '2026-12-10']);
  });

  test('actions_recompute_on_backdated_write', () async {
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(app),
      sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
      clockProvider.overrideWithValue(() => now),
    ]);
    addTearDown(container.dispose);
    expect((await container.read(todayBudgetProvider.future)).streak, 10);

    final actions = container.read(transactionActionsProvider);
    final big = testTxn('e', TxnType.expense, 'A', amount: 99999, at: DateTime(2026, 12, 10, 9));
    await actions.add(big);
    expect((await container.read(todayBudgetProvider.future)).streak, 2);

    await actions.update(big.copyWith(occurredAt: DateTime(2026, 12, 13, 9)));
    expect((await container.read(todayBudgetProvider.future)).streak, 10, reason: 'moving it to today heals Dec 10');

    await actions.delete(big.id);
    final t = await container.read(todayBudgetProvider.future);
    expect(t.spentCents, 0);
  });
}
