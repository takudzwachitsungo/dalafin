import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/ui/kit.dart';
import '../../core/money/money.dart';
import '../../core/money/rates.dart';
import '../../core/providers.dart';
import '../../core/utils/tariff_calculator.dart';
import '../../domain/models.dart';
import '../../domain/wallets.dart';
import 'balance_picker.dart';
import 'balances_now_screen.dart';
import '../addons/addons.dart';
import '../history/history_screen.dart';
import '../loans/loans_screen.dart';
import '../portfolio/portfolio.dart';
import '../portfolio/portfolio_screen.dart';
import '../portfolio/prices.dart';
import '../rounds/rounds_screen.dart';
import 'money_movement_sheet.dart';

/// The add-wallet form.
Future<void> showAddWallet(BuildContext context) => showFormSheet<void>(context, const _AddWalletDialog());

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
    final unpriced = accounts
        .where((a) => rates.rateFor(a.account.currency) == null)
        .map((a) => currencyLabel(a.account.currency))
        .toSet();
    final mixed = accounts.any((a) => a.account.currency != 'USD') || (shares?.valueUsd ?? 0) != 0;
    final wallets = groupWallets(accounts);
    final usdTotal = totalIn(accounts, 'USD');
    final holdsZig = accounts.any((a) => a.account.currency == 'ZWG');
    final investments = [
      for (var i = 0; i < accounts.length; i++)
        if (accounts[i].account.accountType == 'investment') converted[i] ?? 0,
    ].fold<int>(0, (s, c) => s + c) + (shares?.valueUsd ?? 0);
    void addWallet() => showAddWallet(context);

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
                    Text('Total worth', style: DT.label.copyWith(color: DT.onLime)),
                    const SizedBox(height: 12),
                    KeyedSubtree(
                      key: const Key('total_usd'),
                      child: MoneyText(usdTotal,
                          style: DT.display.copyWith(color: usdTotal < 0 ? DT.danger : DT.onLime)),
                    ),
                    if (holdsZig)
                      Text(formatMoney(totalIn(accounts, 'ZWG'), 'ZWG'),
                          key: const Key('total_zig'),
                          style: DT.cardNumber.copyWith(color: DT.onLime)),
                    const SizedBox(height: 4),
                    Text(
                        unpriced.isNotEmpty
                            ? 'No rate yet for ${unpriced.join(', ')}; set one in Profile'
                            : (mixed ? 'About ${formatCents(worth)} in all at today\'s rate' : 'Across all your wallets'),
                        key: const Key('total_all'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DT.body.copyWith(color: DT.onLime.withValues(alpha: 0.7))),
                  ]),
                  Row(children: [
                    Expanded(
                      child: Row(children: [
                        Flexible(child: _HeroChip('${wallets.length} wallet${wallets.length == 1 ? '' : 's'}')),
                        if (investments != 0) ...[
                          const SizedBox(width: 6),
                          Flexible(child: _HeroChip('${formatCents(investments)} invested')),
                        ],
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Text(holdsZig ? 'USD · ZiG' : 'USD', style: DT.captionStrong.copyWith(color: DT.onLime)),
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
            SizedBox(height: shares != null || addons.rounds ? 10 : 22),
            const LoansCard(),
            const SizedBox(height: 22),
            SectionHeader(
              'Your wallets',
              action: accounts.isEmpty ? null : 'Update balances',
              actionKey: const Key('update_balances'),
              onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BalancesNowScreen())),
            ),
            if (accounts.isEmpty)
              EmptyState(
                icon: Iconsax.wallet_add_copy,
                message: 'No wallets yet. Add where you keep money: cash, EcoCash, a bank card.',
                actionKey: const Key('empty_add_wallet'),
                actionLabel: 'Add a wallet',
                onAction: addWallet,
              )
            else
              for (final w in wallets) _WalletRow(wallet: w),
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
            style: DT.captionStrong.copyWith(color: DT.onLime)),
      );
}

/// A wallet as a plain row, like Home's Recent list, with each balance on its own line.
class _WalletRow extends StatelessWidget {
  const _WalletRow({required this.wallet});
  final Wallet wallet;

  (IconData, Color) get _look => switch (wallet.accountType) {
        'cash' => (Iconsax.moneys_copy, DT.limeInk),
        'mobile_money' => (Iconsax.mobile_copy, DT.sky),
        'investment' => (Iconsax.chart_success_copy, DT.amber),
        _ => (Iconsax.card_copy, DT.purple),
      };

  String get _subtitle {
    final codes = wallet.currencies.map(currencyLabel).join(' · ');
    if (wallet.accountType == 'investment') return '$codes · Investment';
    if (wallet.isDual) return codes;
    return '$codes · ${_tariffLabel(wallet.balances.single.account.tariff)}';
  }

