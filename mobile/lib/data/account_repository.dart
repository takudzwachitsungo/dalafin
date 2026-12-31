import 'package:uuid/uuid.dart';
import '../core/storage/app_database.dart';
import '../core/utils/tariff_calculator.dart';
import '../domain/models.dart';
import '../domain/wallets.dart';

class AccountRepository {
  AccountRepository(this._app);
  final AppDatabase _app;

  /// Active wallets with balances computed from their transactions
  /// (Design Decision 2). Balances may be negative.
  Future<List<AccountWithBalance>> listWithBalances() async {
    final db = await _app.db;
    final rows = await db.rawQuery('''
      SELECT a.*,
        a.opening_balance_cents
        + COALESCE((SELECT SUM(t.amount_cents) FROM transactions t
                    WHERE t.type = 'income' AND t.account_id = a.id), 0)
        + COALESCE((SELECT SUM(t.amount_cents) FROM transactions t
                    WHERE t.type = 'transfer' AND t.to_account_id = a.id), 0)
        - COALESCE((SELECT SUM(t.amount_cents + t.fee_cents) FROM transactions t
                    WHERE t.type IN ('expense', 'transfer') AND t.account_id = a.id), 0)
        AS balance_cents
      FROM accounts a
      WHERE a.is_active = 1
      ORDER BY a.created_at, a.name
    ''');
    return [for (final r in rows) AccountWithBalance(Account.fromMap(r), r['balance_cents'] as int)];
  }

  Future<void> create(Account account) async {
    final db = await _app.db;
    await db.insert('accounts', account.toMap());
  }

  Future<void> update(Account account) async {
    final db = await _app.db;
    await db.update('accounts', account.toMap(), where: 'id = ?', whereArgs: [account.id]);
  }

  /// Hides a wallet; its transactions are kept so history stays intact.
  Future<void> archive(String id) async {
    final db = await _app.db;
    await db.update('accounts', {'is_active': 0}, where: 'id = ?', whereArgs: [id]);
  }

  /// Creates a wallet with one balance per currency; see [walletRows].
  Future<List<Account>> createWallet({
    required String name,
    required String accountType,
    required Map<String, int> openingByCurrency,
    Map<String, TariffType>? tariffByCurrency,
    required DateTime now,
  }) async {
    final rows = walletRows(
        name: name,
        accountType: accountType,
        openingByCurrency: openingByCurrency,
        tariffByCurrency: tariffByCurrency,
        now: now);
    final db = await _app.db;
    final batch = db.batch();
    for (final r in rows) {
      batch.insert('accounts', r.toMap());
    }
    await batch.commit(noResult: true);
    return rows;
  }

  /// The rows of a new wallet, not saved yet: one per currency (USD, then ZiG, then the rest).
  /// With more than one, every row shares the first row's id as `walletId`.
  static List<Account> walletRows({
    required String name,
    required String accountType,
    required Map<String, int> openingByCurrency,
    Map<String, TariffType>? tariffByCurrency,
    required DateTime now,
  }) {
    final currencies = openingByCurrency.keys.toList()
      ..sort((a, b) {
        int rank(String c) => c == 'USD' ? 0 : (c == 'ZWG' ? 1 : 2);
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.compareTo(b);
      });
    final ids = [for (final _ in currencies) const Uuid().v4()];
    final walletId = currencies.length > 1 ? ids.first : null;
    return [
      for (var i = 0; i < currencies.length; i++)
        Account(
          id: ids[i],
          name: name,
          accountType: accountType,
          currency: currencies[i],
          openingBalanceCents: openingByCurrency[currencies[i]]!,
          tariff: accountType == 'investment'
              ? TariffType.none
              : (tariffByCurrency?[currencies[i]] ?? defaultTariff(accountType, currencies[i])),
          // Stagger creation times so balances (and wallets) keep their order.
          createdAt: now.add(Duration(milliseconds: i)),
          walletId: walletId,
        ),
    ];
  }

  /// Makes the balance read [targetCents] by moving its opening balance; transactions stay as they are.
  Future<void> setBalanceNow(String accountId, int targetCents) async {
    final current = (await listWithBalances()).where((a) => a.account.id == accountId).firstOrNull;
    if (current == null) return;
    final opening = current.account.openingBalanceCents + targetCents - current.balanceCents;
    final db = await _app.db;
    await db.update('accounts', {'opening_balance_cents': opening}, where: 'id = ?', whereArgs: [accountId]);
  }

  /// Makes several balances read what the person says they hold now, and adds new currencies to
  /// wallets ([added]: any row of the wallet, currency, amount). All of it is saved, or none.
  Future<void> saveBalancesNow(Map<String, int> targets, List<(Account, String, int)> added, {required DateTime now}) async {
    final openings = {
      for (final a in await listWithBalances())
        if (targets.containsKey(a.account.id))
          a.account.id: a.account.openingBalanceCents + targets[a.account.id]! - a.balanceCents,
    };
    final db = await _app.db;
    await db.transaction((t) async {
      for (final e in openings.entries) {
        await t.update('accounts', {'opening_balance_cents': e.value}, where: 'id = ?', whereArgs: [e.key]);
      }
      for (var i = 0; i < added.length; i++) {
        final (existing, currency, cents) = added[i];
        final walletId = existing.walletId ?? existing.id;
        await t.update('accounts', {'wallet_id': walletId}, where: 'id = ?', whereArgs: [existing.id]);
        await t.insert(
            'accounts',
            Account(
              id: const Uuid().v4(),
              name: existing.name,
              accountType: existing.accountType,
              currency: currency,
              openingBalanceCents: cents,
              tariff: _sideTariff(existing, currency),
              createdAt: now.add(Duration(milliseconds: i)),
              walletId: walletId,
            ).toMap());
      }
    });
  }

  /// Adds a balance in [currency] to [existing]'s wallet, grouping a lone row under its own id.
  Future<Account> addBalance(Account existing, {required String currency, int openingCents = 0, required DateTime now}) async {
    final walletId = existing.walletId ?? existing.id;
    final db = await _app.db;
    if (existing.walletId == null) {
      await db.update('accounts', {'wallet_id': walletId}, where: 'id = ?', whereArgs: [existing.id]);
    }
    final row = Account(
      id: const Uuid().v4(),
      name: existing.name,
      accountType: existing.accountType,
      currency: currency,
      openingBalanceCents: openingCents,
      tariff: _sideTariff(existing, currency),
      createdAt: now,
      walletId: walletId,
    );
    await db.insert('accounts', row.toMap());
    return row;
  }

  /// The new side follows the existing balance's fees (EcoCash USD ↔ EcoCash ZiG, IMTT stays IMTT),
  /// falling back to the wallet type's default.
  static TariffType _sideTariff(Account existing, String currency) => switch (existing.tariff) {
        TariffType.ecocashUsd || TariffType.ecocashZig => switch (currency) {
            'ZWG' => TariffType.ecocashZig,
            'USD' => TariffType.ecocashUsd,
            _ => TariffType.none, // EcoCash publishes no rand or pula tariff
          },
        TariffType.imtt2Percent => TariffType.imtt2Percent,
        TariffType.none => defaultTariff(existing.accountType, currency),
      };

  /// Renames every balance of a wallet.
  Future<void> renameWallet(String walletId, String name) async {
    final db = await _app.db;
    await db.update('accounts', {'name': name}, where: 'wallet_id = ? OR id = ?', whereArgs: [walletId, walletId]);
  }
}
