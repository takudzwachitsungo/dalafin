import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/money/rates.dart';
import '../../core/providers.dart';
import '../../domain/recurring.dart';
import 'recurring.dart';

/// What [r] adds to the plan's fixed bills each month, in USD cents; null when [currency] has no rate.
int? planCentsFor(RecurringRule r, String currency, Rates rates) =>
    rates.toUsdCents(monthlyEquivalentCents(r.amountCents, r.repeat), currency);

/// Adds, changes and stops rules. For fixed bills it also keeps the plan's "Fixed bills" in step,
/// because what they log is left out of daily spending.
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
        final cents = r.fixed ? planCentsFor(r, await _currencyOf(r), _ref.read(ratesProvider)) : 0;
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
        final cents = saved.fixed
            ? planCentsFor(saved, await _currencyOf(saved), _ref.read(ratesProvider)) ?? saved.planCents
            : 0;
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
        final cents = saved.fixed ? planCentsFor(changed, await _currencyOf(saved), _ref.read(ratesProvider)) ?? 0 : 0;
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

  Future<String> _currencyOf(RecurringRule r) async {
    final accounts = await _ref.read(accountRepositoryProvider).listWithBalances();
    return accounts.where((a) => a.account.id == r.accountId).firstOrNull?.account.currency ?? 'USD';
  }
}

final recurringActionsProvider = Provider((ref) => RecurringActions(ref));