  @override
  Widget build(BuildContext context) {
    final (icon, color) = _look;
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HistoryScreen(walletId: wallet.id))),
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
              Text(wallet.name, style: DT.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(_subtitle, style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final b in wallet.balances)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(formatMoney(b.balanceCents, b.account.currency),
                      style: (b == wallet.balances.first ? DT.bodyStrong : DT.captionStrong)
                          .copyWith(color: b.balanceCents < 0 ? DT.danger : DT.text)),
                ),
            ]),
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
  final Map<String, TextEditingController> _opening = {};
  String _type = 'cash';

  /// usd | zig | both | other (not for investments).
  String _holds = 'usd';
  String _otherCurrency = 'ZAR';
  String _investmentCurrency = 'USD';
  TariffType? _tariff;
  bool _saving = false;

  static final _others = supportedCurrencies.where((c) => c != 'USD' && c != 'ZWG').toList();

  List<String> get _currencies {
    if (_type == 'investment') return [_investmentCurrency];
    return switch (_holds) {
      'zig' => const ['ZWG'],
      'both' => const ['USD', 'ZWG'],
      'other' => [_otherCurrency],
      _ => const ['USD'],
    };
  }

  TextEditingController _field(String currency) => _opening.putIfAbsent(currency, TextEditingController.new);

  int? _cents(String currency) {
    final t = _field(currency).text.trim();
    return t.isEmpty ? 0 : parseToCents(t);
  }

  @override
  void dispose() {
    _name.dispose();
    for (final c in _opening.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currencies = _currencies;
    final single = _type != 'investment' && currencies.length == 1;
    final tariff = _tariff ?? defaultTariff(_type, currencies.first);
    final valid = _name.text.trim().isNotEmpty && currencies.every((c) => _cents(c) != null);
    return FormSheet(
      title: 'Add wallet',
      icon: Iconsax.wallet_2_copy,
      submitLabel: 'Add wallet',
      submitKey: const Key('wallet_save'),
      onSubmit: valid && !_saving
          ? () async {
              if (_saving) return; // a double tap is one wallet
              setState(() => _saving = true);
              final dataVersion = ref.read(dataVersionProvider.notifier);
              await ref.read(accountRepositoryProvider).createWallet(
                    name: _name.text.trim(),
                    accountType: _type,
                    openingByCurrency: {for (final c in currencies) c: _cents(c)!},
                    tariffByCurrency: single ? {currencies.single: tariff} : null,
                    now: ref.read(clockProvider)(),
                  );
              dataVersion.state++;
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
          onChanged: (v) => setState(() {
            _type = v;
            _tariff = null;
          }),
        ),
        if (_type == 'investment')
          ChoiceChips<String>(
            label: 'Currency',
            keyPrefix: 'wcur',
            options: [for (final c in supportedCurrencies) (c, currencyLabel(c), c.toLowerCase())],
            selected: _investmentCurrency,
            onChanged: (v) => setState(() => _investmentCurrency = v),
          )
        else ...[
          ChoiceChips<String>(
            label: 'Holds',
            keyPrefix: 'wholds',
            options: const [
              ('usd', 'USD', 'usd'),
              ('zig', 'ZiG', 'zig'),
              ('both', 'USD and ZiG', 'both'),
              ('other', 'Other', 'other'),
            ],
            selected: _holds,
            onChanged: (v) => setState(() {
              _holds = v;
              _tariff = null;
            }),
          ),
          if (_holds == 'other')
            ChoiceChips<String>(
              label: 'Currency',
              keyPrefix: 'wcur',
              options: [for (final c in _others) (c, c, c.toLowerCase())],
              selected: _otherCurrency,
              onChanged: (v) => setState(() => _otherCurrency = v),
            ),
          if (single)
            ChoiceChips<TariffType>(
              label: 'Fees when sending',
              keyPrefix: 'wfee',
              options: const [
                (TariffType.none, 'No fees', 'none'),
                (TariffType.ecocashUsd, 'EcoCash USD', 'ecocashUsd'),
                (TariffType.ecocashZig, 'EcoCash ZiG 2.5%', 'ecocashZig'),
                (TariffType.imtt2Percent, 'IMTT 2%', 'imtt2Percent'),
              ],
              selected: tariff,
              onChanged: (v) => setState(() => _tariff = v),
            )
          else
            Text(_bothFeesLabel, style: DT.caption),
        ],
        for (final c in currencies)
          DTextField(
            key: Key('wallet_opening_$c'),
            controller: _field(c),
            label: '${_type == 'investment' ? 'Value' : 'Balance'} now${currencies.length > 1 ? ' (${currencyLabel(c)})' : ''}',
            hint: '0.00',
            prefix: '${formatMoney(0, c).replaceAll('0.00', '').trim()} ',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
      ],
    );
  }

  String get _bothFeesLabel => switch (_type) {
        'mobile_money' => 'Fees: EcoCash USD tariff on USD, EcoCash ZiG tariff on ZiG.',
        'bank' => 'Fees: IMTT 2% on both.',
        _ => 'No fees.',
      };
}
