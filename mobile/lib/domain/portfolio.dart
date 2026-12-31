/// Share portfolio maths: FIFO lots, realised and unrealised gains, dividends.
///
/// Money is integer minor units in the counter's own currency: ZSE prices are
/// ZiG cents, VFEX prices are USD cents. Prices also come in 1/10,000 of a ZiG
/// or dollar (`E4`), because many counters trade under 5 cents.
library;

String currencyForExchange(String exchange) => exchange == 'VFEX' ? 'USD' : 'ZWG';

String holdingKey(String exchange, String symbol) => '$exchange:$symbol';

/// What [shares] are worth at [priceE4], in cents.
int sharesValueCents(int shares, int priceE4) => (shares * priceE4 + 50) ~/ 100;

/// A price in 1/10,000 rounded to cents.
int centsFromE4(int e4) => (e4 + 50) ~/ 100;

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class ShareLot {
  const ShareLot({
    required this.id,
    required this.exchange,
    required this.symbol,
    required this.date,
    required this.shares,
    required this.priceCents,
    int? priceE4,
    this.feesCents = 0,
  }) : priceE4 = priceE4 ?? priceCents * 100;
  final String id;
  final String exchange;
  final String symbol;
  final DateTime date;
  final int shares;
  final int priceCents;
  final int priceE4;
  final int feesCents;

  Map<String, Object?> toMap() => {
        'id': id, 'exchange': exchange, 'symbol': symbol, 'date': _day(date),
        'shares': shares, 'price_cents': priceCents, 'price_e4': priceE4, 'fees_cents': feesCents,
      };

  factory ShareLot.fromMap(Map<String, Object?> m) => ShareLot(
        id: m['id'] as String,
        exchange: m['exchange'] as String,
        symbol: m['symbol'] as String,
        date: DateTime.parse(m['date'] as String),
        shares: m['shares'] as int,
        priceCents: m['price_cents'] as int,
        priceE4: m['price_e4'] as int?,
        feesCents: m['fees_cents'] as int? ?? 0,
      );
}

class ShareSale {
  const ShareSale({
    required this.id,
    required this.exchange,
    required this.symbol,
    required this.date,
    required this.shares,
    required this.priceCents,
    int? priceE4,
    this.feesCents = 0,
  }) : priceE4 = priceE4 ?? priceCents * 100;
  final String id;
  final String exchange;
  final String symbol;
  final DateTime date;
  final int shares;
  final int priceCents;
  final int priceE4;
  final int feesCents;

  Map<String, Object?> toMap() => {
        'id': id, 'exchange': exchange, 'symbol': symbol, 'date': _day(date),
        'shares': shares, 'price_cents': priceCents, 'price_e4': priceE4, 'fees_cents': feesCents,
      };

  factory ShareSale.fromMap(Map<String, Object?> m) => ShareSale(
        id: m['id'] as String,
        exchange: m['exchange'] as String,
        symbol: m['symbol'] as String,
        date: DateTime.parse(m['date'] as String),
        shares: m['shares'] as int,
        priceCents: m['price_cents'] as int,
        priceE4: m['price_e4'] as int?,
        feesCents: m['fees_cents'] as int? ?? 0,
      );
}

class Dividend {
  const Dividend({
    required this.id,
    required this.exchange,
    required this.symbol,
    required this.date,
    required this.amountCents,
  });
  final String id;
  final String exchange;
  final String symbol;
  final DateTime date;
  final int amountCents;

  Map<String, Object?> toMap() => {
        'id': id, 'exchange': exchange, 'symbol': symbol, 'date': _day(date), 'amount_cents': amountCents,
      };

  factory Dividend.fromMap(Map<String, Object?> m) => Dividend(
        id: m['id'] as String,
        exchange: m['exchange'] as String,
        symbol: m['symbol'] as String,
        date: DateTime.parse(m['date'] as String),
        amountCents: m['amount_cents'] as int,
      );
}

