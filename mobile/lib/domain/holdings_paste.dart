/// Reads a holdings list copied from a broker's website or app.
library;

import 'dart:math' as math;
import 'portfolio.dart';

/// One counter from the list.
class PastedHolding {
  const PastedHolding(
      {required this.exchange,
      required this.symbol,
      required this.name,
      required this.shares,
      required this.priceE4,
      this.date});
  final String exchange;
  final String symbol;
  final String name;
  final int shares;

  /// The list's price in 1/10,000; 0 when it shows none.
  final int priceE4;

  /// The date beside it, when there is one and it isn't in the future.
  final DateTime? date;

  String get key => holdingKey(exchange, symbol);

  @override
  String toString() => '$exchange:$symbol "$name" $shares @ $priceE4 on $date';
}

class ParsedPaste {
  const ParsedPaste(this.items, this.unread);
  final List<PastedHolding> items;

  /// Rows that look like holdings but couldn't be read.
  final int unread;
}

const _money = r'(ZWG|ZiG|ZWL|US\$|USD|\$)?\s*([\d,]*\d(?:\.\d+)?)';

/// Words lists put in the type column. Neither these nor a currency is ever a counter's symbol.
const _types = 'EQUITY|EQUITIES|ETF|REIT|SHARES?|ORDINARY|ORD|COMMON|PREFERENCE|STOCK|BDR|UNITS?|EXCHANGE|TRADED|FUND';

/// Symbol, type, date or dash (sometimes), price, quantity, value (sometimes). Cells may be split by
/// spaces, tabs or new lines.
final _row = RegExp(
    '(?<![\\w.&-])(?!(?:$_types|ZWG|ZiG|ZWL|USD|US)(?![\\w&-]))'
    r'([A-Z][A-Z0-9&-]*)(\.(?:ZW|VX|BX))?\s+'
    '(?:(?:$_types|@[\\d?-]+@|[-–—])\\s+)*'
    '$_money'
    r'\s+([\d,]*\d(?:\.0+)?)(?![\d.,])'
    '(?:\\s+$_money(?![\\d.,]))?',
    caseSensitive: false);

final _numericDate = RegExp(r'(\d{1,4})[/-](\d{1,2})[/-](\d{1,4})(?:,?\s+\d{1,2}:\d{2}(?::\d{2})?(?:\s*[AP]M\b)?)?', caseSensitive: false);
final _amPm = RegExp(r'\d\s*[AP]M\b', caseSensitive: false);
final _wordDate = RegExp(r'\b(\d{1,2})[ -](Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*[ ,-]+(\d{4})\b', caseSensitive: false);
final _marker = RegExp(r'@(\d{4}-\d{2}-\d{2}|\?)@');
const _monthNames = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
const _headings = {'company', 'symbol', 'type', 'price', 'quantity', 'value', 'name', 'counter', 'shares', 'qty', 'date'};

/// Reads [text]. [board] (keyed by [holdingKey]) settles symbols the list writes differently.
ParsedPaste parseHoldings(String text, Map<String, SharePriceQuote> board, DateTime today) {
  final marked = _markDates(text, DateTime(today.year, today.month, today.day));
  final items = <PastedHolding>[];
  var unread = 0;
  var end = 0;
  for (final m in _row.allMatches(marked)) {
    if (m.start < end) continue; // the rest of a row already counted as unread
    final before = marked.substring(end, m.start);
    end = m.end;
    if (_outOfStep(m)) {
      final eol = marked.indexOf('\n', m.end);
      end = eol < 0 ? marked.length : eol;
      unread += math.max(1, _looksLikeRows(before));
      continue;
    }
    final skipped = _looksLikeRows(before);
    unread += skipped;
    // A symbol was passed over to get here, so this word is part of that row and not a counter.
    if (skipped > 0 && m[2] == null) continue;
    final symbol = m[1]!.toUpperCase();
    final exchange = _exchange(m[3] ?? m[6], m[2], symbol, board);
    final shares = _number(m[5]!).round();
    if (exchange == null || shares <= 0) {
      if (m[2] != null || m[3] != null) unread++;
      continue;
    }
    final name = _nameIn(before);
    final known = board[holdingKey(exchange, symbol)] ?? _byName(name, exchange, board);
    final date = _marker.allMatches('$before ${m[0]}').lastOrNull?[1];
    items.add(PastedHolding(
      exchange: exchange,
      symbol: known?.symbol ?? symbol,
      name: name.isNotEmpty ? name : (known?.name ?? symbol),
      shares: shares,
      priceE4: _priceE4(m[4]!, m[7], shares),
      date: date == null || date == '?' ? null : DateTime.parse(date),
    ));
  }
  return ParsedPaste(items, unread + _looksLikeRows(marked.substring(end)));
}

