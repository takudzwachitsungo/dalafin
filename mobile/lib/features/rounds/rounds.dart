import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/money/money.dart';
import '../../core/notifications/reminders.dart';
import '../../core/providers.dart';
import '../../data/rounds_repository.dart';
import '../../domain/models.dart';
import '../../domain/rounds.dart';

final roundsRepositoryProvider = Provider((ref) => RoundsRepository(ref.watch(databaseProvider)));

final roundsProvider = FutureProvider<List<Round>>((ref) async {
  ref.watch(dataVersionProvider);
  return ref.watch(roundsRepositoryProvider).list();
});

final roundEventsProvider = FutureProvider.family<List<RoundEvent>, String>((ref, id) async {
  ref.watch(dataVersionProvider);
  return ref.watch(roundsRepositoryProvider).events(id);
});

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// The contribution to pay next: the turn due on or after [today], skipping
/// turns you have already paid. Null when the round is over.
RoundPeriod? duePeriod(Round r, List<RoundEvent> events, DateTime today) {
  final paid = {for (final e in events) if (e.type == RoundEventType.paid) e.periodIndex};
  var p = nextPeriod(r, today);
  while (p != null && paid.contains(p.index)) {
    p = nextPeriod(r, p.date.add(const Duration(days: 1)));
  }
  return p;
}

