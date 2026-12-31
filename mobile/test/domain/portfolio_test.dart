import 'package:dalafin/core/money/money.dart';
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

  test('prices_under_a_cent_keep_their_detail', () {
    final lot = ShareLot(id: 'k', exchange: 'VFEX', symbol: 'KAV', date: DateTime(2026, 11, 18), shares: 400, priceCents: 2, priceE4: 221);
    final q = SharePriceQuote(exchange: 'VFEX', symbol: 'KAV', name: 'Kavango', closeCents: 2, closeE4: 243,
        changeCents: 0, changeBp: 250, boardDate: DateTime(2026, 12, 24));
    final h = holdingsFrom([lot], const [], const [], {'VFEX:KAV': q}).single;
    expect(h.costCents, 884, reason: '400 at 0.0221, not 400 at 0.02');
    expect(h.valueCents, 972);
    expect(h.priceE4, 243);
    expect(h.dayChangeCents, 24, reason: 'a price under 1.00 moves by less than a cent, so use the 2.5%');
  });

  test('prices_without_the_finer_figure_use_cents', () {
    final l = ShareLot.fromMap({'id': 'a', 'exchange': 'ZSE', 'symbol': 'X', 'date': '2026-01-01', 'shares': 3, 'price_cents': 220});
    expect((l.priceE4, l.toMap()['price_e4']), (22000, 22000));
    final t = TypedPrice.fromMap({'exchange': 'ZSE', 'symbol': 'X', 'date': '2026-01-01', 'price_cents': 5, 'price_e4': 512});
    expect(mergeQuote(null, t)!.closeE4, 512);
  });

  test('parse_and_show_prices', () {
    expect([for (final s in ['0.0221', '12', '12.5', '1.23456', 'x', '']) parsePriceE4(s)], [221, 120000, 125000, null, null, null]);
    expect(formatPrice(221, 'USD'), r'$0.0221');
    expect(formatPrice(1100, 'USD'), r'$0.11');
    expect(formatPrice(326995, 'ZWG'), 'ZiG 32.70', reason: 'two decimals from 1.00 up, like the exchange');
    expect(priceText(326995), '32.6995');
    expect(priceText(14000), '1.40');
    expect(centsFromE4(221), 2);
  });

  test('stale_after_three_weekdays', () {
    final fri = DateTime(2026, 12, 18);
    expect(isStale(fri, DateTime(2026, 12, 23)), isFalse);
    expect(isStale(fri, DateTime(2026, 12, 24)), isTrue);
    expect(isStale(fri, DateTime(2026, 12, 20)), isFalse, reason: 'weekend days do not count');
  });
}
