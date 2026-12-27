import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/money/rates.dart';
import '../../core/providers.dart';
import '../../data/portfolio_repository.dart';
import '../../domain/portfolio.dart';
import 'prices.dart';

final portfolioRepositoryProvider = Provider((ref) => PortfolioRepository(ref.watch(databaseProvider)));

class PortfolioData {
  const PortfolioData({this.lots = const [], this.sales = const [], this.dividends = const [], this.typed = const {}});
  final List<ShareLot> lots;
  final List<ShareSale> sales;
  final List<Dividend> dividends;
  final Map<String, TypedPrice> typed;
}

final portfolioDataProvider = FutureProvider<PortfolioData>((ref) async {
  ref.watch(dataVersionProvider);
  final repo = ref.watch(portfolioRepositoryProvider);
  return PortfolioData(
    lots: await repo.lots(),
    sales: await repo.sales(),
    dividends: await repo.dividends(),
    typed: await repo.typedPrices(),
  );
});

/// Board prices with your typed prices on top.
final shareQuotesProvider = Provider<Map<String, SharePriceQuote>>((ref) {
  final data = ref.watch(portfolioDataProvider).valueOrNull ?? const PortfolioData();
  return quotesWithTyped(ref.watch(pricesProvider), data.typed);
});

final holdingsProvider = Provider<List<Holding>>((ref) {
  final data = ref.watch(portfolioDataProvider).valueOrNull ?? const PortfolioData();
  return holdingsFrom(data.lots, data.sales, data.dividends, ref.watch(shareQuotesProvider));
});

/// Everything you hold, in USD at today's rates. Holdings in a currency with
/// no rate are left out of the totals and named in [unpriced].
class PortfolioSummary {
  const PortfolioSummary({
    required this.valueUsd,
    required this.dayChangeUsd,
    required this.gainUsd,
    required this.costUsd,
    required this.count,
    this.boardDate,
    this.stale = false,
    this.unpriced = const {},
  });
  final int valueUsd;
  final int dayChangeUsd;
  final int gainUsd;
  final int costUsd;
  final int count;
  final DateTime? boardDate;
  final bool stale;
  final Set<String> unpriced;

  int get gainBp => costUsd == 0 ? 0 : (gainUsd * 10000 / costUsd).round();
}

final portfolioSummaryProvider = Provider<PortfolioSummary>((ref) {
  final holdings = ref.watch(holdingsProvider);
  final rates = ref.watch(ratesProvider);
  final board = ref.watch(pricesProvider);
  final today = ref.watch(clockProvider)();
  var value = 0, day = 0, cost = 0;
  final unpriced = <String>{};
  for (final h in holdings) {
    final v = rates.toUsdCents(h.valueCents, h.currency);
    if (v == null) {
      unpriced.add(h.currency);
      continue;
    }
    value += v;
    day += rates.toUsdCents(h.dayChangeCents, h.currency) ?? 0;
    cost += rates.toUsdCents(h.costCents, h.currency) ?? 0;
  }
  final dates = [for (final h in holdings) if (h.priceDate != null && !h.priceTyped) h.priceDate!];
  final newestBoard = board.boards.values.fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
  final shown = dates.isEmpty ? newestBoard : dates.reduce((a, b) => a.isAfter(b) ? a : b);
  return PortfolioSummary(
    valueUsd: value,
    dayChangeUsd: day,
    gainUsd: value - cost,
    costUsd: cost,
    count: holdings.length,
    boardDate: shown,
    stale: shown != null && isStale(shown, today),
    unpriced: unpriced,
  );
});
