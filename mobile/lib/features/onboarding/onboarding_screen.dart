import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/constants/app_colors.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/utils/tariff_calculator.dart';
import '../../domain/budget_engine.dart';
import '../../domain/models.dart';

class _WalletDraft {
  _WalletDraft(this.name, this.accountType, this.tariff, {this.currency = 'USD', this.enabled = true});
  final String name;
  final String accountType;
  final TariffType tariff;
  final String currency;
  bool enabled;
  final TextEditingController opening = TextEditingController();
}

/// First-run setup: budget numbers, wallets, then the resulting daily limit.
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

  Future<void> _finish() async {
    setState(() => _saving = true);
    final settings = _draftSettings();
    final repo = ref.read(accountRepositoryProvider);
    final now = ref.read(clockProvider)();
    var order = 0;
    for (final w in _wallets.where((w) => w.enabled)) {
      await repo.create(Account(
        id: const Uuid().v4(),
        name: w.name,
        accountType: w.accountType,
        currency: w.currency,
        openingBalanceCents: _optionalCents(w.opening),
        tariff: w.tariff,
        // Stagger creation times so wallets keep the order shown here.
        createdAt: now.add(Duration(milliseconds: order++)),
      ));
    }
    await ref.read(settingsProvider.notifier).save(settings);
    ref.read(dataVersionProvider.notifier).state++;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('onboarding'),
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Row(
                children: List.generate(
                  3,
                  (i) => Expanded(
                    child: Container(
                      height: 4,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i <= _page ? AppColors.primaryEmerald : AppColors.glassBorder,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (p) => setState(() => _page = p),
                children: [_budgetPage(), _walletsPage(), _summaryPage()],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: SizedBox(
                width: double.infinity,
                child: _page < 2
                    ? ElevatedButton(
                        key: const Key('onboarding_next'),
                        onPressed: _canContinue ? _next : null,
                        style: _buttonStyle(),
                        child: const Text('Next', style: _buttonText),
                      )
                    : ElevatedButton(
                        key: const Key('onboarding_finish'),
                        onPressed: _saving ? null : _finish,
                        style: _buttonStyle(),
                        child: const Text('Start tracking', style: _buttonText),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _buttonText = TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold);

  ButtonStyle _buttonStyle() => ElevatedButton.styleFrom(
        backgroundColor: AppColors.textPrimary,
        disabledBackgroundColor: AppColors.glassBorder,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      );

  Widget _title(String title, String subtitle) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
          const SizedBox(height: 6),
          Text(subtitle, style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
          const SizedBox(height: 24),
        ],
      );

  Widget _moneyField(String key, TextEditingController c, String label, {String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextField(
          key: Key(key),
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            prefixText: r'$ ',
            filled: true,
            fillColor: AppColors.surface,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
      );

  Widget _budgetPage() => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _title('Welcome to Dalafin', "Let's work out how much you can safely spend each day."),
          _moneyField('income_field', _income, 'Monthly income (USD)', hint: 'e.g. 600'),
          _moneyField('fixed_field', _fixed, 'Fixed bills each month', hint: 'Rent, ZESA, school fees, data'),
          _moneyField('savings_field', _savings, 'Savings target each month', hint: 'Optional'),
        ],
      );

  Widget _walletsPage() => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _title('Your wallets', 'Turn on where you keep money and enter what is in each right now.'),
          for (final w in _wallets)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(w.name, style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                            Text(_tariffLabel(w.tariff),
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                      Switch(
                        value: w.enabled,
                        activeTrackColor: AppColors.primaryEmerald,
                        onChanged: (v) => setState(() => w.enabled = v),
                      ),
                    ],
                  ),
                  if (w.enabled)
                    TextField(
                      key: Key('opening_${w.name}'),
                      controller: w.opening,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Balance now (${w.currency})',
                        hintText: '0.00',
                        isDense: true,
                      ),
                    ),
                ],
              ),
            ),
        ],
      );

  Widget _summaryPage() {
    final settings = _draftSettings();
    final limit = dailyLimitCents(settings, ref.read(clockProvider)());
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _title("You're set", 'Spend within this each day. Unspent money rolls over for up to 3 days.'),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.safeBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.safeGreen.withValues(alpha: 0.3)),
          ),
          child: Column(
            children: [
              const Text('Your safe daily spend', style: TextStyle(color: AppColors.textSecondary)),
              const SizedBox(height: 8),
              Text(formatCents(limit),
                  style: const TextStyle(fontSize: 44, fontWeight: FontWeight.bold, color: AppColors.safeGreen)),
              const SizedBox(height: 8),
              Text(
                '${formatCents(settings.monthlyIncomeCents)} income − ${formatCents(settings.fixedExpensesCents)} bills'
                ' − ${formatCents(settings.savingsTargetCents)} savings',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _tariffLabel(TariffType t) => switch (t) {
        TariffType.none => 'No fees',
        TariffType.ecocashUsd => 'EcoCash USD tariff applied',
        TariffType.ecocashZig => 'EcoCash ZiG tariff (2.5%)',
        TariffType.imtt2Percent => '2% IMTT on card/transfer',
      };
}
