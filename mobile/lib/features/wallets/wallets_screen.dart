import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/ui/kit.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/utils/tariff_calculator.dart';
import '../../domain/models.dart';
import '../history/history_screen.dart';
import '../settings/settings_screen.dart';
import 'money_movement_sheet.dart';

class WalletsScreen extends ConsumerWidget {
  const WalletsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    final usd = accounts.where((a) => a.account.currency == 'USD').toList();
    final usdTotal = usd.fold<int>(0, (sum, a) => sum + a.balanceCents);

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
          children: [
            Row(children: [
              const Expanded(child: Text('Wallets', style: DT.title)),
              RoundIconButton(
                key: const Key('open_settings_wallets'),
                icon: Icons.tune_rounded,
                tooltip: 'Settings',
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
              ),
            ]),
            const SizedBox(height: 20),
            DCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Total across ${usd.length} USD wallet${usd.length == 1 ? '' : 's'}', style: DT.caption),
                const SizedBox(height: 6),
                MoneyText(usdTotal, style: DT.hero, color: usdTotal < 0 ? DT.danger : DT.text),
                const SizedBox(height: 18),
                Row(children: [
                  Expanded(
                    child: GhostButton(
                      buttonKey: const Key('add_income'),
                      icon: Icons.south_west_rounded,
                      label: 'Income',
                      color: DT.lime,
                      onPressed: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.income()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GhostButton(
                      buttonKey: const Key('transfer'),
                      icon: Icons.swap_horiz_rounded,
                      label: 'Transfer',
                      color: DT.sky,
                      onPressed: () => MoneyMovementSheet.show(context, const MoneyMovementSheet.transfer()),
                    ),
                  ),
                ]),
              ]),
            ),
            const SizedBox(height: 24),
            const SectionHeader('Your wallets'),
            for (final a in accounts) ...[_WalletCard(wallet: a), const SizedBox(height: 10)],
            _AddWalletTile(onTap: () => showDialog<void>(context: context, builder: (_) => const _AddWalletDialog())),
          ],
        ),
      ),
    );
  }
}

class _AddWalletTile extends StatelessWidget {
  const _AddWalletTile({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        key: const Key('add_wallet'),
        onTap: onTap,
        child: CustomPaint(
          painter: _DashedBorder(),
          child: const SizedBox(
            height: 64,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.add_rounded, color: DT.text2, size: 20),
              SizedBox(width: 8),
              Text('Add wallet', style: TextStyle(color: DT.text2, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}

class _DashedBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(DT.rCard));
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = DT.stroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 10) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _WalletCard extends StatelessWidget {
  const _WalletCard({required this.wallet});
  final AccountWithBalance wallet;

  (IconData, Color) get _look => switch (wallet.account.accountType) {
        'cash' => (Icons.payments_rounded, DT.lime),
        'mobile_money' => (Icons.phone_iphone_rounded, DT.sky),
        _ => (Icons.credit_card_rounded, DT.purple),
      };

  @override
  Widget build(BuildContext context) {
    final negative = wallet.balanceCents < 0;
    final (icon, color) = _look;
    return DCard(
      padding: const EdgeInsets.all(16),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HistoryScreen(accountId: wallet.account.id))),
      child: Row(children: [
        IconTile(icon: icon, color: color, size: 44),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(wallet.account.name, style: DT.label.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text(_tariffLabel(wallet.account.tariff), style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(formatMoney(wallet.balanceCents, wallet.account.currency),
                  style: DT.bodyStrong.copyWith(fontSize: 16, color: negative ? DT.danger : DT.text)),
            ),
            const SizedBox(height: 4),
            DChip(wallet.account.currency == 'ZWG' ? 'ZiG' : 'USD', color: wallet.account.currency == 'ZWG' ? DT.amber : DT.text2),
          ]),
        ),
      ]),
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
      title: const Text('Add wallet', style: TextStyle(fontWeight: FontWeight.w700, color: DT.text)),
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
            child: const Text('Cancel', style: TextStyle(color: DT.text2))),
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
