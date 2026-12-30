import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/wallets.dart';
import 'balance_picker.dart';

/// Rename a wallet, set what each balance holds right now, or add its missing USD or ZiG side.
class EditWalletSheet extends ConsumerStatefulWidget {
  const EditWalletSheet({super.key, required this.wallet});
  final Wallet wallet;

  @override
  ConsumerState<EditWalletSheet> createState() => _EditWalletSheetState();
}

class _EditWalletSheetState extends ConsumerState<EditWalletSheet> {
  late final _name = TextEditingController(text: widget.wallet.name);
  late final Map<String, TextEditingController> _balances = {
    for (final b in widget.wallet.balances) b.account.currency: TextEditingController(text: _input(b.balanceCents)),
  };

  /// The USD or ZiG side being added, if any.
  String? _adding;
  final _added = TextEditingController();
  bool _saving = false;

  static String _input(int cents) {
    final sign = cents < 0 ? '-' : '';
    final c = cents.abs();
    return '$sign${c ~/ 100}.${(c % 100).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _name.dispose();
    for (final c in _balances.values) {
      c.dispose();
    }
    _added.dispose();
    super.dispose();
  }

  /// The side this wallet can still gain: ZiG next to USD, USD next to ZiG.
  String? get _missing {
    final w = widget.wallet;
    if (w.accountType == 'investment') return null;
    if (w.balanceIn('USD') != null && w.balanceIn('ZWG') == null) return 'ZWG';
    if (w.balanceIn('ZWG') != null && w.balanceIn('USD') == null) return 'USD';
    return null;
  }

  int? _cents(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty) return 0;
    final negative = t.startsWith('-');
    final v = parseToCents(negative ? t.substring(1) : t);
    return v == null ? null : (negative ? -v : v);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final repo = ref.read(accountRepositoryProvider);
    final w = widget.wallet;
    final name = _name.text.trim();
    if (name.isNotEmpty && name != w.name) await repo.renameWallet(w.id, name);
    for (final b in w.balances) {
      final target = _cents(_balances[b.account.currency]!)!;
      if (target != b.balanceCents) await repo.setBalanceNow(b.account.id, target);
    }
    final adding = _adding;
    if (adding != null) {
      final first = w.balances.first.account;
      await repo.addBalance(name.isEmpty ? first : first.copyWith(name: name),
          currency: adding, openingCents: _cents(_added)!, now: ref.read(clockProvider)());
    }
    ref.read(dataVersionProvider.notifier).state++;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final valid = _name.text.trim().isNotEmpty &&
        _balances.values.every((c) => _cents(c) != null) &&
        (_adding == null || _cents(_added) != null);
    final investment = widget.wallet.accountType == 'investment';
    final missing = _missing;
    return FormSheet(
      title: 'Edit wallet',
      icon: Iconsax.wallet_2_copy,
      submitLabel: 'Save',
      submitKey: const Key('ew_save'),
      onSubmit: valid && !_saving ? _save : null,
      children: [
        DTextField(key: const Key('ew_name'), controller: _name, label: 'Name', onChanged: (_) => setState(() {})),
        for (final e in _balances.entries) _moneyField('ew_balance_${e.key}', e.value, e.key, investment),
        if (_adding != null)
          _moneyField('ew_balance_$_adding', _added, _adding!, investment)
        else if (missing != null)
          Align(
            alignment: Alignment.centerLeft,
            child: SelectPill(
              key: Key('ew_add_$missing'),
              label: 'Add ${currencyLabel(missing)} balance',
              icon: Iconsax.add_copy,
              selected: false,
              onTap: () => setState(() => _adding = missing),
            ),
          ),
        Text('Changing a balance keeps everything already logged; it sets what the wallet holds now.',
            style: DT.caption),
      ],
    );
  }

  Widget _moneyField(String key, TextEditingController c, String currency, bool investment) => DTextField(
        key: Key(key),
        controller: c,
        label: '${investment ? 'Value' : 'Balance'} now (${currencyLabel(currency)})',
        hint: '0.00',
        prefix: currency == 'USD' ? r'$ ' : '${currencyLabel(currency)} ',
        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        onChanged: (_) => setState(() {}),
      );
}
