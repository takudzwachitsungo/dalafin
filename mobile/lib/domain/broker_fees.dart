/// What a broker charges on a trade: commission, levies, VAT, stamp duty and tax.
///
/// The charges are set per exchange, not per broker, and come with the fee table the server keeps.
library;

class ShareFees {
  const ShareFees({this.brokers = const [], Map<String, Map<String, int>> rates = const {}}) : _rates = rates;
  final List<String> brokers;

  /// Exchange, then buy or sell, to the total in parts per million.
  final Map<String, Map<String, int>> _rates;

  /// Never throws: a table without readable share fees gives none.
  factory ShareFees.fromJson(Object? json) {
    if (json is! Map) return const ShareFees();
    final rates = <String, Map<String, int>>{};
    final raw = json['rates'];
    if (raw is Map) {
      raw.forEach((exchange, sides) {
        if (exchange is! String || sides is! Map) return;
        for (final side in ['buy', 'sell']) {
          final charges = sides[side];
          if (charges is! List || charges.isEmpty) continue;
          if (charges.any((c) => c is! List || c.length != 2 || c[1] is! int)) continue;
          rates.putIfAbsent(exchange, () => {})[side] = charges.fold(0, (s, c) => s + ((c as List)[1] as int));
        }
      });
    }
    final brokers = json['brokers'];
    return ShareFees(brokers: brokers is List ? brokers.whereType<String>().toList() : const [], rates: rates);
  }

  /// Every charge together, in parts per million of the trade; 0 when unknown.
  int ppm(String exchange, {required bool buying}) => _rates[exchange]?[buying ? 'buy' : 'sell'] ?? 0;

  int feeCents(String exchange, {required bool buying, required int amountCents}) =>
      (amountCents * ppm(exchange, buying: buying) + 500000) ~/ 1000000;
}

/// 16976 as "1.70%".
String percentPpm(int ppm) => '${(ppm / 10000).toStringAsFixed(2)}%';
