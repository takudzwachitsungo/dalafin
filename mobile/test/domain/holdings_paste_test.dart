import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/holdings_paste.dart';
import 'package:dalafin/domain/portfolio.dart';

SharePriceQuote q(String ex, String sym, String name) => SharePriceQuote(
    exchange: ex, symbol: sym, name: name, closeCents: 10, changeCents: 0, changeBp: 0, boardDate: DateTime(2026, 12, 24));

final board = {
  for (final x in [
    q('ZSE', 'DLTA', 'Delta Corporation Limited'),
    q('VFEX', 'KAV', 'Kavango Resources PLC'),
    q('VFEX', 'FMGW', 'First Mutual Wealth Gold ETF'),
    q('VFEX', 'FCA', 'First Capital Bank Limited'),
  ])
    holdingKey(x.exchange, x.symbol): x
};

final today = DateTime(2026, 12, 31);
ParsedPaste read(String t) => parseHoldings(t, board, today);

void main() {
  const spaced = '''
Company    Symbol    Type    Price    Quantity    Value
Delta Corporation Limited
12/23/2026 11:13:04 AM
DLTA.ZW    EQUITY    ZWG 31.13    1,200    ZWG 37,358.76
Zimbabwe Stock Exchange Holdings Limited
12/2/2026 10:35:04 AM
ZSEH.zw    EQUITY    ZWG 4.15    50    ZWG 207.50
''';

  test('reads_a_brokers_table', () {
    final p = read(spaced);
    expect(p.unread, 0);
    expect(p.items.length, 2);
    final d = p.items.first;
    expect((d.exchange, d.symbol, d.name, d.shares), ('ZSE', 'DLTA', 'Delta Corporation Limited', 1200));
    expect(d.priceE4, 311323, reason: '37,358.76 ÷ 1,200, which is still 31.13');
    expect(d.date, DateTime(2026, 12, 23));
    expect(p.items.last.date, DateTime(2026, 12, 2), reason: '12/23 shows the month comes first');
    expect((p.items.last.symbol, p.items.last.name), ('ZSEH', 'Zimbabwe Stock Exchange Holdings Limited'));
  });

  test('tabs_windows_line_ends_and_one_cell_per_line_read_the_same', () {
    final want = [for (final i in read(spaced).items) i.toString()];
    expect([for (final i in read(spaced.replaceAll('    ', '\t').replaceAll('\n', '\r\n')).items) i.toString()], want);
    expect([for (final i in read(spaced.replaceAll('    ', '\n')).items) i.toString()], want);
    expect([for (final i in read(spaced.replaceAll('    ', '\u00a0\u00a0')).items) i.toString()], want);
  });

  test('dollar_lists_are_vfex_and_small_prices_come_from_the_value', () {
    final p = read(r'''
Kavango Resources Plc
11/18/2026 9:59:03 AM
KAV.VX    EQUITY    $0.02    1000    $22.10
Dangote BDR
12/11/2026 10:55:45 AM
DANREF-BDR    EQUITY    $0.00    30    $0.00
''');
    expect(p.items.map((i) => (i.exchange, i.symbol, i.shares, i.priceE4)),
        [('VFEX', 'KAV', 1000, 221), ('VFEX', 'DANREF-BDR', 30, 0)]);
  });

  test('a_different_symbol_is_matched_by_name', () {
    final p = read(r'''
First Mutual Wealth Gold Exchange Traded Fund
FMWG.VX    EQUITY    $0.11    60    $6.60
''');
    expect((p.items.single.symbol, p.items.single.date), ('FMGW', null));
  });

  test('a_name_that_only_shares_a_word_is_left_alone', () {
    expect(read('First Something Limited\nFSL.VX EQUITY \$1.00 5 \$5.00').items.single.symbol, 'FSL');
  });

  test('value_that_does_not_fit_the_price_is_ignored', () {
    expect(read('Delta\nDLTA.ZW EQUITY ZWG 31.13 10 ZWG 500.00').items.single.priceE4, 311300);
  });

  test('one_line_rows_without_type_or_value', () {
    final p = read('Delta Corporation Limited DLTA.ZW ZiG 30.00 10\nKavango Resources KAV 0.02 500 10.00');
    expect(p.items.map((i) => (i.exchange, i.symbol, i.shares)), [('ZSE', 'DLTA', 10), ('VFEX', 'KAV', 500)]);
  });

  test('currency_beats_the_suffix', () {
    expect(read(r'Old Mutual OMU.zw EQUITY $0.87 10 $8.70').items.single.exchange, 'VFEX');
  });

  test('day_first_dates_and_future_dates', () {
    expect(read('Delta\n23/11/2026\nDLTA.ZW ZWG 1.00 1 ZWG 1.00').items.single.date, DateTime(2026, 11, 23));
    expect(read('Delta\n4/11/2026\nDLTA.ZW ZWG 1.00 1 ZWG 1.00').items.single.date, DateTime(2026, 11, 4), reason: 'day first here');
    expect(read('Delta\n4/11/2027\nDLTA.ZW ZWG 1.00 1 ZWG 1.00').items.single.date, isNull);
    expect(read('Delta\n31/2/2026\nDLTA.ZW ZWG 1.00 1 ZWG 1.00').items.single.date, isNull);
  });

  test('half_a_table_and_nonsense', () {
    final half = read('Delta Corporation Limited\n12/23/2026 11:13:04 AM\nDLTA.ZW    EQUITY    ZWG 31.13');
    expect((half.items.length, half.unread), (0, 1));
    expect((read('hello there').items.length, read('').unread, read('call me on 0771 000 000').items.length), (0, 0, 0));
    expect(read('DLTA.ZW EQUITY ZWG 1.00 0 ZWG 0.00').items, isEmpty, reason: 'no shares');
  });

  test('extra_columns_between_symbol_and_price', () {
    for (final row in [
      'DLTA.ZW\t-\tZWG 31.00\t100\tZWG 3,100.00',
      'DLTA.ZW 23/12/2026 ZWG 31.00 100 ZWG 3,100.00',
      'DLTA.ZW Ordinary Shares ZWG 31.00 100 ZWG 3,100.00',
      'DLTA.ZW Exchange Traded Fund ZWG 31.00 100 ZWG 3,100.00',
    ]) {
      final p = read('Delta Corporation Limited\n$row');
      expect(p.items.map((i) => (i.symbol, i.shares, i.priceE4)), [('DLTA', 100, 310000)], reason: row);
      expect(p.unread, 0, reason: row);
    }
    expect(read('Delta\nDLTA.ZW 23/12/2026 ZWG 31.00 100 ZWG 3,100.00').items.single.date, DateTime(2026, 12, 23));
  });

  test('rows_it_cannot_follow_are_counted_not_guessed', () {
    for (final row in [
      'DLTA.ZW Main Board ZWG 31.00 100 ZWG 3,100.00',
      'DLTA.ZW EQUITY ZWG 31.00 1 500 ZWG 46 500.00',
      'DLTA.ZW EQUITY ZWG 1 200.00 50 ZWG 60 000.00',
      'DLTA.ZW 100 ZWG 31.00 ZWG 3,100.00',
      'DLTA.ZW 100 31.00 3,100.00',
    ]) {
      final p = read('Delta Corporation Limited\n$row\nKavango Resources Plc\nKAV.VX EQUITY \$0.02 500 \$11.05');
      expect(p.items.map((i) => (i.symbol, i.shares)), [('KAV', 500)], reason: row);
      expect(p.items.single.name, 'Kavango Resources Plc', reason: row);
      expect(p.unread, 1, reason: row);
    }
  });

}
