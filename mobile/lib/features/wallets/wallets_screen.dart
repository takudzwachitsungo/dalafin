import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/ui/kit.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/utils/tariff_calculator.dart';
import '../../domain/models.dart';
import '../history/history_screen.dart';
import 'money_movement_sheet.dart';

class WalletsScreen extends ConsumerWidget {
  const WalletsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    final usd = accounts.where((a) => a.account.currency == 'USD').toList();
    final zig = accounts.where((a) => a.account.currency == 'ZWG').toList();
    final usdTotal = usd.fold<int>(0, (sum, a) => sum + a.balanceCents);
    final zigTotal = zig.fold<int>(0, (sum, a) => sum + a.balanceCents);
    void addWallet() => showDialog<void>(context: context, builder: (_) => const _AddWalletDialog());

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          children: [
            Row(children: [
              Expanded(child: Text('Wallets', style: DT.title)),
              RoundIconButton(key: const Key('add_wallet'), icon: Iconsax.add_copy, tooltip: 'Add wallet', onPressed: addWallet),
            ]),
            const SizedBox(height: 18),
            HeroCard(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Total balance', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                MoneyText(usdTotal,
                    style: DT.hero.copyWith(color: usdTotal < 0 ? DT.danger : DT.onLime)),
                const SizedBox(height: 14),
                Row(children: [
                  _HeroChip('${usd.length} USD wallet${usd.length == 1 ? '' : 's'}'),
                  if (zig.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Flexible(child: _HeroChip(formatMoney(zigTotal, 'ZWG'))),
                  ],
                  const Spacer(),
                  const Text('USD', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ]),
              ]),
            ),
            const SizedBox(height: 20),
            Row(children: [
              for (final b in [
                ActionButton(
                  key: const Key('add_income'),
                  icon: Iconsax.money_recive_copy,
                  label: 'Income',
                  color: DT.purple,
                  onTap: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.income()),
                ),
                ActionButton(
                  key: const Key('transfer'),
                  icon: Iconsax.arrow_swap_horizontal_copy,
                  label: 'Transfer',
                  color: DT.coral,
                  onTap: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.transfer()),
                ),
                ActionButton(
                  key: const Key('qa_add_wallet'),
                  icon: Iconsax.card_add_copy,
                  label: 'Add wallet',
                  color: DT.limeInk,
                  onTap: addWallet,
                ),
                ActionButton(
                  key: const Key('wallet_history'),
                  icon: Iconsax.receipt_item_copy,
                  label: 'History',
                  color: DT.sky,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
                ),
              ])
                Expanded(child: b),
            ]),
            const SizedBox(height: 22),
            const SectionHeader('Your wallets'),
            if (accounts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('No wallets yet. Tap + to add where you keep money.', style: DT.caption),
              )
            else
              for (final a in accounts) _WalletRow(wallet: a),
          ],
        ),
      ),
    );
  }
}

/// See-through chip on the lime card.
class _HeroChip extends StatelessWidget {
  const _HeroChip(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: DT.onLime.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(999)),
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: DT.onLime, fontSize: 11.5, fontWeight: FontWeight.w600)),
      );
}

/// A wallet as a plain row, like Home's Recent list.
class _WalletRow extends StatelessWidget {
  const _WalletRow({required this.wallet});
  final AccountWithBalance wallet;

  (IconData, Color) get _look => switch (wallet.account.accountType) {
        'cash' => (Iconsax.moneys_copy, DT.limeInk),
        'mobile_money' => (Iconsax.mobile_copy, DT.sky),
        _ => (Iconsax.card_copy, DT.purple),
      };

  @override
  Widget build(BuildContext context) {
    final negative = wallet.balanceCents < 0;
    final (icon, color) = _look;
    final zig = wallet.account.currency == 'ZWG';
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HistoryScreen(accountId: wallet.account.id))),
      borderRadius: BorderRadius.circular(DT.rSmall),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.16), shape: BoxShape.circle),
            child: Icon(icon, color: color, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(wallet.account.name, style: DT.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text('${zig ? 'ZiG' : 'USD'} · ${_tariffLabel(wallet.account.tariff)}',
                  style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(formatMoney(wallet.balanceCents, wallet.account.currency),
                  style: DT.bodyStrong.copyWith(color: negative ? DT.danger : DT.text)),
            ),
          ),
        ]),
      ),
    );
  }

  static String _tariffLabel(TariffType t) => switch (t) {
        TariffType.none => 'No fees',
        TariffType.ecocashUsd => 'EcoCash USD tariff',
        TariffType.ecocashZig => 'EcoCash ZiG · 2.5%',
        TariffType.imtt2Percent => 'IMTT · 2%',
      };
}

class _AddWalletDialog extends ConsumerStatefulWidget {
  const _AddWalletDialog();

  @override
  ConsumerState<_AddWalletDialog> createState() => _AddWalletDialogState();
}

class _AddWalletDialogState extends ConsumerState<_AddWalletDialog> {
  final _name = TextEditingController();
  final _opening = TextEditingController();
  String _type = 'cash';
  TariffType _tariff = TariffType.none;
  String _currency = 'USD';

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opening =
        _opening.text.trim().isEmpty ? 0 : parseToCents(_opening.text.trim());
    final valid = _name.text.trim().isNotEmpty && opening != null;
    return AlertDialog(
      title: Text('Add wallet', style: TextStyle(fontWeight: FontWeight.w700, color: DT.text)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DTextField(controller: _name, label: 'Name', onChanged: (_) => setState(() {})),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Type'),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(
                    value: 'mobile_money', child: Text('Mobile money')),
                DropdownMenuItem(value: 'bank', child: Text('Bank / card')),
              ],
              onChanged: (v) => setState(() => _type = v ?? 'cash'),
            ),
            DropdownButtonFormField<TariffType>(
              initialValue: _tariff,
              decoration: const InputDecoration(labelText: 'Fees'),
              items: const [
                DropdownMenuItem(
                    value: TariffType.none, child: Text('No fees')),
                DropdownMenuItem(
                    value: TariffType.ecocashUsd,
                    child: Text('EcoCash USD tariff')),
                DropdownMenuItem(
                    value: TariffType.ecocashZig,
                    child: Text('EcoCash ZiG (2.5%)')),
                DropdownMenuItem(
                    value: TariffType.imtt2Percent, child: Text('2% IMTT')),
              ],
              onChanged: (v) => setState(() => _tariff = v ?? TariffType.none),
            ),
            DropdownButtonFormField<String>(
              initialValue: _currency,
              decoration: const InputDecoration(labelText: 'Currency'),
              items: const [
                DropdownMenuItem(value: 'USD', child: Text('USD')),
                DropdownMenuItem(value: 'ZWG', child: Text('ZiG')),
              ],
              onChanged: (v) => setState(() => _currency = v ?? 'USD'),
            ),
            const SizedBox(height: 10),
            DTextField(
              controller: _opening,
              label: 'Balance now',
              prefix: r'$ ',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel', style: TextStyle(color: DT.text2))),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: DT.lime, foregroundColor: DT.onLime, shape: const StadiumBorder()),
          onPressed: valid
              ? () async {
                  await ref.read(accountRepositoryProvider).create(Account(
                        id: const Uuid().v4(),
                        name: _name.text.trim(),
                        accountType: _type,
                        currency: _currency,
                        openingBalanceCents: opening,
                        tariff: _tariff,
                        createdAt: ref.read(clockProvider)(),
                      ));
                  ref.read(dataVersionProvider.notifier).state++;
                  if (context.mounted) Navigator.pop(context);
                }
              : null,
          child: const Text('Add'),
        ),
      ],
    );
  }
}
