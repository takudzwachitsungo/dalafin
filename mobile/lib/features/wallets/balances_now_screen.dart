import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/money/money.dart';
import '../../core/money/rates.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/models.dart';
import '../../domain/wallets.dart';
import 'balance_picker.dart';
import 'wallets_screen.dart' show showAddWallet;

/// "How much do you have right now?" for people already using Dalafin: every wallet's balances on one page.
class BalancesNowScreen extends ConsumerStatefulWidget {
  const BalancesNowScreen({super.key});

  @override
  ConsumerState<BalancesNowScreen> createState() => _BalancesNowScreenState();
}

class _BalancesNowScreenState extends ConsumerState<BalancesNowScreen> {
  /// What is typed, by `<wallet id>_<currency>`. A box starts with the balance it had when first shown.
  final Map<String, TextEditingController> _fields = {};

  /// The balance each box was filled with. A box still showing it hasn't been touched.
  final Map<String, String> _filled = {};

  /// Currencies being added, by wallet id.
  final Map<String, List<String>> _adding = {};
  bool _saving = false;

  /// Currencies still to be added to [w]; once saved they are among its balances.
  List<String> _newIn(Wallet w) => [for (final c in _adding[w.id] ?? const <String>[]) if (!w.currencies.contains(c)) c];

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  static String _text(int? cents) =>
      cents == null || cents < 0 ? '' : '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

  TextEditingController _field(Wallet w, String currency, [int? cents]) {
    final id = '${w.id}_$currency';
    return _fields.putIfAbsent(id, () => TextEditingController(text: _filled[id] = _text(cents)));
  }

  /// A balance moved while this page was open (a bill was logged): boxes nobody touched follow it.
  void _follow(List<AccountWithBalance> accounts) {
    for (final w in groupWallets(accounts)) {
      for (final b in w.balances) {
        final id = '${w.id}_${b.account.currency}';
        final box = _fields[id];
        if (box == null || box.text != _filled[id]) continue;
        box.text = _filled[id] = _text(b.balanceCents);
      }
    }
  }

  /// Null when empty (leave it alone).
  int? _typed(TextEditingController c) => c.text.trim().isEmpty ? null : parseToCents(c.text.trim());
  bool _readable(TextEditingController c) => c.text.trim().isEmpty || parseToCents(c.text.trim()) != null;

  Future<void> _addCurrency(Wallet w) async {
    final has = {...w.currencies, ..._newIn(w)};
    final picked = await showDSheet<String>(
      context,
      ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 16, 16, 16), children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12), child: Text('Add a currency to ${w.name}', style: DT.heading)),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in supportedCurrencies)
            if (!has.contains(c))
              SelectPill(
                key: Key('now_cur_$c'),
                label: _currencyNames[c] ?? currencyLabel(c),
                selected: false,
                onTap: () => Navigator.pop(context, c),
              ),
        ]),
      ]),
    );
    if (picked != null && mounted) setState(() => _adding.putIfAbsent(w.id, () => []).add(picked));
  }

  Future<void> _save(List<Wallet> wallets) async {
    if (_saving) return; // a double tap is one save
    setState(() => _saving = true);
    final targets = <String, int>{};
    final added = <(Account, String, int)>[];
    for (final w in wallets) {
      for (final b in w.balances) {
        final cents = _typed(_field(w, b.account.currency));
        if (cents != null && cents != b.balanceCents) targets[b.account.id] = cents;
      }
      for (final c in _newIn(w)) {
        added.add((w.balances.first.account, c, _typed(_field(w, c)) ?? 0));
      }
    }
    final version = ref.read(dataVersionProvider.notifier);
    if (targets.isNotEmpty || added.isNotEmpty) {
      try {
        await ref.read(accountRepositoryProvider).saveBalancesNow(targets, added, now: ref.read(clockProvider)());
      } catch (_) {
        if (!mounted) return;
        setState(() => _saving = false);
        showToast(context, 'Could not save. Your balances are as they were.', kind: ToastKind.error);
        return;
      }
      version.state++;
      if (mounted) showToast(context, 'Balances updated', kind: ToastKind.success);
    }
    if (mounted) Navigator.maybePop(context);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(accountsProvider, (_, next) {
      final accounts = next.valueOrNull;
      if (accounts != null) _follow(accounts);
    });
    final wallets = groupWallets(ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[])
        .where((w) => w.accountType != 'investment')
        .toList();
    for (final w in wallets) {
      for (final b in w.balances) {
        _field(w, b.account.currency, b.balanceCents);
      }
    }
    final valid = _fields.values.every(_readable);
    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: pagePadding(bottom: 16), children: [
              PageHeader(title: 'What I have now', onBack: () => Navigator.maybePop(context)),
              const SizedBox(height: 12),
              Text(
                'Type what is in each one today. What you already logged stays in History; only the balance changes.',
                style: DT.body.copyWith(color: DT.text2),
              ),
              const SizedBox(height: 16),
              for (final w in wallets) ...[_card(w), const SizedBox(height: 10)],
              const SizedBox(height: 4),
              GhostButton(
                buttonKey: const Key('now_add_wallet'),
                label: 'Add a wallet',
                icon: Iconsax.wallet_add_copy,
                onPressed: () => showAddWallet(context),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(DT.gutter, 8, DT.gutter, 16),
            child: PrimaryButton(
              buttonKey: const Key('now_save'),
              label: 'Save',
              onPressed: valid && wallets.isNotEmpty && !_saving ? () => _save(wallets) : null,
            ),
          ),
        ]),
      ),
    );
  }

  Widget _card(Wallet w) {
    final adding = _newIn(w);
    final below = [for (final b in w.balances) if (b.balanceCents < 0) formatMoney(b.balanceCents, b.account.currency)];
    return DCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          IconTile(
              icon: switch (w.accountType) {
                'mobile_money' => Iconsax.mobile_copy,
                'bank' => Iconsax.card_copy,
                _ => Iconsax.moneys_copy,
              },
              color: DT.limeInk,
              size: 40),
          const SizedBox(width: 12),
          Expanded(child: Text(w.name, style: DT.section, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
        const SizedBox(height: 14),
        for (final c in [...w.currencies, ...adding]) ...[
          DTextField(
            key: Key('now_${w.id}_$c'),
            controller: _field(w, c),
            label: '${currencyLabel(c)} now',
            hint: '0.00',
            prefix: '${formatMoney(0, c).replaceAll('0.00', '').trim()} ',
            errorText: _readable(_field(w, c)) ? null : 'Type it like 1200.50',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
        ],
        if (below.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Dalafin shows ${below.join(' and ')}: more was logged than you put in. Type what is really there.',
                style: DT.caption.copyWith(color: DT.amber)),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: Key('now_add_${w.id}'),
            onPressed: () => _addCurrency(w),
            icon: Icon(Iconsax.add_copy, size: 18, color: DT.limeInk),
            label: Text('Add a currency', style: DT.captionStrong.copyWith(color: DT.limeInk)),
          ),
        ),
      ]),
    );
  }
}

const _currencyNames = {
  'USD': 'US dollar', 'ZWG': 'ZiG', 'ZAR': 'Rand', 'BWP': 'Pula', 'GBP': 'Pound', 'EUR': 'Euro',
  'ZMW': 'Zambian kwacha', 'MZN': 'Metical', 'KES': 'Kenyan shilling', 'NGN': 'Naira',
};