/// The numbers can't be price, quantity, value: "1 500" written with a space, or the quantity first.
bool _outOfStep(RegExpMatch m) {
  if (m[3] == null && !m[4]!.contains('.') && m[5]!.contains('.')) return true;
  if (m[7] == null || m[6] != null) return false;
  final shares = _number(m[5]!);
  return (_number(m[4]!) * shares - _number(m[7]!)).abs() > 0.005 * shares + 0.01;
}

double _number(String s) => double.parse(s.replaceAll(',', ''));

/// Value ÷ quantity when it rounds to the price shown, else the price shown.
int _priceE4(String price, String? value, int shares) {
  final shown = _number(price);
  if (value != null) {
    final exact = _number(value) / shares;
    if ((exact - shown).abs() <= 0.005 + 1e-9) return (exact * 10000).round();
  }
  return (shown * 10000).round();
}

/// The money on the line says most (Old Mutual is OMU.zw but trades in dollars), then the symbol's
/// ending, then where the board lists it.
String? _exchange(String? currency, String? suffix, String symbol, Map<String, SharePriceQuote> board) {
  if (currency != null) return currency.toUpperCase().startsWith('Z') ? 'ZSE' : 'VFEX';
  if (suffix != null) return suffix.toUpperCase() == '.ZW' ? 'ZSE' : 'VFEX';
  for (final e in ['ZSE', 'VFEX']) {
    if (board.containsKey(holdingKey(e, symbol))) return e;
  }
  return null;
}

/// The last line of [before] that isn't a date or a column heading.
String _nameIn(String before) {
  for (final line in before.split(RegExp(r'[\r\n]+')).reversed) {
    final t = line.replaceAll(_marker, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) continue;
    if (t.toLowerCase().split(' ').every(_headings.contains)) return '';
    return t;
  }
  return '';
}

int _looksLikeRows(String text) {
  final symbols = RegExp(r'\w\.(ZW|VX|BX)\b', caseSensitive: false).allMatches(text).length;
  if (symbols > 0) return symbols;
  return RegExp(r'(ZWG|ZiG|USD|\$)\s*\d', caseSensitive: false).hasMatch(text) ? 1 : 0;
}

const _filler = {'limited', 'ltd', 'plc', 'pvt', 'private', 'holdings', 'company', 'corporation', 'group', 'the', 'and', 'co'};

Set<String> _words(String name) => name
    .toLowerCase()
    .replaceAll('exchange traded fund', 'etf')
    .split(RegExp(r'[^a-z0-9]+'))
    .where((w) => w.isNotEmpty && !_filler.contains(w))
    .toSet();

/// The one counter on [exchange] whose name is nearly the same.
SharePriceQuote? _byName(String name, String exchange, Map<String, SharePriceQuote> board) {
  final want = _words(name);
  if (want.isEmpty) return null;
  SharePriceQuote? best;
  var bestScore = 0.0;
  var tied = false;
  for (final q in board.values) {
    if (q.exchange != exchange) continue;
    final have = _words(q.name);
    final score = want.intersection(have).length / want.union(have).length;
    if (score > bestScore) {
      (best, bestScore, tied) = (q, score, false);
    } else if (score == bestScore && score > 0) {
      tied = true;
    }
  }
  return bestScore >= 0.6 && !tied ? best : null;
}

/// Replaces each date (and its time) with @yyyy-mm-dd@, or @?@ when it is impossible or in the future.
String _markDates(String text, DateTime today) {
  // The whole list writes dates one way: 12/23 means month first, 23/12 day first. When none says,
  // "AM/PM" lists are month first and the rest day first.
  var monthFirst = _amPm.hasMatch(text);
  for (final m in _numericDate.allMatches(text)) {
    if (m[1]!.length == 4) continue;
    if (int.parse(m[1]!) > 12) {
      monthFirst = false;
      break;
    }
    if (int.parse(m[2]!) > 12) {
      monthFirst = true;
      break;
    }
  }
  String mark(int y, int mo, int d) {
    final date = DateTime(y, mo, d);
    if (date.month != mo || date.day != d || date.isAfter(today) || y < 1990) return ' @?@ ';
    return ' @${date.toIso8601String().substring(0, 10)}@ ';
  }

  return text.replaceAllMapped(_numericDate, (m) {
    final (a, b, c) = (int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    if (m[1]!.length == 4) return mark(a, b, c);
    final year = m[3]!.length <= 2 ? 2000 + c : c;
    return monthFirst ? mark(year, a, b) : mark(year, b, a);
  }).replaceAllMapped(_wordDate,
      (m) => mark(int.parse(m[3]!), _monthNames.indexOf(m[2]!.toLowerCase()) + 1, int.parse(m[1]!)));
}
