import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/portfolio.dart';
import 'portfolio.dart';
import 'prices.dart';

int? _cents(TextEditingController c) => c.text.trim().isEmpty ? null : parseToCents(c.text.trim());
int? _whole(TextEditingController c) => int.tryParse(c.text.trim().replaceAll(',', ''));
String _prefix(String currency) => currency == 'USD' ? '\$ ' : 'ZiG ';

Future<void> _bump(WidgetRef ref) async => ref.read(dataVersionProvider.notifier).state++;

/// Record shares you bought.
class BuyForm extends ConsumerStatefulWidget {
  const BuyForm({super.key, this.exchange, this.symbol});
  final String? exchange;
  final String? symbol;

  @override
  ConsumerState<BuyForm> createState() => _BuyFormState();
}

class _BuyFormState extends ConsumerState<BuyForm> {
  late String _exchange = widget.exchange ?? 'ZSE';
  late final _symbol = TextEditingController(text: widget.symbol ?? '');
  final _shares = TextEditingController();
  final _price = TextEditingController();
  final _fees = TextEditingController();

  @override
  void dispose() {
    for (final c in [_symbol, _shares, _price, _fees]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(pricesProvider);
    final query = _symbol.text.trim().toUpperCase();
    final picks = [
      for (final q in board.quotes.values)
        if (q.exchange == _exchange &&
            query.isNotEmpty &&
            q.symbol != query &&
            (q.symbol.startsWith(query) || q.name.toUpperCase().contains(query)))
          q
    ]..sort((a, b) => a.symbol.compareTo(b.symbol));
    final currency = currencyForExchange(_exchange);
    final shares = _whole(_shares);
    final price = _cents(_price);
    final fees = _fees.text.trim().isEmpty ? 0 : _cents(_fees);
    final valid = query.isNotEmpty && shares != null && shares > 0 && price != null && price > 0 && fees != null;
    final known = board.quotes[holdingKey(_exchange, query)];
    return FormSheet(
      title: 'Add shares you bought',
      icon: Iconsax.chart_success_copy,
      submitLabel: 'Save',
      submitKey: const Key('buy_save'),
      onSubmit: valid
          ? () async {
              await ref.read(portfolioRepositoryProvider).addLot(ShareLot(
                    id: const Uuid().v4(),
                    exchange: _exchange,
                    symbol: query,
                    date: ref.read(clockProvider)(),
                    shares: shares,
                    priceCents: price,
                    feesCents: fees,
                  ));
              await _bump(ref);
              if (context.mounted) Navigator.pop(context);
            }
          : null,
      children: [
        ChoiceChips<String>(
          label: 'Exchange',
          keyPrefix: 'buy_exchange',
          options: const [('ZSE', 'ZSE (ZiG)', 'zse'), ('VFEX', 'VFEX (USD)', 'vfex')],
          selected: _exchange,
          onChanged: (v) => setState(() => _exchange = v),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DTextField(
            key: const Key('buy_symbol'),
            controller: _symbol,
            label: 'Counter',
            hint: _exchange == 'ZSE' ? 'DLTA, ECO, CBZ…' : 'CMC, INN, SIM…',
            onChanged: (_) => setState(() {}),
          ),
          if (known != null) ...[
            const SizedBox(height: 6),
            Text('${known.name} · close ${formatMoney(known.closeCents, currency)} on ${shortDay(known.boardDate)}',
                style: DT.caption),
          ],
          if (picks.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final q in picks.take(6))
                SelectPill(
                  key: Key('buy_pick_${q.symbol}'),
                  label: q.symbol,
                  selected: false,
                  onTap: () => setState(() {
                    _symbol.text = q.symbol;
                    if (_price.text.trim().isEmpty) _price.text = (q.closeCents / 100).toStringAsFixed(2);
                  }),
                ),
            ]),
          ],
        ]),
        DTextField(
          key: const Key('buy_shares'),
          controller: _shares,
          label: 'Number of shares',
          hint: '100',
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
        ),
        DTextField(
          key: const Key('buy_price'),
          controller: _price,
          label: 'Price per share',
          hint: '0.00',
          prefix: _prefix(currency),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        DTextField(
          key: const Key('buy_fees'),
          controller: _fees,
          label: 'Broker fees and charges (total)',
          hint: '0.00',
          prefix: _prefix(currency),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}

/// Record shares you sold.
class SellForm extends ConsumerStatefulWidget {
  const SellForm({super.key, required this.holding});
  final Holding holding;

  @override
  ConsumerState<SellForm> createState() => _SellFormState();
}

class _SellFormState extends ConsumerState<SellForm> {
  final _shares = TextEditingController();
  final _price = TextEditingController();
  final _fees = TextEditingController();

  @override
  void dispose() {
    for (final c in [_shares, _price, _fees]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.holding;
    final data = ref.watch(portfolioDataProvider).valueOrNull ?? const PortfolioData();
    final shares = _whole(_shares);
    final price = _cents(_price);
    final fees = _fees.text.trim().isEmpty ? 0 : _cents(_fees);
    final error = _shares.text.trim().isEmpty ? null : validateSale(data.lots, data.sales, h.exchange, h.symbol, shares ?? 0);
    final valid = shares != null && error == null && price != null && price > 0 && fees != null;
    return FormSheet(
      title: 'Sell ${h.symbol}',
      icon: Iconsax.export_1_copy,
      submitLabel: 'Save sale',
      submitKey: const Key('sell_save'),
      onSubmit: valid
          ? () async {
              await ref.read(portfolioRepositoryProvider).addSale(ShareSale(
                    id: const Uuid().v4(),
                    exchange: h.exchange,
                    symbol: h.symbol,
                    date: ref.read(clockProvider)(),
                    shares: shares,
                    priceCents: price,
                    feesCents: fees,
                  ));
              await _bump(ref);
              if (context.mounted) Navigator.pop(context);
            }
          : null,
      children: [
        DTextField(
          key: const Key('sell_shares'),
          controller: _shares,
          label: 'Shares sold (you have ${h.shares})',
          keyboardType: TextInputType.number,
          errorText: error,
          onChanged: (_) => setState(() {}),
        ),
        DTextField(
          key: const Key('sell_price'),
          controller: _price,
          label: 'Price per share',
          hint: '0.00',
          prefix: _prefix(h.currency),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        DTextField(
          key: const Key('sell_fees'),
          controller: _fees,
          label: 'Broker fees and charges (total)',
          hint: '0.00',
          prefix: _prefix(h.currency),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}

/// A single amount for a counter: a dividend received, or a price you know.
class ShareAmountForm extends ConsumerStatefulWidget {
  const ShareAmountForm.dividend({super.key, required this.holding}) : price = false;
  const ShareAmountForm.price({super.key, required this.holding}) : price = true;
  final Holding holding;
  final bool price;

  @override
  ConsumerState<ShareAmountForm> createState() => _ShareAmountFormState();
}

class _ShareAmountFormState extends ConsumerState<ShareAmountForm> {
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.holding;
    final cents = _cents(_amount);
    final valid = cents != null && cents > 0;
    return FormSheet(
      title: widget.price ? 'Price for ${h.symbol}' : 'Dividend from ${h.symbol}',
      icon: widget.price ? Iconsax.edit_2_copy : Iconsax.money_recive_copy,
      submitLabel: 'Save',
      submitKey: Key(widget.price ? 'price_save' : 'div_save'),
      onSubmit: valid
          ? () async {
              final repo = ref.read(portfolioRepositoryProvider);
              final today = ref.read(clockProvider)();
              if (widget.price) {
                await repo.setTypedPrice(
                    TypedPrice(exchange: h.exchange, symbol: h.symbol, date: today, priceCents: cents));
              } else {
                await repo.addDividend(Dividend(
                    id: const Uuid().v4(), exchange: h.exchange, symbol: h.symbol, date: today, amountCents: cents));
              }
              await _bump(ref);
              if (context.mounted) Navigator.pop(context);
            }
          : null,
      children: [
        DTextField(
          key: Key(widget.price ? 'price_field' : 'div_amount'),
          controller: _amount,
          label: widget.price ? 'Price per share today' : 'Amount received (after tax)',
          hint: '0.00',
          prefix: _prefix(h.currency),
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        if (widget.price)
          Text('Use this when a price is missing or late. A newer closing price replaces it.', style: DT.caption),
      ],
    );
  }
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "24 Dec".
String shortDay(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// "+1.53%" / "-0.02%" from basis points.
String percentBp(int bp) {
  final a = bp.abs();
  final sign = bp >= 0 ? '+' : '-';
  if (a >= 1000) {
    final tenths = (a / 10).round();
    return '$sign${tenths ~/ 10}.${tenths % 10}%';
  }
  return '$sign${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')}%';
}
