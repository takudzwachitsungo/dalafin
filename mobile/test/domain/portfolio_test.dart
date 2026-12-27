import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/portfolio.dart';

final lots = [
  ShareLot(id: 'l1', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 1, 10), shares: 100, priceCents: 1000, feesCents: 100),
  ShareLot(id: 'l2', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 2, 10), shares: 100, priceCents: 1200, feesCents: 0),
];
final sale = ShareSale(id: 's1', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 3, 1), shares: 150, priceCents: 1500, feesCents: 200);

SharePriceQuote quote(int close, {int change = 0, DateTime? on, bool typed = false}) => SharePriceQuote(
    exchange: 'ZSE', symbol: 'DLTA', name: 'Delta', closeCents: close, changeCents: change, changeBp: 0,
    boardDate: on ?? DateTime(2026, 12, 24), typed: typed);

void main() {
  test('fifo_sale_and_realised_gain', () {
    final h = holdingsFrom(lots, [sale], const [], const {}).single;
    expect(h.shares, 50);
    expect(h.costCents, 60000, reason: 'the 50 left come from the second lot');
    // sold: lot 1 (100*10.00 + 1.00 fee) + 50 of lot 2 (50*12.00) = 1601.00
    // proceeds 150*15.00 − 2.00 fee = 2248.00 → realised 647.00
    expect(h.realisedCents, 64700);
  });

  test('value_day_change_and_gain', () {
    final h = holdingsFrom(lots, [sale], const [], {'ZSE:DLTA': quote(1600, change: 50)}).single;
    expect(h.valueCents, 80000);
    expect(h.dayChangeCents, 2500);
    expect(h.gainCents, 20000);
    expect(h.gainBp, 3333);
    expect(h.priced, isTrue);
    expect(h.currency, 'ZWG');
  });

  test('no_price_values_at_cost', () {
    final h = holdingsFrom(lots, const [], const [], const {}).single;
    expect(h.priced, isFalse);
    expect(h.valueCents, h.costCents);
    expect(h.gainCents, 0);
    expect(h.costCents, 100100 + 120000);
  });

  test('typed_price_wins_when_newer', () {
    final fetched = quote(1600, on: DateTime(2026, 12, 24));
    expect(mergeQuote(fetched, TypedPrice(exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 12, 26), priceCents: 1700))!
        .closeCents, 1700);
    expect(mergeQuote(fetched, TypedPrice(exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 12, 20), priceCents: 1700))!
        .closeCents, 1600);
    final onlyTyped = mergeQuote(null, TypedPrice(exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 12, 20), priceCents: 1700))!;
    expect(onlyTyped.typed, isTrue);
    expect(onlyTyped.changeCents, 0);
  });

  test('sell_more_than_held_rejected', () {
    expect(validateSale(lots, const [], 'ZSE', 'DLTA', 201), 'You only have 200 DLTA shares.');
    expect(validateSale(lots, [sale], 'ZSE', 'DLTA', 50), isNull);
    expect(validateSale(lots, const [], 'ZSE', 'DLTA', 0), 'Enter how many shares.');
  });

  test('dividends_counted', () {
    final h = holdingsFrom(lots, const [],
        [Dividend(id: 'd', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 6, 1), amountCents: 750)], const {}).single;
    expect(h.dividendsCents, 750);
  });

  test('fully_sold_counter_disappears_but_keeps_realised', () {
    final all = ShareSale(id: 's2', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 3, 2), shares: 200, priceCents: 1000, feesCents: 0);
    expect(holdingsFrom(lots, [all], const [], const {}), isEmpty);
    expect(realisedTotal(lots, [all]), 200000 - 220100);
  });

  test('stale_after_three_weekdays', () {
    final fri = DateTime(2026, 12, 18);
    expect(isStale(fri, DateTime(2026, 12, 23)), isFalse);
    expect(isStale(fri, DateTime(2026, 12, 24)), isTrue);
    expect(isStale(fri, DateTime(2026, 12, 20)), isFalse, reason: 'weekend days do not count');
  });
}
