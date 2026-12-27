import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/ui/kit.dart';
import '../../core/money/money.dart';
import '../../core/money/rates.dart';
import '../../core/providers.dart';
import '../../core/utils/tariff_calculator.dart';
import '../../domain/models.dart';
import '../addons/addons.dart';
import '../history/history_screen.dart';
import '../portfolio/portfolio.dart';
import '../portfolio/portfolio_screen.dart';
import '../portfolio/prices.dart';
import '../rounds/rounds_screen.dart';
import 'money_movement_sheet.dart';

class WalletsScreen extends ConsumerWidget {
  const WalletsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    final rates = ref.watch(ratesProvider);
    final converted = [for (final a in accounts) rates.toUsdCents(a.balanceCents, a.account.currency)];
    final addons = ref.watch(addonsProvider);
    final shares = addons.investments ? ref.watch(portfolioSummaryProvider) : null;
    final worth = converted.fold<int>(0, (sum, c) => sum + (c ?? 0)) + (shares?.valueUsd ?? 0);
    final unpriced = accounts.where((a) => rates.rateFor(a.account.currency) == null).map((a) => a.account.currency).toSet();
    final mixed = accounts.any((a) => a.account.currency != 'USD');
    final investments = [
      for (var i = 0; i < accounts.length; i++)
        if (accounts[i].account.accountType == 'investment') converted[i] ?? 0,
    ].fold<int>(0, (s, c) => s + c) + (shares?.valueUsd ?? 0);
    void addWallet() => showFormSheet<void>(context, const _AddWalletDialog());

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: pagePadding(bottom: 28),
          children: [
            PageHeader(
              title: 'Wallets',
              trailing:
                  RoundIconButton(key: const Key('add_wallet'), icon: Iconsax.add_copy, tooltip: 'Add wallet', onPressed: addWallet),
            ),
            const SizedBox(height: 16),
            HeroCard(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Total worth', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 12),
                    KeyedSubtree(
                      key: const Key('total_worth'),
                      child: MoneyText(worth,
                          style: DT.hero.copyWith(
                              color: worth < 0 ? DT.danger : DT.onLime, fontSize: 46, letterSpacing: -1.4)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                        unpriced.isNotEmpty
                            ? 'No rate yet for ${unpriced.join(', ')}; set one in Profile'
                            : (mixed ? 'All wallets in USD at today\'s rates' : 'Across all your wallets'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w500, color: DT.onLime.withValues(alpha: 0.7))),
                  ]),
                  Row(children: [
                    Flexible(child: _HeroChip('${accounts.length} wallet${accounts.length == 1 ? '' : 's'}')),
                    if (investments != 0) ...[
                      const SizedBox(width: 6),
                      Flexible(child: _HeroChip('${formatCents(investments)} invested')),
                    ],
                    const SizedBox(width: 8),
                    const Spacer(),
                    const Text('USD', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ],
              ),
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
            if (shares != null) ...[
              const SizedBox(height: 22),
              _SharesSection(summary: shares),
            ],
            if (addons.rounds) ...[
              SizedBox(height: shares != null ? 10 : 22),
              const RoundsCard(),
            ],
            const SizedBox(height: 22),
            const SectionHeader('Your wallets'),
            if (accounts.isEmpty)
              EmptyState(
                icon: Iconsax.wallet_add_copy,
                message: 'No wallets yet. Add where you keep money: cash, EcoCash, a bank card.',
                actionKey: const Key('empty_add_wallet'),
                actionLabel: 'Add a wallet',
                onAction: addWallet,
              )
            else
              for (final a in accounts) _WalletRow(wallet: a),
          ],
        ),
      ),
    );
  }
}

/// The Shares card; refreshes prices when shown (at most every 6 hours).
class _SharesSection extends ConsumerStatefulWidget {
  const _SharesSection({required this.summary});
  final PortfolioSummary summary;

  @override
  ConsumerState<_SharesSection> createState() => _SharesSectionState();
}

class _SharesSectionState extends ConsumerState<_SharesSection> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(pricesProvider.notifier).refreshIfStale());
  }

  @override
  Widget build(BuildContext context) => SharesCard(
        summary: widget.summary,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PortfolioScreen())),
      );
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
            style: TextStyle(color: DT.onLime, fontSize: 12.5, fontWeight: FontWeight.w600)),
      );
}

/// A wallet as a plain row, like Home's Recent list.
class _WalletRow extends StatelessWidget {
  const _WalletRow({required this.wallet});
  final AccountWithBalance wallet;

  (IconData, Color) get _look => switch (wallet.account.accountType) {
        'cash' => (Iconsax.moneys_copy, DT.limeInk),
        'mobile_money' => (Iconsax.mobile_copy, DT.sky),
        'investment' => (Iconsax.chart_success_copy, DT.amber),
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
              Text(
                  wallet.account.accountType == 'investment'
                      ? '${zig ? 'ZiG' : wallet.account.currency} · Investment'
                      : '${zig ? 'ZiG' : wallet.account.currency} · ${_tariffLabel(wallet.account.tariff)}',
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
    return FormSheet(
      title: 'Add wallet',
      icon: Iconsax.wallet_2_copy,
      submitLabel: 'Add wallet',
      submitKey: const Key('wallet_save'),
      onSubmit: valid
          ? () async {
              await ref.read(accountRepositoryProvider).create(Account(
                    id: const Uuid().v4(),
                    name: _name.text.trim(),
                    accountType: _type,
                    currency: _currency,
                    openingBalanceCents: opening,
                    tariff: _type == 'investment' ? TariffType.none : _tariff,
                    createdAt: ref.read(clockProvider)(),
                  ));
              ref.read(dataVersionProvider.notifier).state++;
              if (context.mounted) Navigator.pop(context);
            }
          : null,
      children: [
        DTextField(
          key: const Key('wallet_name'),
          controller: _name,
          label: 'Name',
          hint: 'Cash, EcoCash, CBZ…',
          onChanged: (_) => setState(() {}),
        ),
        ChoiceChips<String>(
          label: 'Type',
          keyPrefix: 'wtype',
          options: const [
            ('cash', 'Cash', 'cash'),
            ('mobile_money', 'Mobile money', 'mobile_money'),
            ('bank', 'Bank / card', 'bank'),
            ('investment', 'Investment', 'investment'),
          ],
          selected: _type,
          onChanged: (v) => setState(() => _type = v),
        ),
        ChoiceChips<String>(
          label: 'Currency',
          keyPrefix: 'wcur',
          options: [for (final c in supportedCurrencies) (c, c == 'ZWG' ? 'ZiG' : c, c.toLowerCase())],
          selected: _currency,
          onChanged: (v) => setState(() => _currency = v),
        ),
        if (_type != 'investment')
        ChoiceChips<TariffType>(
          label: 'Fees when sending',
          keyPrefix: 'wfee',
          options: const [
            (TariffType.none, 'No fees', 'none'),
            (TariffType.ecocashUsd, 'EcoCash USD', 'ecocashUsd'),
            (TariffType.ecocashZig, 'EcoCash ZiG 2.5%', 'ecocashZig'),
            (TariffType.imtt2Percent, 'IMTT 2%', 'imtt2Percent'),
          ],
          selected: _tariff,
          onChanged: (v) => setState(() => _tariff = v),
        ),
        DTextField(
          key: const Key('wallet_opening'),
          controller: _opening,
          label: _type == 'investment' ? 'Value now' : 'Balance now',
          hint: '0.00',
          prefix: '${formatMoney(0, _currency).replaceAll('0.00', '').trim()} ',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}
