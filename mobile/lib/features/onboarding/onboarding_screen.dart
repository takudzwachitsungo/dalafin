import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/bills/bill_catalog.dart';
import '../../core/fees/fee_rules_provider.dart';
import '../../core/ui/kit.dart';
import '../../core/money/money.dart';
import '../../core/money/rates.dart';
import '../../core/providers.dart';
import '../../data/account_repository.dart';
import '../../data/setup_repository.dart';
import '../../domain/budget_engine.dart';
import '../../domain/models.dart';
import '../../domain/quick_spend.dart';
import '../../domain/recurring.dart';
import '../../domain/wallets.dart' show defaultTariff;
import '../recurring/add_bill_screen.dart';
import '../recurring/income_rule_sheet.dart' show parseMonthDay, weekdayShort;
import '../recurring/recurring_actions.dart' show planCentsFor;
import '../settings/preferences.dart';
import '../wallets/balance_picker.dart' show currencyLabel;

/// A wallet on "Your money now", with what it holds in USD and ZiG.
class _WalletDraft {
  _WalletDraft(this.slug, this.name, this.accountType, this.caption);
  final String slug;
  final String name;
  final String accountType;
  final String caption;
  bool enabled = true;
  final usd = TextEditingController();
  final zig = TextEditingController();

  void dispose() {
    usd.dispose();
    zig.dispose();
  }
}

/// A regular income being set up.
class _IncomeDraft {
  _IncomeDraft(String title, DateTime today)
      : title = TextEditingController(text: title),
        day = TextEditingController(text: '${today.day}'),
        weekday = today.weekday;
  final TextEditingController title;
  final amount = TextEditingController();
  final TextEditingController day;
  String currency = 'USD';
  Repeat repeat = Repeat.monthly;
  int weekday;

  /// The wallet picked; null (or one since turned off) means the first wallet.
  String? walletSlug;

  int get cents => parseToCents(amount.text.trim()) ?? 0;
  bool get complete => cents > 0 && (repeat != Repeat.monthly || parseMonthDay(day.text) != null);

  void dispose() {
    title.dispose();
    amount.dispose();
    day.dispose();
  }
}

/// An everyday spend offered as a one-tap quick spend, off until picked.
class _QuickDraft {
  _QuickDraft(this.label, this.category, String amount) : amount = TextEditingController(text: amount);
  final String label;
  final String category;
  final TextEditingController amount;
  bool on = false;

  int get cents => parseToCents(amount.text.trim()) ?? 0;
}

enum _Step { money, income, bills, plan, reminder, summary }

