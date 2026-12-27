import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/rounds.dart';

Round round({bool keepGoing = false, DateTime? start, RoundFrequency f = RoundFrequency.monthly}) => Round(
      id: 'r',
      name: 'Family round',
      members: const ['Rudo', 'Tendai', 'Me', 'Chipo'],
      myIndex: 2,
      contributionCents: 10000,
      currency: 'USD',
      frequency: f,
      startDate: start ?? DateTime(2027, 1, 5),
      keepGoing: keepGoing,
    );

void main() {
  test('round_schedule_stops_or_repeats', () {
    final once = roundSchedule(round());
    expect(once.map((p) => p.date), [DateTime(2027, 1, 5), DateTime(2027, 2, 5), DateTime(2027, 3, 5), DateTime(2027, 4, 5)]);
    expect(once.map((p) => p.recipientIndex), [0, 1, 2, 3]);
    final again = roundSchedule(round(keepGoing: true), maxPeriods: 8);
    expect(again, hasLength(8));
    expect(again[4].recipientIndex, 0);
    expect(again[4].cycle, 1);
    expect(again[4].date, DateTime(2027, 5, 5));
  });

  test('monthly_round_clamps_to_month_end', () {
    expect(roundSchedule(round(start: DateTime(2027, 1, 31))).map((p) => p.date),
        [DateTime(2027, 1, 31), DateTime(2027, 2, 28), DateTime(2027, 3, 31), DateTime(2027, 4, 30)]);
  });

  test('weekly_and_fortnightly', () {
    expect(roundSchedule(round(f: RoundFrequency.weekly))[1].date, DateTime(2027, 1, 12));
    expect(roundSchedule(round(f: RoundFrequency.fortnightly))[3].date, DateTime(2027, 2, 16));
  });

  test('next_period_and_my_payout', () {
    final r = round();
    expect(nextPeriod(r, DateTime(2027, 2, 10))!.index, 2);
    expect(nextPeriod(r, DateTime(2027, 2, 5))!.index, 1, reason: 'due today still counts');
    expect(nextPeriod(r, DateTime(2027, 4, 6)), isNull, reason: 'finished');
    expect(myPayout(r, DateTime(2026, 12, 27))!.date, DateTime(2027, 3, 5));
    expect(myPayout(r, DateTime(2027, 3, 6)), isNull);
    expect(myPayout(round(keepGoing: true), DateTime(2027, 3, 6))!.date, DateTime(2027, 7, 5));
    expect(payoutCents(r), 40000);
  });

  test('map_round_trip', () {
    final back = Round.fromMap(round(keepGoing: true).toMap());
    expect(back.members, ['Rudo', 'Tendai', 'Me', 'Chipo']);
    expect(back.frequency, RoundFrequency.monthly);
    expect(back.keepGoing, isTrue);
    expect(back.startDate, DateTime(2027, 1, 5));
  });
}
