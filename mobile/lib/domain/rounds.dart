/// Rounds (rotating savings): everyone pays the same amount each period and
/// one member, in turn, receives the whole pot.
library;

import 'dart:convert';

enum RoundFrequency { weekly, fortnightly, monthly }

class Round {
  const Round({
    required this.id,
    required this.name,
    required this.members,
    required this.myIndex,
    required this.contributionCents,
    required this.currency,
    required this.frequency,
    required this.startDate,
    this.keepGoing = false,
  });

  final String id;
  final String name;

  /// In payout order. [myIndex] is the user's place in it.
  final List<String> members;
  final int myIndex;
  final int contributionCents;
  final String currency;
  final RoundFrequency frequency;
  final DateTime startDate;

  /// When on, the order starts again after everyone has received.
  final bool keepGoing;

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'members_json': jsonEncode(members),
        'my_index': myIndex,
        'contribution_cents': contributionCents,
        'currency': currency,
        'frequency': frequency.name,
        'start_date': _day(startDate),
        'keep_going': keepGoing ? 1 : 0,
      };

  factory Round.fromMap(Map<String, Object?> m) => Round(
        id: m['id'] as String,
        name: m['name'] as String,
        members: (jsonDecode(m['members_json'] as String) as List).cast<String>(),
        myIndex: m['my_index'] as int,
        contributionCents: m['contribution_cents'] as int,
        currency: m['currency'] as String,
        frequency: RoundFrequency.values.byName(m['frequency'] as String),
        startDate: DateTime.parse(m['start_date'] as String),
        keepGoing: (m['keep_going'] as int? ?? 0) == 1,
      );

  Round copyWith({String? name, List<String>? members, int? myIndex, int? contributionCents, bool? keepGoing}) => Round(
        id: id,
        name: name ?? this.name,
        members: members ?? this.members,
        myIndex: myIndex ?? this.myIndex,
        contributionCents: contributionCents ?? this.contributionCents,
        currency: currency,
        frequency: frequency,
        startDate: startDate,
        keepGoing: keepGoing ?? this.keepGoing,
      );
}

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class RoundPeriod {
  const RoundPeriod({required this.index, required this.date, required this.recipientIndex, required this.cycle});
  final int index;
  final DateTime date;
  final int recipientIndex;

  /// 0 for the first time through the order, 1 for the second, …
  final int cycle;
}

DateTime _addMonths(DateTime start, int months) {
  final y = start.year + (start.month - 1 + months) ~/ 12;
  final m = (start.month - 1 + months) % 12 + 1;
  final last = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, start.day > last ? last : start.day);
}

RoundPeriod periodAt(Round r, int i) {
  final s = DateTime(r.startDate.year, r.startDate.month, r.startDate.day);
  final date = switch (r.frequency) {
    RoundFrequency.weekly => DateTime(s.year, s.month, s.day + 7 * i),
    RoundFrequency.fortnightly => DateTime(s.year, s.month, s.day + 14 * i),
    RoundFrequency.monthly => _addMonths(s, i),
  };
  final n = r.members.length;
  return RoundPeriod(index: i, date: date, recipientIndex: i % n, cycle: i ~/ n);
}

/// Periods in order: one cycle, or [maxPeriods] when the round keeps going.
List<RoundPeriod> roundSchedule(Round r, {int maxPeriods = 60}) {
  if (r.members.isEmpty) return const [];
  final count = r.keepGoing ? maxPeriods : (r.members.length < maxPeriods ? r.members.length : maxPeriods);
  return [for (var i = 0; i < count; i++) periodAt(r, i)];
}

RoundPeriod? _firstFrom(Round r, DateTime today, bool Function(RoundPeriod) test) {
  if (r.members.isEmpty) return null;
  final t = DateTime(today.year, today.month, today.day);
  final limit = r.keepGoing ? 10000 : r.members.length;
  for (var i = 0; i < limit; i++) {
    final p = periodAt(r, i);
    if (!p.date.isBefore(t) && test(p)) return p;
  }
  return null;
}

/// The next contribution due on or after [today]; null when the round is over.
RoundPeriod? nextPeriod(Round r, DateTime today) => _firstFrom(r, today, (_) => true);

/// Your next turn to receive, on or after [today].
RoundPeriod? myPayout(Round r, DateTime today) => _firstFrom(r, today, (p) => p.recipientIndex == r.myIndex);

int payoutCents(Round r) => r.contributionCents * r.members.length;

enum RoundEventType { paid, received, memberPaid }

/// Something that happened in a round: you paid in, you received the pot,
/// or you ticked off another member's payment.
class RoundEvent {
  const RoundEvent({
    required this.id,
    required this.roundId,
    required this.periodIndex,
    required this.type,
    required this.memberIndex,
    required this.amountCents,
    required this.date,
    this.txnId,
  });
  final String id;
  final String roundId;
  final int periodIndex;
  final RoundEventType type;
  final int memberIndex;
  final int amountCents;
  final DateTime date;

  /// The wallet transaction this event logged, if any (so it can be undone).
  final String? txnId;

  Map<String, Object?> toMap() => {
        'id': id,
        'round_id': roundId,
        'period_index': periodIndex,
        'type': type.name,
        'member_index': memberIndex,
        'amount_cents': amountCents,
        'date': _day(date),
        'txn_id': txnId,
      };

  factory RoundEvent.fromMap(Map<String, Object?> m) => RoundEvent(
        id: m['id'] as String,
        roundId: m['round_id'] as String,
        periodIndex: m['period_index'] as int,
        type: RoundEventType.values.byName(m['type'] as String),
        memberIndex: m['member_index'] as int,
        amountCents: m['amount_cents'] as int,
        date: DateTime.parse(m['date'] as String),
        txnId: m['txn_id'] as String?,
      );
}
