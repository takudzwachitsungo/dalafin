import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/models.dart';
import '../wallets/balance_picker.dart' show currencyLabel;

/// Chosen when no wallet should change (the money moved before, or outside Dalafin).
const noWallet = 'none';

/// Wallets holding [currency], or "Don't change a wallet". Keys are `<keyPrefix>_<account id>` and `<keyPrefix>_none`.
class LoanWalletField extends ConsumerWidget {
  const LoanWalletField({
    super.key,
    required this.label,
    required this.currency,
    required this.selected,
    required this.onPick,
    required this.keyPrefix,
  });
  final String label;
  final String currency;

  /// An account id, [noWallet], or null when nothing is picked yet.
  final String? selected;

  /// The account, or null for no wallet.
  final void Function(String id, Account? account) onPick;
  final String keyPrefix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallets = (ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[])
        .where((a) => a.account.accountType != 'investment' && a.account.currency == currency)
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FieldLabel(label),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final w in wallets)
          SelectPill(
            key: Key('${keyPrefix}_${w.account.id}'),
            label: w.account.name,
            icon: Iconsax.wallet_2_copy,
            selected: selected == w.account.id,
            onTap: () => onPick(w.account.id, w.account),
          ),
        SelectPill(
          key: Key('${keyPrefix}_none'),
          label: "Don't change a wallet",
          selected: selected == noWallet,
          onTap: () => onPick(noWallet, null),
        ),
      ]),
      if (wallets.isEmpty) ...[
        const SizedBox(height: 6),
        Text('None of your wallets holds ${currencyLabel(currency)}. Add it under Wallets, Update balances.', style: DT.caption),
      ],
    ]);
  }
}

/// A date shown as a row; tap to change it.
class DateRow extends StatelessWidget {
  const DateRow({super.key, required this.title, required this.text, required this.onTap});
  final String title;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GroupCard(children: [
        GroupRow(icon: Iconsax.calendar_1_copy, color: DT.sky, title: title, subtitle: text, onTap: onTap),
      ]);
}