/// A price you typed yourself, e.g. from your broker's statement.
class TypedPrice {
  const TypedPrice(
      {required this.exchange, required this.symbol, required this.date, required this.priceCents, int? priceE4})
      : priceE4 = priceE4 ?? priceCents * 100;
  final String exchange;
  final String symbol;
  final DateTime date;
  final int priceCents;
  final int priceE4;

  Map<String, Object?> toMap() =>
      {'exchange': exchange, 'symbol': symbol, 'date': _day(date), 'price_cents': priceCents, 'price_e4': priceE4};

  factory TypedPrice.fromMap(Map<String, Object?> m) => TypedPrice(
        exchange: m['exchange'] as String,
        symbol: m['symbol'] as String,
        date: DateTime.parse(m['date'] as String),
        priceCents: m['price_cents'] as int,
        priceE4: m['price_e4'] as int?,
      );
}

class SharePriceQuote {
  const SharePriceQuote({
    required this.exchange,
    required this.symbol,
    required this.name,
    required this.closeCents,
    int? closeE4,
    required this.changeCents,
    required this.changeBp,
    required this.boardDate,
    this.typed = false,
  }) : closeE4 = closeE4 ?? closeCents * 100;
  final String exchange;
  final String symbol;
  final String name;
  final int closeCents;
  final int closeE4;
  final int changeCents;
  final int changeBp;
  final DateTime boardDate;
  final bool typed;
}

/// The typed price wins when it is as new as the fetched board or newer.
SharePriceQuote? mergeQuote(SharePriceQuote? fetched, TypedPrice? typed) {
  if (typed == null) return fetched;
  if (fetched != null && typed.date.isBefore(fetched.boardDate)) return fetched;
  return SharePriceQuote(
    exchange: typed.exchange,
    symbol: typed.symbol,
    name: fetched?.name ?? typed.symbol,
    closeCents: typed.priceCents,
    closeE4: typed.priceE4,
    changeCents: 0,
    changeBp: 0,
    boardDate: typed.date,
    typed: true,
  );
}

/// Today's move for [shares]. Under 1.00 a price moves by fractions of a cent, so it is worked out
/// from the percentage instead.
int _dayChange(int shares, SharePriceQuote q) {
  if (q.closeE4 >= 10000 || q.changeBp <= -10000) return shares * q.changeCents;
  return (shares * q.closeE4 * q.changeBp / (100 * (10000 + q.changeBp))).round();
}

class Holding {
  const Holding({
    required this.exchange,
    required this.symbol,
    required this.name,
    required this.shares,
    required this.costCents,
    required this.valueCents,
    required this.dayChangeCents,
    required this.realisedCents,
    required this.dividendsCents,
    required this.priced,
    this.priceE4 = 0,
    this.priceDate,
    this.priceTyped = false,
  });
  final String exchange;
  final String symbol;
  final String name;
  final int shares;
  final int costCents;
  final int valueCents;
  final int dayChangeCents;
  final int realisedCents;
  final int dividendsCents;
  final bool priced;

  /// The price it is valued at, in 1/10,000; 0 when not [priced].
  final int priceE4;
  final DateTime? priceDate;
  final bool priceTyped;

  String get currency => currencyForExchange(exchange);
  int get gainCents => valueCents - costCents;
  int get gainBp => costCents == 0 ? 0 : (gainCents * 10000 / costCents).round();
}

class _Open {
  _Open(this.shares, this.feeLeft, this.priceE4);
  int shares;
  int feeLeft;
  final int priceE4;
}

class _Book {
  final open = <_Open>[];
  int realised = 0;
  int dividends = 0;

  int get shares => open.fold(0, (s, l) => s + l.shares);
  int get cost => open.fold(0, (s, l) => s + sharesValueCents(l.shares, l.priceE4) + l.feeLeft);
}