/// Get started: what you have now, what comes in, the bills and everyday spends that go
/// out, the plan it makes, a reminder, then the daily number. Income, bills and the
/// reminder can be skipped.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;
  bool _saving = false;

  /// The wallets are in, so trying again must not add them twice.
  bool _setupSaved = false;

  static const _steps = _Step.values;
  static const _skippable = {_Step.income, _Step.bills, _Step.reminder};
  _Step get _step => _steps[_page];

  final _income = TextEditingController();
  final _fixed = TextEditingController();
  final _savings = TextEditingController();

  /// Once the person types their own monthly income, it stops following their income list.
  bool _incomeTyped = false;

  /// The same for fixed bills and the bills they picked.
  bool _fixedTyped = false;

  /// "HH:mm" for the daily reminder, or null for none.
  String? _reminder;

  final _wallets = [
    _WalletDraft('cash', 'Cash', 'cash', 'Notes and coins'),
    _WalletDraft('ecocash', 'EcoCash', 'mobile_money', 'EcoCash fees are worked out for you'),
    _WalletDraft('bank', 'Bank', 'bank', '2% IMTT is added on card and transfers'),
  ];
  final _incomes = <_IncomeDraft>[];
  final _bills = <BillChoice>[];
  final _quick = [
    _QuickDraft('Kombi', 'Transport', '1.00'),
    _QuickDraft('Lunch', 'Food & Dining', '3.00'),
    _QuickDraft('Airtime', 'Airtime & Data', '1.00'),
    _QuickDraft('Bread', 'Groceries', '1.00'),
  ];

  @override
  void initState() {
    super.initState();
    // Rates turn ZiG income and bills into the USD plan; the catalog has the bills' prices.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(ratesProvider.notifier).refreshIfStale();
      ref.read(billCatalogProvider.notifier).refreshIfStale();
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    _income.dispose();
    _fixed.dispose();
    _savings.dispose();
    for (final w in _wallets) {
      w.dispose();
    }
    for (final i in _incomes) {
      i.dispose();
    }
    for (final q in _quick) {
      q.amount.dispose();
    }
    super.dispose();
  }

  List<_WalletDraft> get _enabled => [for (final w in _wallets) if (w.enabled) w];

  /// The wallet an income goes into: the one picked while it's on, else the first that is.
  _WalletDraft? _walletFor(String? slug) =>
      _enabled.where((w) => w.slug == slug).firstOrNull ?? _enabled.firstOrNull;

  int? get _incomeCents {
    final v = parseToCents(_income.text.trim());
    return v == null || v == 0 ? null : v;
  }

  int _optionalCents(TextEditingController c) => parseToCents(c.text.trim()) ?? 0;

  /// Empty, or an amount we can read. A typo must not be saved as 0.
  static bool _readable(TextEditingController c) => c.text.trim().isEmpty || parseToCents(c.text.trim()) != null;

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

  bool get _canContinue => switch (_step) {
        _Step.money => _enabled.isNotEmpty && _enabled.every((w) => _readable(w.usd) && _readable(w.zig)),
        _Step.income => _incomes.every((i) => i.complete),
        _Step.bills => _quick.every((q) => !q.on || q.cents > 0),
        _Step.plan => _incomeCents != null && _readable(_fixed) && _readable(_savings),
        _ => true,
      };

  /// Fills the plan from the steps before it, until the person types their own figures.
  void _fillPlan() {
    final rates = ref.read(ratesProvider);
    if (!_incomeTyped) {
      final total = _incomes.fold<int>(
          0, (sum, i) => sum + (rates.toUsdCents(monthlyEquivalentCents(i.cents, i.repeat), i.currency) ?? 0));
      _income.text = total == 0 ? '' : _amountText(total);
    }
    if (!_fixedTyped) _fixed.text = _billsCents == 0 ? '' : _amountText(_billsCents);
  }

  /// A bill's monthly USD cost from the first wallet, fees included; null with no rate.
  int? _billCents(BillChoice b) => planCentsFor(
        b.amountCents,
        Repeat.monthly,
        currency: b.currency,
        tariff: defaultTariff((_enabled.firstOrNull ?? _wallets.first).accountType, b.currency),
        fees: ref.read(feeRulesProvider),
        rates: ref.read(ratesProvider),
      );

  int get _billsCents => _bills.fold<int>(0, (sum, b) => sum + (_billCents(b) ?? 0));

  /// Changes the bills picked. A fixed-bills figure they typed moves by the same amount, since
  /// what these bills log is left out of daily spending and has to be in the plan.
  void _changeBills(VoidCallback change) {
    final before = _billsCents;
    change();
    if (_fixedTyped) _fixed.text = _amountText(math.max(0, _optionalCents(_fixed) + _billsCents - before));
  }

  static String _amountText(int cents) => '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

  void _next() {
    FocusScope.of(context).unfocus();
    _fillPlan();
    _pages.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  /// Clears the optional step's answer and moves on.
  void _skip() {
    if (_step == _Step.income) _removeIncomes([..._incomes]);
    if (_step == _Step.bills) {
      _changeBills(_bills.clear);
      for (final q in _quick) {
        q.on = false;
      }
    }
    if (_step == _Step.reminder) _reminder = null;
    _next();
  }

  void _removeIncomes(List<_IncomeDraft> gone) {
    setState(() => _incomes.removeWhere(gone.contains));
    // Their fields are still on screen until this frame ends.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final i in gone) {
        i.dispose();
      }
    });
  }

  Future<void> _addBill() async {
    FocusScope.of(context).unfocus();
    final bill = await Navigator.push(
        context, MaterialPageRoute<BillChoice>(builder: (_) => const AddBillScreen(pickOnly: true)));
    if (bill != null && mounted) setState(() => _changeBills(() => _bills.add(bill)));
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    // Saving the settings swaps this screen for Home, so take what's needed after that now.
    final reminders = ref.read(reminderProvider.notifier);
    final dataVersion = ref.read(dataVersionProvider.notifier);
    final settings = ref.read(settingsProvider.notifier);
    final draft = _draftSettings();
    try {
      if (!_setupSaved) await _saveSetup();
      _setupSaved = true;
      await settings.save(draft);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(context, "Couldn't save your setup. Try again.", kind: ToastKind.error);
      return;
    }
    final reminder = _reminder;
    if (reminder != null) {
      final parts = reminder.split(':');
      await reminders.set(TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])));
    }
    dataVersion.state++;
  }

  /// Wallets, rules and quick spends, saved in one go.
  Future<void> _saveSetup() async {
    final now = ref.read(clockProvider)();
    final first = _enabled.first.slug;
    String slugOf(_IncomeDraft i) => _walletFor(i.walletSlug)!.slug;

    /// Whether the wallet needs a ZiG balance: money in it now, or income or a bill that uses one.
    bool needsZig(_WalletDraft w) =>
        w.zig.text.trim().isNotEmpty ||
        _incomes.any((i) => i.currency == 'ZWG' && slugOf(i) == w.slug) ||
        (w.slug == first && _bills.any((b) => b.currency == 'ZWG'));
    final created = {
      for (final (i, w) in _enabled.indexed)
        w.slug: AccountRepository.walletRows(
          name: w.name,
          accountType: w.accountType,
          openingByCurrency: {'USD': _optionalCents(w.usd), if (needsZig(w)) 'ZWG': _optionalCents(w.zig)},
          // Stagger creation times so wallets keep the order shown here.
          now: now.add(Duration(milliseconds: i * 10)),
        ),
    };
    String idIn(String slug, String currency) => created[slug]!.firstWhere((a) => a.currency == currency).id;

    // What came in today is already in the balances typed, so income and bills start tomorrow.
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    await SetupRepository(ref.read(databaseProvider)).save(
      accounts: [for (final rows in created.values) ...rows],
      rules: [
        for (final i in _incomes)
          RecurringRule(
            id: const Uuid().v4(),
            type: RecurringType.income,
            amountCents: i.cents,
            category: 'Income',
            note: i.title.text.trim().isEmpty ? 'Salary' : i.title.text.trim(),
            accountId: idIn(slugOf(i), i.currency),
            repeat: i.repeat,
            weekday: i.weekday,
            monthDay: parseMonthDay(i.day.text) ?? now.day,
            startDay: tomorrow,
          ),
        // Saved directly, not through RecurringActions: the plan's fixed bills already count these.
        for (final b in _bills)
          RecurringRule(
            id: const Uuid().v4(),
            amountCents: b.amountCents,
            category: b.category,
            note: b.name,
            accountId: idIn(first, b.currency),
            repeat: Repeat.monthly,
            monthDay: b.monthDay,
            startDay: tomorrow,
            fixed: true,
            planCents: _billCents(b) ?? 0,
          ),
      ],
      quickSpends: [
        for (final (i, q) in _quick.where((q) => q.on).indexed)
          QuickSpend(
            id: const Uuid().v4(),
            label: q.label,
            amountCents: q.cents,
            category: q.category,
            accountId: idIn(first, 'USD'),
            position: i,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Rates can arrive while the plan is already showing.
    ref.listen(ratesProvider, (_, __) => setState(_fillPlan));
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
                      for (var i = 0; i < _steps.length; i++)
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
                  Text('${_page + 1} of ${_steps.length}', style: DT.caption.copyWith(fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (p) => setState(() => _page = p),
                children: [
                  for (final step in _steps)
                    switch (step) {
                      _Step.money => _moneyPage(),
                      _Step.income => _incomePage(),
                      _Step.bills => _billsPage(),
                      _Step.plan => _planPage(),
                      _Step.reminder => _reminderPage(),
                      _Step.summary => _summaryPage(),
                    },
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(DT.gutter, 8, DT.gutter, 16),
              child: _page < _steps.length - 1
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                      PrimaryButton(
                        buttonKey: const Key('onboarding_next'),
                        label: 'Next',
                        icon: Iconsax.arrow_right_3_copy,
                        onPressed: _canContinue ? _next : null,
                      ),
                      if (_skippable.contains(_step)) ...[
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

  Widget _moneyField(String key, TextEditingController c, String label,
          {String? hint, String currency = 'USD', VoidCallback? onTyped, bool needed = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: DTextField(
          key: Key(key),
          controller: c,
          label: label,
          hint: hint,
          prefix: currency == 'USD' ? r'$ ' : '${currencyLabel(currency)} ',
          errorText: !_readable(c)
              ? 'Type it like 1200.50'
              : needed && _optionalCents(c) == 0
                  ? 'Type a price'
                  : null,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() => onTyped?.call()),
        ),
      );

  Widget _moneyPage() => ListView(
        padding: const EdgeInsets.fromLTRB(DT.gutter, 28, DT.gutter, 16),
        children: [
          _title('How much do you have right now?',
              'Type what is in each one today, in USD, ZiG or both. Turn off any you don\'t use.'),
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
                      Text(w.caption, style: DT.caption),
                    ]),
                  ),
                  Switch(
                    key: Key('ob_wallet_${w.slug}'),
                    value: w.enabled,
                    activeTrackColor: DT.lime,
                    activeThumbColor: DT.onLime,
                    inactiveTrackColor: DT.surfaceHigh,
                    onChanged: (v) => setState(() => w.enabled = v),
                  ),
                ]),
                if (w.enabled) ...[
                  const SizedBox(height: 12),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: _moneyField('ob_${w.slug}_USD', w.usd, 'USD now', hint: '0.00')),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _moneyField('ob_${w.slug}_ZWG', w.zig, 'ZiG now', hint: 'If any', currency: 'ZWG')),
                  ]),
                ],
              ]),
            ),
            const SizedBox(height: 10),
          ],
        ],
      );

  Widget _incomePage() => ListView(
        padding: const EdgeInsets.fromLTRB(DT.gutter, 28, DT.gutter, 16),
        children: [
          _title('Money that comes in regularly',
              'Salary, rent you collect, a weekly job. Dalafin adds it to the wallet on the day, starting tomorrow.'),
          for (var i = 0; i < _incomes.length; i++) ...[_incomeCard(i), const SizedBox(height: 12)],
          GhostButton(
            buttonKey: const Key('ob_add_income'),
            label: _incomes.isEmpty ? 'Add income' : 'Add another',
            icon: Iconsax.add_copy,
            onPressed: () => setState(() => _incomes
                .add(_IncomeDraft(_incomes.isEmpty ? 'Salary' : 'Other income', ref.read(clockProvider)()))),
          ),
        ],
      );

  Widget _incomeCard(int i) {
    final d = _incomes[i];
    final monthly = d.repeat == Repeat.monthly;
    return DCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: DTextField(key: Key('ob_inc_title_$i'), controller: d.title, label: 'What is it?', hint: 'Salary')),
          IconButton(
            key: Key('ob_inc_remove_$i'),
            tooltip: 'Remove',
            icon: Icon(Iconsax.trash_copy, color: DT.text2, size: 20),
            onPressed: () => _removeIncomes([d]),
          ),
        ]),
        const SizedBox(height: 14),
        _moneyField('ob_inc_amount_$i', d.amount, 'Amount', hint: '0.00', currency: d.currency),
        ChoiceChips<String>(
          label: 'Paid in',
          keyPrefix: 'ob_inc_cur_$i',
          options: const [('USD', 'USD', 'USD'), ('ZWG', 'ZiG', 'ZWG')],
          selected: d.currency,
          onChanged: (c) => setState(() => d.currency = c),
        ),
        const SizedBox(height: 14),
        ChoiceChips<Repeat>(
          label: 'How often',
          keyPrefix: 'ob_inc_rep_$i',
          options: const [(Repeat.monthly, 'Every month', 'monthly'), (Repeat.weekly, 'Every week', 'weekly')],
          selected: d.repeat,
          onChanged: (r) => setState(() => d.repeat = r),
        ),
        const SizedBox(height: 14),
        if (monthly)
          DTextField(
            key: Key('ob_inc_day_$i'),
            controller: d.day,
            label: 'Day of the month',
            hint: '25',
            errorText: d.day.text.trim().isNotEmpty && parseMonthDay(d.day.text) == null ? 'Use a day from 1 to 31' : null,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
          )
        else
          ChoiceChips<int>(
            label: 'Day',
            keyPrefix: 'ob_inc_wd_$i',
            options: [for (var w = 1; w <= 7; w++) (w, weekdayShort[w - 1], '$w')],
            selected: d.weekday,
            onChanged: (w) => setState(() => d.weekday = w),
          ),
        const SizedBox(height: 14),
        ChoiceChips<String?>(
          label: 'Goes into',
          keyPrefix: 'ob_inc_wallet_$i',
          options: [for (final w in _enabled) (w.slug, w.name, w.slug)],
          selected: _walletFor(d.walletSlug)?.slug,
          onChanged: (slug) => setState(() => d.walletSlug = slug),
        ),
      ]),
    );
  }

  Widget _billsPage() => ListView(
        padding: const EdgeInsets.fromLTRB(DT.gutter, 28, DT.gutter, 16),
        children: [
          _title('Your bills and everyday spends',
              'Bills are logged for you each month, starting tomorrow. Everyday spends get a one-tap button on Home.'),
          const SectionHeader('Monthly bills'),
          if (_bills.isNotEmpty) ...[
            GroupCard(children: [
              for (final (i, b) in _bills.indexed)
                GroupRow(
                  icon: DT.categoryIcon(b.category),
                  color: DT.categoryColor(b.category),
                  title: b.name,
                  subtitle: '${formatMoney(b.amountCents, b.currency)} on day ${b.monthDay}',
                  trailing: IconButton(
                    key: Key('ob_bill_remove_$i'),
                    tooltip: 'Remove ${b.name}',
                    icon: Icon(Iconsax.trash_copy, color: DT.text2, size: 20),
                    onPressed: () => setState(() => _changeBills(() => _bills.removeAt(i))),
                  ),
                ),
            ]),
            const SizedBox(height: 12),
          ],
          GhostButton(
            buttonKey: const Key('ob_add_bill'),
            label: _bills.isEmpty ? 'Add a bill' : 'Add another',
            icon: Iconsax.add_copy,
            onPressed: _addBill,
          ),
          const SizedBox(height: 26),
          const SectionHeader('What do you buy most days?'),
          for (final (i, q) in _quick.indexed) ...[
            DCard(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              child: Column(children: [
                Row(children: [
                  IconTile(icon: DT.categoryIcon(q.category), color: q.on ? DT.categoryColor(q.category) : DT.text3, size: 40),
                  const SizedBox(width: 12),
                  Expanded(child: Text(q.label, style: DT.label.copyWith(fontSize: 15))),
                  Switch(
                    key: Key('ob_qs_$i'),
                    value: q.on,
                    activeTrackColor: DT.lime,
                    activeThumbColor: DT.onLime,
                    inactiveTrackColor: DT.surfaceHigh,
                    onChanged: (v) => setState(() => q.on = v),
                  ),
                ]),
                if (q.on) ...[
                  const SizedBox(height: 10),
                  _moneyField('ob_qs_amount_$i', q.amount, 'Usual price', hint: '0.00', needed: true),
                ],
              ]),
            ),
            const SizedBox(height: 10),
          ],
        ],
      );

  Widget _planPage() {
    final noRate = ref.watch(ratesProvider).rateFor('ZWG') == null;
    final noZigRate = noRate && _incomes.any((i) => i.currency == 'ZWG');
    return ListView(
      padding: const EdgeInsets.fromLTRB(DT.gutter, 28, DT.gutter, 16),
      children: [
        _title('Your monthly plan', "Let's work out how much you can safely spend each day."),
        _moneyField('income_field', _income, 'Monthly income (USD)',
            hint: 'e.g. 600', onTyped: () => _incomeTyped = _income.text.trim().isNotEmpty),
        if (noZigRate)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text("No ZiG rate yet, so ZiG income isn't included. Add it in USD yourself.",
                key: const Key('ob_no_zig_rate'), style: DT.caption.copyWith(color: DT.text)),
          ),
        _moneyField('fixed_field', _fixed, 'Fixed bills each month',
            hint: 'Rent, ZESA, school fees, data', onTyped: () => _fixedTyped = _fixed.text.trim().isNotEmpty),
        if (_billsCents > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text('Includes ${formatCents(_billsCents)} for the bills you picked.', style: DT.caption),
          ),
        if (noRate && _bills.any((b) => b.currency == 'ZWG'))
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text("No ZiG rate yet, so ZiG bills aren't included. Add them in USD yourself.",
                key: const Key('ob_no_zig_rate_bills'), style: DT.caption.copyWith(color: DT.text)),
          ),
        _moneyField('savings_field', _savings, 'Savings target each month', hint: 'Optional'),
      ],
    );
  }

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
}