/// Your turn to receive: one in the last 2 weeks you haven't marked received,
/// else your next one.
RoundPeriod? payoutPeriod(Round r, List<RoundEvent> events, DateTime today) {
  final got = {for (final e in events) if (e.type == RoundEventType.received) e.periodIndex};
  var p = myPayout(r, _day(today).subtract(const Duration(days: 14)));
  while (p != null && got.contains(p.index)) {
    p = myPayout(r, p.date.add(const Duration(days: 1)));
  }
  return p;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "5 Mar 2027".
String longDay(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// "5 Mar".
String dayMonth(DateTime d) => '${d.day} ${_months[d.month - 1]}';

String frequencyLabel(RoundFrequency f) => switch (f) {
      RoundFrequency.weekly => 'weekly',
      RoundFrequency.fortnightly => 'every 2 weeks',
      RoundFrequency.monthly => 'monthly',
    };

/// Three reminder ids per round: 2 days before, on the day, and your payout day.
int _baseId(String roundId) {
  var h = 0;
  for (final c in roundId.codeUnits) {
    h = (h * 31 + c) & 0x3fffffff;
  }
  return 10000 + (h % 100000) * 3;
}

class RoundActions {
  RoundActions(this._ref);
  final Ref _ref;

  RoundsRepository get _repo => _ref.read(roundsRepositoryProvider);
  DateTime get _now => _ref.read(clockProvider)();

  void _bump() => _ref.read(dataVersionProvider.notifier).state++;

  Future<void> save(Round r) async {
    await _repo.save(r);
    _bump();
    await syncReminders();
  }

  Future<void> delete(Round r) async {
    await _repo.delete(r.id);
    final base = _baseId(r.id);
    for (var i = 0; i < 3; i++) {
      await _ref.read(reminderSchedulerProvider).cancel(base + i);
    }
    _bump();
  }

  /// Logs your contribution for [p] from [account] (not counted as daily spending).
  Future<void> pay(Round r, RoundPeriod p, Account account) async {
    final txnId = const Uuid().v4();
    await _ref.read(transactionActionsProvider).add(Txn(
          id: txnId,
          type: TxnType.expense,
          accountId: account.id,
          amountCents: r.contributionCents,
          feeCents: 0,
          category: 'Rounds',
          note: r.name,
          kind: 'round',
          occurredAt: _now,
        ));
    await _repo.addEvent(RoundEvent(
        id: const Uuid().v4(), roundId: r.id, periodIndex: p.index, type: RoundEventType.paid,
        memberIndex: r.myIndex, amountCents: r.contributionCents, date: _now, txnId: txnId));
    _bump();
    await syncReminders();
  }

  /// Logs the pot you received for [p] into [account].
  Future<void> receive(Round r, RoundPeriod p, Account account) async {
    final txnId = const Uuid().v4();
    final pot = payoutCents(r);
    await _ref.read(transactionActionsProvider).add(Txn(
          id: txnId,
          type: TxnType.income,
          accountId: account.id,
          amountCents: pot,
          feeCents: 0,
          category: 'Rounds',
          note: r.name,
          kind: 'round',
          occurredAt: _now,
        ));
    await _repo.addEvent(RoundEvent(
        id: const Uuid().v4(), roundId: r.id, periodIndex: p.index, type: RoundEventType.received,
        memberIndex: r.myIndex, amountCents: pot, date: _now, txnId: txnId));
    _bump();
    await syncReminders();
  }

  /// Ticks or unticks another member's payment for [p].
  Future<void> toggleMemberPaid(Round r, RoundPeriod p, int member, List<RoundEvent> events) async {
    final existing = events
        .where((e) => e.type == RoundEventType.memberPaid && e.periodIndex == p.index && e.memberIndex == member)
        .firstOrNull;
    if (existing != null) {
      await _repo.deleteEvent(existing.id);
    } else {
      await _repo.addEvent(RoundEvent(
          id: const Uuid().v4(), roundId: r.id, periodIndex: p.index, type: RoundEventType.memberPaid,
          memberIndex: member, amountCents: r.contributionCents, date: _now));
    }
    _bump();
  }

  /// Undoes an event; the wallet transaction it logged goes too.
  Future<void> undo(RoundEvent e) async {
    if (e.txnId != null) await _ref.read(transactionActionsProvider).delete(e.txnId!);
    await _repo.deleteEvent(e.id);
    _bump();
    await syncReminders();
  }

  /// Reminders for each round's next contribution (2 days before and on the
  /// day, 09:00) and your payout day.
  Future<void> syncReminders() async {
    final scheduler = _ref.read(reminderSchedulerProvider);
    final today = _now;
    for (final r in await _repo.list()) {
      final base = _baseId(r.id);
      for (var i = 0; i < 3; i++) {
        await scheduler.cancel(base + i);
      }
      final events = await _repo.events(r.id);
      final due = duePeriod(r, events, today);
      final amount = formatMoney(r.contributionCents, r.currency);
      if (due != null) {
        final at = DateTime(due.date.year, due.date.month, due.date.day, 9);
        final to = due.recipientIndex == r.myIndex ? 'you' : r.members[due.recipientIndex];
        await _once(scheduler, base, at.subtract(const Duration(days: 2)), today,
            'Round in 2 days', 'Your $amount for ${r.name} is due on ${dayMonth(due.date)}. This turn: $to.');
        await _once(scheduler, base + 1, at, today, 'Round due today', 'Your $amount for ${r.name} goes to $to today.');
      }
      final mine = payoutPeriod(r, events, today);
      if (mine != null) {
        final at = DateTime(mine.date.year, mine.date.month, mine.date.day, 9);
        await _once(scheduler, base + 2, at, today, 'Your turn in ${r.name}',
            'You should receive ${formatMoney(payoutCents(r), r.currency)} today.');
      }
    }
  }

  /// Stops every round reminder (the add-on was switched off).
  Future<void> cancelReminders() async {
    final scheduler = _ref.read(reminderSchedulerProvider);
    for (final r in await _repo.list()) {
      final base = _baseId(r.id);
      for (var i = 0; i < 3; i++) {
        await scheduler.cancel(base + i);
      }
    }
  }

  Future<void> _once(ReminderScheduler s, int id, DateTime at, DateTime now, String title, String body) async {
    if (at.isAfter(now)) await s.scheduleOnce(id, at, title: title, body: body);
  }
}

final roundActionsProvider = Provider((ref) => RoundActions(ref));