Map<String, _Book> _books(List<ShareLot> lots, List<ShareSale> sales, List<Dividend> dividends) {
  final books = <String, _Book>{};
  final events = <(DateTime, int, Object)>[
    for (final l in lots) (l.date, 0, l),
    for (final s in sales) (s.date, 1, s),
  ]..sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2); // same day: buys before sells
    });
  for (final (_, _, e) in events) {
    if (e is ShareLot) {
      books.putIfAbsent(holdingKey(e.exchange, e.symbol), _Book.new).open.add(_Open(e.shares, e.feesCents, e.priceE4));
    } else if (e is ShareSale) {
      final b = books.putIfAbsent(holdingKey(e.exchange, e.symbol), _Book.new);
      var left = e.shares;
      var costSold = 0;
      while (left > 0 && b.open.isNotEmpty) {
        final lot = b.open.first;
        final take = left < lot.shares ? left : lot.shares;
        final fee = take == lot.shares ? lot.feeLeft : (lot.feeLeft * take / lot.shares).round();
        costSold += sharesValueCents(take, lot.priceE4) + fee;
        lot.shares -= take;
        lot.feeLeft -= fee;
        left -= take;
        if (lot.shares == 0) b.open.removeAt(0);
      }
      b.realised += sharesValueCents(e.shares, e.priceE4) - e.feesCents - costSold;
    }
  }
  for (final d in dividends) {
    books.putIfAbsent(holdingKey(d.exchange, d.symbol), _Book.new).dividends += d.amountCents;
  }
  return books;
}

/// Counters you still hold, valued at [prices] (keyed by [holdingKey]).
/// A counter with no price is valued at cost and marked not priced.
List<Holding> holdingsFrom(
  List<ShareLot> lots,
  List<ShareSale> sales,
  List<Dividend> dividends,
  Map<String, SharePriceQuote> prices,
) {
  final out = <Holding>[];
  _books(lots, sales, dividends).forEach((key, b) {
    final shares = b.shares;
    if (shares <= 0) return;
    final parts = key.split(':');
    final q = prices[key];
    final cost = b.cost;
    out.add(Holding(
      exchange: parts[0],
      symbol: parts[1],
      name: q?.name ?? parts[1],
      shares: shares,
      costCents: cost,
      valueCents: q == null ? cost : sharesValueCents(shares, q.closeE4),
      dayChangeCents: q == null ? 0 : _dayChange(shares, q),
      realisedCents: b.realised,
      dividendsCents: b.dividends,
      priced: q != null,
      priceE4: q?.closeE4 ?? 0,
      priceDate: q?.boardDate,
      priceTyped: q?.typed ?? false,
    ));
  });
  out.sort((a, b) => holdingKey(a.exchange, a.symbol).compareTo(holdingKey(b.exchange, b.symbol)));
  return out;
}

/// Realised gain across every counter, including ones you have sold out of.
int realisedTotal(List<ShareLot> lots, List<ShareSale> sales) =>
    _books(lots, sales, const []).values.fold(0, (s, b) => s + b.realised);

/// An error to show, or null when the sale is fine.
String? validateSale(List<ShareLot> lots, List<ShareSale> sales, String exchange, String symbol, int shares) {
  if (shares <= 0) return 'Enter how many shares.';
  final held = _books(lots, sales, const [])[holdingKey(exchange, symbol)]?.shares ?? 0;
  if (shares > held) return 'You only have $held $symbol shares.';
  return null;
}

/// A board is stale when more than 3 weekdays have passed since it.
bool isStale(DateTime boardDate, DateTime today) {
  var d = DateTime(boardDate.year, boardDate.month, boardDate.day);
  final end = DateTime(today.year, today.month, today.day);
  var weekdays = 0;
  while (d.isBefore(end)) {
    d = DateTime(d.year, d.month, d.day + 1);
    if (d.weekday <= DateTime.friday) weekdays++;
  }
  return weekdays > 3;
}
