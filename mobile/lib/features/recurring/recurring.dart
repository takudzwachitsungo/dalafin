import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/providers.dart';
import '../../core/fees/fee_engine.dart';
import '../../core/fees/fee_rules_provider.dart';
import '../../data/recurring_repository.dart';
import '../../domain/models.dart';
import '../../domain/recurring.dart';

final recurringRepositoryProvider = Provider((ref) => RecurringRepository(ref.watch(databaseProvider)));

final recurringRulesProvider = FutureProvider<List<RecurringRule>>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(recurringRepositoryProvider).list();
});

/// What one catch-up logged: per rule, the new transaction ids.
class RecurringRun {
  const RecurringRun(this.logged);
  final List<({RecurringRule rule, String currency, List<String> ids})> logged;

  List<String> get allIds => [for (final l in logged) ...l.ids];
  bool get isEmpty => logged.isEmpty;
}

/// Logs every recurring spend that has come due since it last ran.
class RecurringRunner {
  RecurringRunner(this._ref);
  final Ref _ref;
  bool _running = false;

  Future<RecurringRun> run() async {
    if (_running) return const RecurringRun([]);
    _running = true;
    try {
      final now = _ref.read(clockProvider)();
      final today = DateTime(now.year, now.month, now.day);
      final repo = _ref.read(recurringRepositoryProvider);
      final accounts = await _ref.read(accountRepositoryProvider).listWithBalances();
      final txns = <Txn>[];
      final logged = <({RecurringRule rule, String currency, List<String> ids})>[];
      for (final rule in await repo.list()) {
        final days = dueDays(rule, today);
        if (days.isEmpty) continue;
        final wallet = accounts.where((a) => a.account.id == rule.accountId).firstOrNull?.account;
        // A deleted or investment wallet can't pay: skip the days rather than pile them up.
        if (wallet != null && wallet.accountType != 'investment') {
          final provider = providerFor(wallet.tariff);
          final kind = kindsFor(provider).first;
          final fee = quoteFee(_ref.read(feeRulesProvider), rule.amountCents, provider, kind, wallet.currency).chargeCents;
          final ids = <String>[];
          for (final d in days) {
            final id = const Uuid().v4();
            ids.add(id);
            txns.add(Txn(
              id: id,
              type: TxnType.expense,
              accountId: wallet.id,
              amountCents: rule.amountCents,
              feeCents: fee,
              category: rule.category,
              note: rule.note,
              kind: kind,
              occurredAt: d == today ? now : DateTime(d.year, d.month, d.day, 8),
            ));
          }
          logged.add((rule: rule, currency: wallet.currency, ids: ids));
        }
        await repo.save(rule.copyWith(lastRunDay: today));
      }
      await _ref.read(transactionActionsProvider).addAll(txns);
      return RecurringRun(logged);
    } finally {
      _running = false;
    }
  }
}

final recurringRunnerProvider = Provider((ref) => RecurringRunner(ref));
