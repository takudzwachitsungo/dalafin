import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/models.dart';
import '../../domain/wallets.dart';

String currencyLabel(String code) => code == 'ZWG' ? 'ZiG' : code;

/// The balance last picked for [w] (by currency), else USD, else its first balance.
AccountWithBalance rememberedBalance(Wallet w, SharedPreferences prefs) {
  final code = prefs.getString('cur_${w.id}');
  return (code == null ? null : w.balanceIn(code)) ?? w.balanceIn('USD') ?? w.balances.first;
}

/// Pick a wallet, then USD or ZiG when it holds both. Reports the picked balance row.
///
/// Wallet pills are keyed `<keyPrefix>_<wallet id>`; currency chips `<keyPrefix>_cur_<code>`.
class BalancePicker extends ConsumerWidget {
  const BalancePicker({
    super.key,
    required this.wallets,
    required this.selectedAccountId,
    required this.onPick,
    this.keyPrefix = 'bp',
    this.color,
    this.horizontal = false,
  });

  final List<Wallet> wallets;
  final String? selectedAccountId;
  final ValueChanged<AccountWithBalance> onPick;
  final String keyPrefix;
  final Color? color;

  /// One scrolling row (Spend screen) instead of wrapping lines.
  final bool horizontal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(sharedPrefsProvider);
    final picked = walletOf(wallets, selectedAccountId);
    final pills = [
      for (final w in wallets)
        SelectPill(
          key: Key('${keyPrefix}_${w.id}'),
          label: w.name,
          icon: Iconsax.wallet_2_copy,
          selected: w.id == picked?.id,
          color: color,
          onTap: () => onPick(rememberedBalance(w, prefs)),
        ),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (horizontal)
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: pills.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => pills[i],
          ),
        )
      else
        Wrap(spacing: 8, runSpacing: 8, children: pills),
      if (picked != null && picked.isDual) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final b in picked.balances)
            SelectPill(
              key: Key('${keyPrefix}_cur_${b.account.currency}'),
              label: currencyLabel(b.account.currency),
              selected: b.account.id == selectedAccountId,
              color: color,
              onTap: () {
                prefs.setString('cur_${picked.id}', b.account.currency);
                onPick(b);
              },
            ),
        ]),
      ],
    ]);
  }
}
