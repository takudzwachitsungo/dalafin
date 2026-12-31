import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/auth/auth.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/portfolio.dart';
import 'portfolio.dart';
import 'portfolio_screen.dart' show gainColor;
import 'prices.dart';
import 'share_forms.dart';

/// A counter's closing prices over the last year, when signed in.
final priceHistoryProvider = FutureProvider.family<List<(DateTime, int)>, String>((ref, key) async {
  if (!ref.watch(authProvider).signedIn) return const [];
  final parts = key.split(':');
  try {
    return await ref
        .read(authProvider.notifier)
        .authorized((t) => ref.read(pricesApiProvider).history(t, parts[0], parts[1]));
  } catch (_) {
    return const [];
  }
});

class HoldingScreen extends ConsumerWidget {
  const HoldingScreen({super.key, required this.exchange, required this.symbol});
  final String exchange;
  final String symbol;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = holdingKey(exchange, symbol);
    final h = ref.watch(holdingsProvider).where((x) => holdingKey(x.exchange, x.symbol) == key).firstOrNull;
    final data = ref.watch(portfolioDataProvider).valueOrNull ?? const PortfolioData();
    final history = ref.watch(priceHistoryProvider(key)).valueOrNull ?? const [];
    final today = ref.watch(clockProvider)();
    final currency = currencyForExchange(exchange);
    String money(int c) => formatMoney(c, currency);

    Future<void> remove(String what, Future<void> Function() delete) async {
      final yes = await confirmDialog(context,
          icon: Iconsax.trash_copy, title: 'Delete this $what?', message: 'Your totals will be worked out again.',
          confirmLabel: 'Delete', danger: true);
      if (!yes) return;
      await delete();
      ref.read(dataVersionProvider.notifier).state++;
    }

    final repo = ref.read(portfolioRepositoryProvider);
    final activity = <(DateTime, String, String, Future<void> Function())>[
      for (final l in data.lots.where((l) => l.exchange == exchange && l.symbol == symbol))
        (l.date, 'Bought ${l.shares} at ${formatPrice(l.priceE4, currency)}', l.id, () => repo.deleteLot(l.id)),
      for (final s in data.sales.where((s) => s.exchange == exchange && s.symbol == symbol))
        (s.date, 'Sold ${s.shares} at ${formatPrice(s.priceE4, currency)}', s.id, () => repo.deleteSale(s.id)),
      for (final d in data.dividends.where((d) => d.exchange == exchange && d.symbol == symbol))
        (d.date, 'Dividend ${money(d.amountCents)}', d.id, () => repo.deleteDividend(d.id)),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: ListView(padding: pagePadding(bottom: 28), children: [
          PageHeader(title: symbol, subtitle: h?.name ?? exchange, onBack: () => Navigator.maybePop(context)),
          const SizedBox(height: 16),
          if (h == null)
            Text('You no longer hold $symbol.', style: DT.body)
          else ...[
            DCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${h.shares} shares · $exchange', style: DT.caption),
                const SizedBox(height: 8),
                Text(money(h.valueCents), style: DT.cardNumber),
                const SizedBox(height: 6),
                Text(
                  !h.priced
                      ? 'No price yet. Valued at what you paid; tap Set price.'
                      : '${h.priceTyped ? 'Your price' : (isStale(h.priceDate!, today) ? 'Price from' : 'Close')} '
                          '${shortDay(h.priceDate!)} · ${formatPrice(h.priceE4, currency)} a share',
                  style: DT.caption.copyWith(color: h.priced ? DT.text2 : DT.amber),
                ),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  if (h.dayChangeCents != 0)
                    DChip('${h.dayChangeCents > 0 ? '+' : ''}${money(h.dayChangeCents)} today', color: gainColor(h.dayChangeCents)),
                  DChip('${h.gainCents >= 0 ? '+' : ''}${money(h.gainCents)} (${percentBp(h.gainBp)})', color: gainColor(h.gainCents)),
                  if (h.dividendsCents != 0) DChip('${money(h.dividendsCents)} dividends', color: DT.purple),
                ]),
                const SizedBox(height: 4),
                Text('Paid ${money(h.costCents)} including fees', style: DT.caption),
              ]),
            ),
            if (history.length >= 2) ...[
              const SizedBox(height: 16),
              DCard(
                key: const Key('price_chart'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Closing price · ${shortDay(history.first.$1)} to ${shortDay(history.last.$1)}', style: DT.caption),
                  const SizedBox(height: 10),
                  SpendLine(values: [for (final p in history) p.$2]),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: ActionButton(
                    key: const Key('buy_more_button'),
                    icon: Iconsax.add_copy,
                    label: 'Bought',
                    color: DT.limeInk,
                    onTap: () => showFormSheet<void>(context, BuyForm(exchange: exchange, symbol: symbol))),
              ),
              Expanded(
                child: ActionButton(
                    key: const Key('sell_button'),
                    icon: Iconsax.export_1_copy,
                    label: 'Sold',
                    color: DT.coral,
                    onTap: () => showFormSheet<void>(context, SellForm(holding: h))),
              ),
              Expanded(
                child: ActionButton(
                    key: const Key('dividend_button'),
                    icon: Iconsax.money_recive_copy,
                    label: 'Dividend',
                    color: DT.purple,
                    onTap: () => showFormSheet<void>(context, ShareAmountForm.dividend(holding: h))),
              ),
              Expanded(
                child: ActionButton(
                    key: const Key('set_price_button'),
                    icon: Iconsax.edit_2_copy,
                    label: 'Set price',
                    color: DT.sky,
                    onTap: () => showFormSheet<void>(context, ShareAmountForm.price(holding: h))),
              ),
            ]),
          ],
          if (activity.isNotEmpty) ...[
            const SizedBox(height: 22),
            const SectionHeader('Activity'),
            GroupCard(children: [
              for (final (date, text, id, delete) in activity)
                GroupRow(
                  key: Key('activity_$id'),
                  icon: Iconsax.receipt_item_copy,
                  color: DT.sky,
                  title: text,
                  subtitle: shortDay(date),
                  trailing: IconButton(
                    key: Key('del_$id'),
                    tooltip: 'Delete',
                    icon: Icon(Iconsax.trash_copy, size: 18, color: DT.text3),
                    onPressed: () => remove('entry', delete),
                  ),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}
