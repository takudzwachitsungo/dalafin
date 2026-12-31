import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/money/money.dart';
import '../../core/ui/kit.dart';
import '../../domain/portfolio.dart';
import 'holding_screen.dart';
import 'paste_holdings_screen.dart';
import 'portfolio.dart';
import 'prices.dart';
import 'share_forms.dart';

Color gainColor(int v) => v < 0 ? DT.danger : DT.limeInk;

/// Your ZSE and VFEX shares, valued at the latest closing prices.
class PortfolioScreen extends ConsumerStatefulWidget {
  const PortfolioScreen({super.key});

  @override
  ConsumerState<PortfolioScreen> createState() => _PortfolioScreenState();
}

class _PortfolioScreenState extends ConsumerState<PortfolioScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(pricesProvider.notifier).refreshIfStale());
  }

  @override
  Widget build(BuildContext context) {
    final holdings = ref.watch(holdingsProvider);
    final summary = ref.watch(portfolioSummaryProvider);
    final data = ref.watch(portfolioDataProvider).valueOrNull ?? const PortfolioData();
    final realised = realisedTotal(data.lots, data.sales);
    void buy() => showFormSheet<void>(context, const BuyForm());

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => ref.read(pricesProvider.notifier).refreshIfStale(force: true),
          child: ListView(padding: pagePadding(bottom: 28), children: [
            PageHeader(
              title: 'Shares',
              subtitle: 'ZSE and VFEX at the latest close',
              onBack: () => Navigator.maybePop(context),
              trailing: RoundIconButton(key: const Key('add_buy'), icon: Iconsax.add_copy, tooltip: 'Add shares', onPressed: buy),
            ),
            const SizedBox(height: 16),
            SharesCard(summary: summary),
            const SizedBox(height: 22),
            const SectionHeader('Your counters'),
            if (holdings.isEmpty)
              EmptyState(
                icon: Iconsax.chart_success_copy,
                message: 'Add the shares you hold. Dalafin values them each day at the ZSE and VFEX closing prices.',
                actionKey: const Key('empty_add_buy'),
                actionLabel: 'Add shares',
                onAction: buy,
              )
            else
              for (final h in holdings) ...[_HoldingRow(h), const SizedBox(height: 10)],
            if (holdings.isEmpty) const SizedBox(height: 10),
            GhostButton(
              buttonKey: const Key('paste_list'),
              label: 'Paste a list from your broker',
              icon: Iconsax.clipboard_text_copy,
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const PasteHoldingsScreen())),
            ),
            if (realised != 0) ...[
              const SizedBox(height: 6),
              Text('Gains from sales so far: ${realised > 0 ? '+' : ''}${_mixedNote(data)}${formatCents(realised).replaceFirst(r'$', '')}',
                  style: DT.caption),
            ],
            const SizedBox(height: 18),
            Text(
              'Prices are each exchange\'s closing board, read daily from EFE Securities\' public price sheet. '
              'Dalafin shows what your shares are worth; it doesn\'t give advice on buying or selling.',
              style: DT.caption,
            ),
          ]),
        ),
      ),
    );
  }

  String _mixedNote(PortfolioData d) => d.sales.every((s) => s.exchange == 'VFEX') ? '\$' : '';
}

/// Value, day change and price date; used on the Shares page and the Wallets tab.
class SharesCard extends StatelessWidget {
  const SharesCard({super.key, required this.summary, this.onTap});
  final PortfolioSummary summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final date = s.boardDate;
    return DCard(
      key: const Key('shares_card'),
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconTile(icon: Iconsax.chart_success_copy, color: DT.amber, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Shares', style: DT.section),
              Text(
                date == null
                    ? '${s.count} counter${s.count == 1 ? '' : 's'}'
                    : '${s.stale ? 'Price from' : 'Close'} ${shortDay(date)} · ${s.count} counter${s.count == 1 ? '' : 's'}',
                style: DT.caption.copyWith(color: s.stale ? DT.amber : DT.text2),
              ),
            ]),
          ),
          if (onTap != null) Icon(Iconsax.arrow_right_3_copy, size: 18, color: DT.text3),
        ]),
        const SizedBox(height: 14),
        Text(formatCents(s.valueUsd), style: DT.cardNumber),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          if (s.dayChangeUsd != 0)
            DChip('${s.dayChangeUsd > 0 ? '+' : ''}${formatCents(s.dayChangeUsd)} today', color: gainColor(s.dayChangeUsd)),
          if (s.costUsd != 0)
            DChip('${percentBp(s.gainBp)} overall', color: gainColor(s.gainUsd)),
          if (s.unpriced.isNotEmpty) DChip('No ${s.unpriced.join(', ')} rate yet', color: DT.amber),
        ]),
      ]),
    );
  }
}

class _HoldingRow extends StatelessWidget {
  const _HoldingRow(this.h);
  final Holding h;

  @override
  Widget build(BuildContext context) {
    return DCard(
      key: Key('holding_${h.exchange}_${h.symbol}'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => HoldingScreen(exchange: h.exchange, symbol: h.symbol))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${h.symbol} · ${h.exchange}', style: DT.label),
            const SizedBox(height: 2),
            Text(
              '${h.shares} shares · ${h.name}',
              style: DT.caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ]),
        ),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(formatMoney(h.valueCents, h.currency), style: DT.bodyStrong),
          const SizedBox(height: 2),
          Text(
            !h.priced ? 'No price yet' : '${percentBp(h.gainBp)}${h.priceTyped ? ' · your price' : ''}',
            style: DT.caption.copyWith(color: h.priced ? gainColor(h.gainCents) : DT.amber),
          ),
        ]),
      ]),
    );
  }
}
