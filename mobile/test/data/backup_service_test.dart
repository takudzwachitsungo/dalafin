import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/storage/app_database.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/backup_service.dart';
import 'package:dalafin/data/day_close_service.dart';
import 'package:dalafin/data/settings_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/data/wishlist_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/data/portfolio_repository.dart';
import 'package:dalafin/data/rounds_repository.dart';
import 'package:dalafin/data/recurring_repository.dart';
import 'package:dalafin/domain/recurring.dart';
import 'package:dalafin/domain/portfolio.dart';
import 'package:dalafin/domain/rounds.dart';
import 'package:dalafin/domain/quick_spend.dart';
import '../helpers/test_db.dart';

const tables = ['accounts', 'transactions', 'wishlist_items', 'day_closes', 'category_limits', 'reflections'];

void main() {
  late AppDatabase app;
  late SettingsRepository settings;
  late BackupService backup;
  final now = DateTime(2026, 11, 20, 12);

  Future<Map<String, int>> counts() async {
    final db = await app.db;
    return {for (final t in tables) t: (await db.query(t)).length};
  }

  setUp(() async {
    app = await openTestDb();
    SharedPreferences.setMockInitialValues({});
    settings = SettingsRepository(await SharedPreferences.getInstance());
    await settings.save(BudgetSettings(
        monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 15)));
    final txns = TransactionRepository(app);
    final closes = DayCloseService(app, txns, settings, clock: () => now);
    backup = BackupService(app, settings, closes);

    await AccountRepository(app).create(testAccount('eco', opening: 10000, tariff: TariffType.ecocashUsd));
    await AccountRepository(app).create(testAccount('cash', opening: 500));
    await txns.add(Txn(
        id: 'e', type: TxnType.expense, accountId: 'eco', amountCents: 1250, feeCents: 45, category: 'Food & Dining',
        note: 'Lunch, "big"', occurredAt: DateTime(2026, 11, 16, 13, 5)));
    await txns.add(Txn(
        id: 't', type: TxnType.transfer, accountId: 'eco', toAccountId: 'cash', amountCents: 2000, feeCents: 45,
        occurredAt: DateTime(2026, 11, 17, 9)));
    await txns.setCategoryLimit('Shopping', 8000);
    await WishlistRepository(app)
        .add(WishlistItem(id: 'w', name: 'Watch', priceCents: 9000, cooldownDays: 30, addedAt: DateTime(2026, 11, 1)));
    final db = await app.db;
    await db.insert('reflections', {'id': 'r', 'date': '2026-11-16', 'mood': '😐', 'note': null, 'created_at': now.toIso8601String()});
    await closes.catchUp();
  });
  tearDown(() => app.close());

  test('round_trip_preserves_everything', () async {
    final before = await counts();
    final balancesBefore = (await AccountRepository(app).listWithBalances()).map((a) => a.balanceCents).toList();
    final json = await backup.exportJson();
    expect((jsonDecode(json) as Map)['format'], 'dalafin-backup');

    final db = await app.db;
    for (final t in ['transactions', 'day_closes', 'wishlist_items', 'category_limits', 'reflections', 'accounts']) {
      await db.delete(t);
    }
    await settings.save(const BudgetSettings());

    await backup.restoreJson(json);
    expect(await counts(), before);
    expect((await AccountRepository(app).listWithBalances()).map((a) => a.balanceCents).toList(), balancesBefore);
    final s = settings.load();
    expect(s.onboarded, isTrue);
    expect(s.monthlyIncomeCents, 60000);
    expect(s.startDate, DateTime(2026, 11, 15));
  });

  test('restore_rejects_bad_file_and_keeps_data', () async {
    final before = await counts();
    final good = jsonDecode(await backup.exportJson()) as Map<String, dynamic>;
    final missingTable = {...good, 'tables': {...(good['tables'] as Map)}..remove('accounts')};
    final badRow = {
      ...good,
      'tables': {
        ...(good['tables'] as Map),
        'transactions': [
          {'id': 'x', 'nonsense_column': 1}
        ],
      },
    };
    Map<String, dynamic> withRow(String table, Map<String, Object?> Function(Map<String, dynamic>) edit) {
      final rows = ((good['tables'] as Map)[table] as List).cast<Map<String, dynamic>>();
      return {
        ...good,
        'tables': {
          ...(good['tables'] as Map),
          table: [edit({...rows.first}), ...rows.skip(1)],
        },
      };
    }

    for (final input in [
      jsonEncode(withRow('transactions', (r) => r..['amount_cents'] = 12.5)),
      jsonEncode(withRow('transactions', (r) => r..['occurred_at'] = 'yesterday')),
      jsonEncode(withRow('accounts', (r) => r..['opening_balance_cents'] = 'abc')),
      jsonEncode(withRow('day_closes', (r) => r..['was_safe'] = 'yes')),
      jsonEncode(withRow('category_limits', (r) => r..['monthly_limit_cents'] = '80')),
      jsonEncode({...good, 'settings': {'monthly_income_cents': 'lots'}}),
      '{}',
      'not json',
      '[]',
      jsonEncode({'format': 'dalafin-backup', 'version': 3}),
      jsonEncode({...good, 'format': 'something-else'}),
      jsonEncode(missingTable),
      jsonEncode(badRow),
    ]) {
      await expectLater(backup.restoreJson(input), throwsA(isA<BackupFormatException>()), reason: input);
      expect(await counts(), before, reason: 'data untouched after: $input');
    }
    expect(settings.load().monthlyIncomeCents, 60000);
  });

  test('restores_backup_without_kind', () async {
    final good = jsonDecode(await backup.exportJson()) as Map<String, dynamic>;
    final tablesMap = {...(good['tables'] as Map<String, dynamic>)};
    tablesMap['transactions'] = [
      for (final r in (tablesMap['transactions'] as List).cast<Map<String, dynamic>>()) {...r}..remove('kind')
    ];
    await backup.restoreJson(jsonEncode({...good, 'tables': tablesMap}));
    final t = (await TransactionRepository(app).inRange(DateTime(2026, 11, 1), DateTime(2026, 12, 1)))
        .firstWhere((t) => t.id == 'e');
    expect(t.feeCents, 45);
    expect(t.kind, isNull);
  });

  test('round_trip_includes_shares_and_rounds', () async {
    await PortfolioRepository(app).addLot(ShareLot(
        id: 'l1', exchange: 'VFEX', symbol: 'CMC', date: DateTime(2026, 12, 1), shares: 10, priceCents: 2400, feesCents: 50));
    await RoundsRepository(app).save(Round(
        id: 'r1', name: 'Family', members: const ['A', 'Me'], myIndex: 1, contributionCents: 10000,
        currency: 'USD', frequency: RoundFrequency.monthly, startDate: DateTime(2027, 1, 5)));
    final json = await backup.exportJson();
    final db = await app.db;
    await db.delete('share_lots');
    await db.delete('rounds');
    await backup.restoreJson(json);
    expect((await PortfolioRepository(app).lots()).single.feesCents, 50);
    expect((await RoundsRepository(app).list()).single.members, ['A', 'Me']);
  });

  test('round_trip_includes_recurring_spends', () async {
    await RecurringRepository(app).create(RecurringRule(
        id: 'rr', amountCents: 200, category: 'Transport', note: 'Kombi', accountId: 'cash',
        repeat: Repeat.daily, startDay: DateTime(2026, 11, 1)));
    final json = await backup.exportJson();
    await (await app.db).delete('recurring');
    await backup.restoreJson(json);
    expect((await RecurringRepository(app).list()).single.note, 'Kombi');
  });

  test('restores_backup_without_addon_tables', () async {
    await PortfolioRepository(app).addLot(ShareLot(
        id: 'keep', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 12, 1), shares: 1, priceCents: 1));
    final good = jsonDecode(await backup.exportJson()) as Map<String, dynamic>;
    final tablesMap = {...(good['tables'] as Map<String, dynamic>)};
    for (final t in BackupService.optionalTables) {
      tablesMap.remove(t);
    }
    await backup.restoreJson(jsonEncode({...good, 'tables': tablesMap}));
    expect(await counts(), isNotEmpty);
    expect((await PortfolioRepository(app).lots()).single.id, 'keep', reason: 'an older backup leaves shares alone');
  });

  test('csv_escapes_commas_and_quotes', () async {
    final csv = await backup.exportTransactionsCsv();
    final lines = const LineSplitter().convert(csv);
    expect(lines.first, 'date,type,wallet,to_wallet,category,currency,amount,fee,total,note');
    expect(lines, contains('2026-11-16 13:05,expense,eco,,Food & Dining,USD,12.50,0.45,12.95,"Lunch, ""big"""'));
    expect(lines, contains('2026-11-17 09:00,transfer,eco,cash,,USD,20.00,0.45,20.45,'));
    expect(lines.length, 3);
  });

  test('csv_says_which_currency', () async {
    final rows = await AccountRepository(app).createWallet(
        name: 'EcoCash', accountType: 'mobile_money', openingByCurrency: {'USD': 0, 'ZWG': 0}, now: now);
    await TransactionRepository(app)
        .add(testTxn('z', TxnType.expense, rows[1].id, amount: 35000, at: DateTime(2026, 11, 18, 9)));
    final lines = const LineSplitter().convert(await backup.exportTransactionsCsv());
    expect(lines.last, contains(',EcoCash,'));
    expect(lines.last, contains(',ZWG,350.00,'));
  });

  test('restores_a_v6_backup_without_new_columns', () async {
    await RecurringRepository(app).create(RecurringRule(
        id: 'rr', amountCents: 200, category: 'Transport', accountId: 'cash', repeat: Repeat.daily, startDay: DateTime(2026, 11, 1)));
    final before = await AccountRepository(app).listWithBalances();
    final good = jsonDecode(await backup.exportJson()) as Map<String, dynamic>;
    final tablesMap = {...(good['tables'] as Map<String, dynamic>)};
    tablesMap['accounts'] = [
      for (final r in (tablesMap['accounts'] as List).cast<Map<String, dynamic>>()) {...r}..remove('wallet_id')
    ];
    tablesMap['transactions'] = [
      for (final r in (tablesMap['transactions'] as List).cast<Map<String, dynamic>>()) {...r}..remove('fixed')
    ];
    tablesMap['recurring'] = [
      for (final r in (tablesMap['recurring'] as List).cast<Map<String, dynamic>>())
        {...r}..remove('type')..remove('fixed')..remove('plan_cents')
    ];
    tablesMap.remove('quick_spends');
    await backup.restoreJson(jsonEncode({...good, 'tables': tablesMap}));
    final after = await AccountRepository(app).listWithBalances();
    expect([for (final a in after) a.balanceCents], [for (final a in before) a.balanceCents]);
    expect(after.every((a) => a.account.walletId == null), isTrue);
    final rule = (await RecurringRepository(app).list()).single;
    expect(rule.type, RecurringType.expense);
    expect(rule.fixed, isFalse);
  });

  test('backup_round_trips_quick_spends', () async {
    final db = await app.db;
    await db.insert('quick_spends',
        const QuickSpend(id: 'q', label: 'Kombi', amountCents: 100, category: 'Transport', accountId: 'cash', position: 0).toMap());
    final json = await backup.exportJson();
    await db.delete('quick_spends');
    await backup.restoreJson(json);
    expect(QuickSpend.fromMap((await db.query('quick_spends')).single).label, 'Kombi');
  });
}
