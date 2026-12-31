import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/fees/fee_engine.dart';
import '../../core/fees/fee_rules_provider.dart';
import '../../core/money/rates.dart';
import '../../core/providers.dart';
import '../../core/utils/tariff_calculator.dart' show TariffType;
import '../../domain/recurring.dart';
import 'recurring.dart';

/// What a bill costs the plan each month in USD cents, its fees included: they leave the wallet
/// too, and nothing else counts them. Null when [currency] has no rate.
int? planCentsFor(int amountCents, Repeat repeat,
        {required String currency, required TariffType tariff, required FeeRules fees, required Rates rates}) =>
    rates.toUsdCents(
        monthlyEquivalentCents(amountCents + usualFeeCents(fees, amountCents, tariff, currency), repeat), currency);

/// Adds, changes and stops rules. For fixed bills it also keeps the plan's "Fixed bills" in step,
/// because what they log is left out of daily spending.
///
/// A fixed bill with `planCents` 0 had no rate when it was added, and the person was told to put
/// it in the plan themselves. From then on it's theirs: adding it here later would count it twice.
class RecurringActions {
  RecurringActions(this._ref);
  final Ref _ref;
  Future<void> _last = Future.value();

  /// One change at a time: a double tap must see what the first tap did.
  Future<T> _inTurn<T>(Future<T> Function() change) {
    final result = _last.then((_) => change());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// Saves [r]. Returns the USD cents a month it added to the plan (0 when it isn't a
  /// fixed bill), or null when its currency has no rate, so nothing could be added.
  Future<int?> addRule(RecurringRule r) => _inTurn(() async {
        final cents = r.fixed ? await _planCents(r, r.amountCents) : 0;
        final counted = r.paused ? 0 : cents ?? 0;
        await _write(r.copyWith(planCents: cents ?? 0), planChange: counted);
        return cents;
      });

  Future<void> deleteRule(RecurringRule r) => _inTurn(() async {
        // The saved rule, not the one on screen, says whether it's still in the plan.
        final saved = await _ref.read(recurringRepositoryProvider).byId(r.id);
        if (saved == null) return;
        await _ref.read(recurringRepositoryProvider).delete(r.id);
        await _changePlan(saved.paused ? 0 : -saved.planCents);
        _ref.read(dataVersionProvider.notifier).state++;
      });

  /// Pausing takes a bill off the plan; resuming puts it back at today's rate.
  Future<void> setPaused(RecurringRule r, bool paused) => _inTurn(() async {
        final saved = await _ref.read(recurringRepositoryProvider).byId(r.id);
        if (saved == null || saved.paused == paused) return;
        if (paused) {
          await _write(saved.copyWith(paused: true), planChange: -saved.planCents);
          return;
        }
        final cents = saved.planCents == 0 ? 0 : await _planCents(saved, saved.amountCents) ?? saved.planCents;
        // The days it was paused didn't happen: carry on from today.
        final now = _ref.read(clockProvider)();
        final yesterday = DateTime(now.year, now.month, now.day - 1);
        final started = !saved.startDay.isAfter(yesterday);
        final last = saved.lastRunDay;
        await _write(
          saved.copyWith(
            paused: false,
            planCents: cents,
            lastRunDay: started && (last == null || last.isBefore(yesterday)) ? yesterday : null,
          ),
          planChange: cents,
        );
      });

  Future<void> updateAmount(RecurringRule r, int amountCents) => _inTurn(() async {
        final saved = await _ref.read(recurringRepositoryProvider).byId(r.id);
        if (saved == null) return;
        final changed = saved.copyWith(amountCents: amountCents);
        // With no rate now, its share moves with the amount, at the rate it was counted at.
        final cents = saved.planCents == 0
            ? 0
            : await _planCents(saved, amountCents) ?? (saved.planCents * amountCents / saved.amountCents).round();
        await _write(changed.copyWith(planCents: cents), planChange: saved.paused ? 0 : cents - saved.planCents);
      });

  Future<void> _write(RecurringRule r, {required int planChange}) async {
    await _ref.read(recurringRepositoryProvider).save(r);
    await _changePlan(planChange);
    _ref.read(dataVersionProvider.notifier).state++;
  }

  Future<void> _changePlan(int cents) async {
    if (cents == 0) return;
    final settings = _ref.read(settingsProvider);
    await _ref
        .read(settingsProvider.notifier)
        .save(settings.copyWith(fixedExpensesCents: math.max(0, settings.fixedExpensesCents + cents)));
  }

  Future<int?> _planCents(RecurringRule r, int amountCents) async {
    final accounts = await _ref.read(accountRepositoryProvider).listWithBalances();
    final account = accounts.where((a) => a.account.id == r.accountId).firstOrNull?.account;
    return planCentsFor(
      amountCents,
      r.repeat,
      currency: account?.currency ?? 'USD',
      tariff: account?.tariff ?? TariffType.none,
      fees: _ref.read(feeRulesProvider),
      rates: _ref.read(ratesProvider),
    );
  }
}

final recurringActionsProvider = Provider((ref) => RecurringActions(ref));
