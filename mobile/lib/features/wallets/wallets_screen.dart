import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/constants/app_colors.dart';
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
    final accounts =
        ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    final usdTotal = accounts
        .where((a) => a.account.currency == 'USD')
        .fold<int>(0, (sum, a) => sum + a.balanceCents);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Wallets',
            style: TextStyle(
                color: AppColors.textPrimary, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            key: const Key('add_wallet'),
            tooltip: 'Add wallet',
            icon: const Icon(Icons.add_card, color: AppColors.textPrimary),
            onPressed: () => showDialog<void>(
                context: context, builder: (_) => const _AddWalletDialog()),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.glassBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Total (USD wallets)',
                    style: TextStyle(
                        color: AppColors.textSecondary, fontSize: 13)),
                const SizedBox(height: 6),
                Text(formatCents(usdTotal),
                    style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        color: usdTotal < 0
                            ? AppColors.dangerRed
                            : AppColors.textPrimary)),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        key: const Key('add_income'),
                        icon: Icons.south_west,
                        label: 'Add income',
                        onTap: () => MoneyMovementSheet.show(
                            context, const MoneyMovementSheet.income()),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _actionButton(
                        key: const Key('transfer'),
                        icon: Icons.swap_horiz,
                        label: 'Transfer',
                        onTap: () => MoneyMovementSheet.show(
                            context, const MoneyMovementSheet.transfer()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          for (final a in accounts) _WalletCard(wallet: a),
        ],
      ),
    );
  }

  Widget _actionButton(
          {required Key key,
          required IconData icon,
          required String label,
          required VoidCallback onTap}) =>
      OutlinedButton.icon(
        key: key,
        onPressed: onTap,
        icon: Icon(icon, size: 18, color: AppColors.textPrimary),
        label: Text(label,
            style: const TextStyle(
                color: AppColors.textPrimary, fontWeight: FontWeight.bold)),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );
}

class _WalletCard extends StatelessWidget {
  const _WalletCard({required this.wallet});
  final AccountWithBalance wallet;

  IconData get _icon => switch (wallet.account.accountType) {
        'cash' => Icons.payments_outlined,
        'mobile_money' => Icons.phone_android,
        _ => Icons.credit_card,
      };

  @override
  Widget build(BuildContext context) {
    final negative = wallet.balanceCents < 0;
    return GestureDetector(
      onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => HistoryScreen(accountId: wallet.account.id))),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: negative
                  ? AppColors.dangerRed.withValues(alpha: 0.4)
                  : AppColors.glassBorder),
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: AppColors.surfaceLight,
              child: Icon(_icon, color: AppColors.textPrimary, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(wallet.account.name,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary)),
            ),
            Text(formatMoney(wallet.balanceCents, wallet.account.currency),
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: negative
                        ? AppColors.dangerRed
                        : AppColors.textPrimary)),
          ],
        ),
      ),
    );
  }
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
      title: const Text('Add wallet'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Name'),
                onChanged: (_) => setState(() {})),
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
            TextField(
              controller: _opening,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Balance now'),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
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
