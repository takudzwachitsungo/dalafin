import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../core/fees/fee_rules_provider.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/holdings_paste.dart';
import '../../domain/portfolio.dart';
import 'broker.dart';
import 'portfolio.dart';
import 'prices.dart';
import 'share_forms.dart' show shortDay;

/// What the prices in the list mean.
enum _Basis { paid, today }

/// Paste a holdings table from a broker's website or app, check it, and add every counter at once.
class PasteHoldingsScreen extends ConsumerStatefulWidget {
  const PasteHoldingsScreen({super.key});

  @override
  ConsumerState<PasteHoldingsScreen> createState() => _PasteHoldingsScreenState();
}

class _PasteHoldingsScreenState extends ConsumerState<PasteHoldingsScreen> {
  final _text = TextEditingController();
  ParsedPaste? _found;
  Set<int> _ticked = {};
  _Basis? _basis;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(pricesProvider.notifier).refreshIfStale());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Map<String, int> get _held =>
      {for (final h in ref.read(holdingsProvider)) holdingKey(h.exchange, h.symbol): h.shares};

  void _read() {
    final found = parseHoldings(_text.text, ref.read(pricesProvider).quotes, ref.read(clockProvider)());
    final held = _held;
    setState(() {
      if (found.items.isEmpty) {
        _error = 'No shares found in that. Copy the whole table, with the symbol, price and quantity of each counter.';
        return;
      }
      _error = null;
      _found = found;
      _ticked = {
        for (var i = 0; i < found.items.length; i++)
          if (!held.containsKey(found.items[i].key)) i
      };
    });
  }

  Future<void> _pasteAndRead() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text ?? '';
    if (text.trim().isEmpty) {
      setState(() => _error = 'Nothing copied yet. Copy the table first, then come back.');
      return;
    }
    _text.text = text;
    _read();
  }

  ShareLot _lot(PastedHolding p, DateTime today) {
    final quote = ref.read(shareQuotesProvider)[p.key];
    final paid = _basis == _Basis.paid;
    final price = paid ? p.priceE4 : (quote?.closeE4 ?? p.priceE4);
    return ShareLot(
      id: const Uuid().v4(),
      exchange: p.exchange,
      symbol: p.symbol,
      date: paid ? (p.date ?? today) : today,
      shares: p.shares,
      priceCents: centsFromE4(price),
      priceE4: price,
      feesCents: paid ? _fee(p) : 0,
    );
  }

  int _fee(PastedHolding p) =>
      brokerFeeCents(ref.read(feeRulesProvider).shares, ref.read(brokerProvider), p.exchange,
          buying: true, amountCents: sharesValueCents(p.shares, p.priceE4)) ??
      0;

  Future<void> _save() async {
    if (_saving) return; // a double tap is one save
    setState(() => _saving = true);
    final now = ref.read(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final items = _found!.items;
    final lots = [for (final i in _ticked.toList()..sort()) _lot(items[i], today)];
    final version = ref.read(dataVersionProvider.notifier);
    try {
      await ref.read(portfolioRepositoryProvider).addLots(lots);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(context, 'Could not save. Nothing was added.', kind: ToastKind.error);
      return;
    }
    version.state++;
    if (!mounted) return;
    showToast(context, 'Added ${lots.length} counter${lots.length == 1 ? '' : 's'}', kind: ToastKind.success);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return PopScope(
      canPop: found == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _found = null);
      },
      child: Scaffold(
        backgroundColor: DT.bg,
        body: SafeArea(child: found == null ? _pastePage() : _checkPage(found)),
      ),
    );
  }

  Widget _pastePage() => ListView(padding: pagePadding(bottom: 28), children: [
        PageHeader(
            title: 'Paste a list', subtitle: 'Add all your counters at once', onBack: () => Navigator.maybePop(context)),
        const SizedBox(height: 16),
        Text(
          'Open your holdings on your broker\'s website, select the table and copy it. Then tap Paste.',
          style: DT.body.copyWith(color: DT.text2),
        ),
        const SizedBox(height: 16),
        PrimaryButton(buttonKey: const Key('paste_clipboard'), label: 'Paste', onPressed: _pasteAndRead),
        const SizedBox(height: 20),
        DTextField(
          key: const Key('paste_text'),
          controller: _text,
          label: 'Or type it here',
          hint: 'Delta Corporation Limited\nDLTA.ZW  EQUITY  ZWG 31.00  100  ZWG 3,100.00',
          maxLines: 8,
          keyboardType: TextInputType.multiline,
          errorText: _error,
          onChanged: (_) => setState(() => _error = null),
        ),
        const SizedBox(height: 14),
        GhostButton(
            buttonKey: const Key('paste_read'),
            label: 'Read the list',
            onPressed: _text.text.trim().isEmpty ? null : _read),
      ]);

  Widget _checkPage(ParsedPaste found) {
    ref.watch(brokerProvider);
    ref.watch(shareQuotesProvider);
    final held = {for (final h in ref.watch(holdingsProvider)) holdingKey(h.exchange, h.symbol): h.shares};
    final items = found.items;
    final n = _ticked.length;
    return Column(children: [
      Expanded(
        child: ListView(padding: pagePadding(bottom: 16), children: [
          PageHeader(
            title: 'Check the list',
            subtitle: '${items.length} counter${items.length == 1 ? '' : 's'} found',
            onBack: () => setState(() => _found = null),
          ),
          if (found.unread > 0) ...[
            const SizedBox(height: 12),
            Text(
              '${found.unread} row${found.unread == 1 ? '' : 's'} couldn\'t be read. Add ${found.unread == 1 ? 'it' : 'them'} one by one after this.',
              style: DT.caption.copyWith(color: DT.amber),
            ),
          ],
          const SizedBox(height: 16),
          GroupCard(children: [
            for (var i = 0; i < items.length; i++) _row(i, items[i], held[items[i].key]),
          ]),
          const SizedBox(height: 22),
          const SectionHeader('What are these prices?'),
          GroupCard(children: [
            _choice(_Basis.paid, 'What I paid', 'Bought at these prices on these dates. Shows your profit or loss since.'),
            _choice(_Basis.today, 'Just today\'s value', 'Start from today\'s price, with no profit or loss yet.'),
          ]),
          if (_basis == _Basis.paid) ...[
            const SizedBox(height: 16),
            const FieldLabel('Broker'),
            BrokerRow(onChanged: () => setState(() {})),
            const SizedBox(height: 6),
            Text(_feesLine(items), style: DT.caption),
          ],
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(DT.gutter, 8, DT.gutter, 16),
        child: PrimaryButton(
          buttonKey: const Key('paste_save'),
          label: n == 0 ? 'Tick what to add' : 'Add $n counter${n == 1 ? '' : 's'}',
          onPressed: n > 0 && _basis != null && !_saving ? _save : null,
        ),
      ),
    ]);
  }

  /// "Adds the usual buying fees: ZiG 50.93 and $1.24."
  String _feesLine(List<PastedHolding> items) {
    final totals = <String, int>{};
    for (final i in _ticked) {
      final c = currencyForExchange(items[i].exchange);
      totals[c] = (totals[c] ?? 0) + _fee(items[i]);
    }
    final parts = [for (final e in totals.entries) if (e.value > 0) formatMoney(e.value, e.key)];
    return parts.isEmpty ? 'No broker fees added.' : 'Adds the usual buying fees: ${parts.join(' and ')}.';
  }

  Widget _choice(_Basis value, String title, String caption) => GroupRow(
        key: Key('paste_basis_${value.name}'),
        icon: value == _Basis.paid ? Iconsax.receipt_item_copy : Iconsax.calendar_1_copy,
        color: _basis == value ? DT.limeInk : DT.sky,
        title: title,
        subtitle: caption,
        trailing: Icon(_basis == value ? Iconsax.tick_circle_copy : Iconsax.record_copy,
            size: 22, color: _basis == value ? DT.limeInk : DT.text3),
        onTap: () => setState(() => _basis = value),
      );

  Widget _row(int i, PastedHolding p, int? held) {
    final on = _ticked.contains(i);
    final currency = currencyForExchange(p.exchange);
    final date = p.date;
    return InkWell(
      key: Key('paste_tick_$i'),
      onTap: () => setState(() => on ? _ticked.remove(i) : _ticked.add(i)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          Icon(on ? Iconsax.tick_circle_copy : Iconsax.record_copy, size: 22, color: on ? DT.limeInk : DT.text3),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: DT.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text('${p.symbol} · ${p.exchange}${date == null ? '' : ' · ${shortDay(date)} ${date.year}'}', style: DT.caption),
              if (held != null) ...[
                const SizedBox(height: 2),
                Text('You already have $held. Tick to add these on top.', style: DT.caption.copyWith(color: DT.amber)),
              ],
            ]),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${p.shares}', style: DT.bodyStrong),
            const SizedBox(height: 2),
            Text(p.priceE4 == 0 ? 'No price' : 'at ${formatPrice(p.priceE4, currency)}', style: DT.caption),
          ]),
        ]),
      ),
    );
  }
}
