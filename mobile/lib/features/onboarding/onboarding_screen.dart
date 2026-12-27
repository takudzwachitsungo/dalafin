import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/ui/kit.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/utils/tariff_calculator.dart';
import '../../core/fees/fee_engine.dart';
import '../../core/fees/fee_rules_provider.dart';
import '../../domain/budget_engine.dart';
import '../../domain/models.dart';
import '../log_spend/presentation/screens/log_spend_screen.dart' show expenseCategories;
import '../settings/preferences.dart';

class _WalletDraft {
  _WalletDraft(this.name, this.accountType, this.tariff, {this.currency = 'USD', this.enabled = true});
  final String name;
  final String accountType;
  final TariffType tariff;
  final String currency;
  bool enabled;
  final TextEditingController opening = TextEditingController();
}

/// The guided tour after sign-up: plan, wallets, a first spend and a reminder
/// (both skippable), then the daily number. Each step does the real thing.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;
  bool _saving = false;

  final _income = TextEditingController();
  final _fixed = TextEditingController();
  final _savings = TextEditingController();
  final _spend = TextEditingController();
  String _spendCategory = expenseCategories.first;

  /// "HH:mm" for the daily reminder, or null for none.
  String? _reminder;

  static const _pageCount = 5;

  final _wallets = [
    _WalletDraft('USD Cash', 'cash', TariffType.none),
    _WalletDraft('EcoCash USD', 'mobile_money', TariffType.ecocashUsd),
    _WalletDraft('Bank Card', 'bank', TariffType.imtt2Percent),
    _WalletDraft('EcoCash ZiG', 'mobile_money', TariffType.ecocashZig, currency: 'ZWG', enabled: false),
  ];

  @override
  void dispose() {
    _pages.dispose();
    _income.dispose();
    _fixed.dispose();
    _savings.dispose();
    _spend.dispose();
    for (final w in _wallets) {
      w.opening.dispose();
    }
    super.dispose();
  }

  int? get _incomeCents {
    final v = parseToCents(_income.text.trim());
    return v == null || v == 0 ? null : v;
  }

  int _optionalCents(TextEditingController c) => parseToCents(c.text.trim()) ?? 0;

  BudgetSettings _draftSettings() {
    final now = ref.read(clockProvider)();
    return BudgetSettings(
      monthlyIncomeCents: _incomeCents ?? 0,
      fixedExpensesCents: _optionalCents(_fixed),
      savingsTargetCents: _optionalCents(_savings),
      onboarded: true,
      startDate: DateTime(now.year, now.month, now.day),
    );
  }

  bool get _canContinue => switch (_page) {
        0 => _incomeCents != null,
        1 => _wallets.any((w) => w.enabled),
        _ => true,
      };

  void _next() {
    FocusScope.of(context).unfocus();
    _pages.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  /// Clears the optional step's answer and moves on.
  void _skip() {
    if (_page == 2) _spend.clear();
    if (_page == 3) _reminder = null;
    _next();
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    final settings = _draftSettings();
    final repo = ref.read(accountRepositoryProvider);
    final now = ref.read(clockProvider)();
    var order = 0;
    Account? firstWallet;
    for (final w in _wallets.where((w) => w.enabled)) {
      final account = Account(
        id: const Uuid().v4(),
        name: w.name,
        accountType: w.accountType,
        currency: w.currency,
        openingBalanceCents: _optionalCents(w.opening),
        tariff: w.tariff,
        // Stagger creation times so wallets keep the order shown here.
        createdAt: now.add(Duration(milliseconds: order++)),
      );
      await repo.create(account);
      firstWallet ??= account;
    }
    await ref.read(settingsProvider.notifier).save(settings);
    final spent = _optionalCents(_spend);
    if (spent > 0 && firstWallet != null) {
      await ref.read(transactionActionsProvider).add(Txn(
            id: const Uuid().v4(),
            type: TxnType.expense,
            accountId: firstWallet.id,
            amountCents: spent,
            feeCents: quoteFee(ref.read(feeRulesProvider), spent, providerFor(firstWallet.tariff),
                    kindsFor(providerFor(firstWallet.tariff)).first, firstWallet.currency)
                .chargeCents,
            kind: kindsFor(providerFor(firstWallet.tariff)).first,
            category: _spendCategory,
            occurredAt: now,
          ));
    }
    final reminder = _reminder;
    if (reminder != null) {
      final parts = reminder.split(':');
      await ref
          .read(reminderProvider.notifier)
          .set(TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])));
    }
    ref.read(dataVersionProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('onboarding'),
      backgroundColor: DT.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(DT.gutter, 12, DT.gutter, 0),
              child: SizedBox(
                height: 44,
                child: Row(children: [
                  if (_page > 0) ...[
                    RoundIconButton(
                      key: const Key('onboarding_back'),
                      icon: Iconsax.arrow_left_copy,
                      tooltip: 'Back',
                      onPressed: () => _pages.previousPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: Row(children: [
                      for (var i = 0; i < _pageCount; i++)
                        Expanded(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: i <= _page ? DT.lime : DT.surfaceHigh,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(width: 14),
                  Text('${_page + 1} of $_pageCount', style: DT.caption.copyWith(fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (p) => setState(() => _page = p),
                children: [_budgetPage(), _walletsPage(), _spendPage(), _reminderPage(), _summaryPage()],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(DT.gutter, 8, DT.gutter, 16),
              child: _page < _pageCount - 1
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                      PrimaryButton(
                        buttonKey: const Key('onboarding_next'),
                        label: 'Next',
                        icon: Iconsax.arrow_right_3_copy,
                        onPressed: _canContinue ? _next : null,
                      ),
                      if (_page == 2 || _page == 3) ...[
                        const SizedBox(height: 6),
                        GhostButton(
                          buttonKey: const Key('onboarding_skip'),
                          label: 'Skip for now',
                          color: DT.text2,
                          onPressed: _skip,
                        ),
                      ],
                    ])
                  : PrimaryButton(
                      buttonKey: const Key('onboarding_finish'),
                      label: 'Start tracking',
                      onPressed: _saving ? null : _finish,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _title(String title, String subtitle) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: DT.hero.copyWith(fontSize: 30, letterSpacing: -0.8, height: 1.15)),
          const SizedBox(height: 10),
          Text(subtitle, style: DT.body.copyWith(fontSize: 15, color: DT.text2, height: 1.45)),
          const SizedBox(height: 28),
        ],
      );

  Widget _moneyField(String key, TextEditingController c, String label, {String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: DTextField(
          key: Key(key),
          controller: c,
          label: label,
          hint: hint,
          prefix: r'$ ',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
      );

  Widget _budgetPage() => ListView(
        padding: const EdgeInsets.fromLTRB(DT.gutter, 28, DT.gutter, 16),
        children: [
          _title('Your monthly money', "Let's work out how much you can safely spend each day."),
          _moneyField('income_field', _income, 'Monthly income (USD)', hint: 'e.g. 600'),
          _moneyField('fixed_field', _fixed, 'Fixed bills each month', hint: 'Rent, ZESA, school fees, data'),
          _moneyField('savings_field', _savings, 'Savings target each month', hint: 'Optional'),
        ],
      );

  Widget _walletsPage() => ListView(
        padding: const EdgeInsets.fromLTRB(DT.gutter, 28, DT.gutter, 16),
        children: [
          _title('Your wallets', 'Turn on where you keep money and enter what is in each right now.'),
          for (final w in _wallets) ...[
            DCard(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Column(children: [
                Row(children: [
                  IconTile(icon: _walletIcon(w.accountType), color: w.enabled ? DT.limeInk : DT.text3, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(w.name, style: DT.label.copyWith(fontSize: 15)),
                      const SizedBox(height: 2),
                      Text(_tariffLabel(w.tariff), style: DT.caption),
                    ]),
                  ),
                  Switch(
                    value: w.enabled,
                    activeTrackColor: DT.lime,
                    activeThumbColor: DT.onLime,
                    inactiveTrackColor: DT.surfaceHigh,
                    onChanged: (v) => setState(() => w.enabled = v),
                  ),
                ]),
                if (w.enabled) ...[
                  const SizedBox(height: 12),
                  DTextField(
                    key: Key('opening_${w.name}'),
                    controller: w.opening,
                    label: 'Balance now (${w.currency == 'ZWG' ? 'ZiG' : w.currency})',
                    hint: '0.00',
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 10),
          ],
        ],
      );

  Widget _spendPage() => ListView(
        padding: const EdgeInsets.fromLTRB(DT.gutter, 28, DT.gutter, 16),
        children: [
          _title('Log something you bought today',
              'A drink, transport, airtime. This is what you\'ll do each day: it takes a few seconds.'),
          _moneyField('tour_spend_amount', _spend, 'How much? (USD)', hint: 'e.g. 2'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final cat in expenseCategories)
              SelectPill(
                key: Key('tour_cat_$cat'),
                label: cat,
                icon: DT.categoryIcon(cat),
                color: DT.categoryColor(cat),
                selected: _spendCategory == cat,
                onTap: () => setState(() => _spendCategory = cat),
              ),
          ]),
          const SizedBox(height: 16),
          Text('It comes out of your first wallet. You can change that later.', style: DT.caption),
        ],
      );

  Widget _reminderPage() {
    Widget option(String hhmm, String label, IconData icon) {
      final on = _reminder == hhmm;
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: DCard(
          key: Key('tour_rem_${hhmm.replaceAll(':', '')}'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          onTap: () => setState(() => _reminder = on ? null : hhmm),
          child: Row(children: [
            IconTile(icon: icon, color: on ? DT.limeInk : DT.text2, size: 40),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: DT.label.copyWith(fontSize: 15))),
            Text(hhmm, style: DT.label.copyWith(color: DT.text2)),
            const SizedBox(width: 10),
            Icon(on ? Iconsax.tick_circle : Iconsax.record_copy, color: on ? DT.limeInk : DT.text3, size: 22),
          ]),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(DT.gutter, 28, DT.gutter, 16),
      children: [
        _title('When should Dalafin remind you?', 'One nudge a day to log what you spent. Change it any time in Profile.'),
        option('08:00', 'Morning', Iconsax.sun_1_copy),
        option('13:00', 'Lunchtime', Iconsax.coffee_copy),
        option('19:30', 'Evening', Iconsax.moon_copy),
      ],
    );
  }

  Widget _summaryPage() {
    final settings = _draftSettings();
    final limit = dailyLimitCents(settings, ref.read(clockProvider)());
    return ListView(
      padding: const EdgeInsets.fromLTRB(DT.gutter, 28, DT.gutter, 16),
      children: [
        _title("You're set", 'Spend within this each day. Unspent money rolls over, up to 3 days\' worth.'),
        HeroCard(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 26),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Your safe daily spend', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            MoneyText(limit, style: DT.hero.copyWith(color: DT.onLime, fontSize: 46, letterSpacing: -1.4)),
            const SizedBox(height: 28),
            Text(
              '${formatCents(settings.monthlyIncomeCents)} income − ${formatCents(settings.fixedExpensesCents)} bills'
              ' − ${formatCents(settings.savingsTargetCents)} savings',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        DCard(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            IconTile(icon: Iconsax.lock_copy, color: DT.limeInk, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Your wallets and spending are kept on this phone. Back them up any time from Profile.',
                  style: DT.body.copyWith(color: DT.text2, height: 1.4)),
            ),
          ]),
        ),
      ],
    );
  }

  static IconData _walletIcon(String type) => switch (type) {
        'mobile_money' => Iconsax.mobile_copy,
        'bank' => Iconsax.card_copy,
        _ => Iconsax.money_copy,
      };

  static String _tariffLabel(TariffType t) => switch (t) {
        TariffType.none => 'No fees',
        TariffType.ecocashUsd => 'EcoCash USD tariff applied',
        TariffType.ecocashZig => 'EcoCash ZiG tariff (2.5%)',
        TariffType.imtt2Percent => '2% IMTT on card/transfer',
      };
}
