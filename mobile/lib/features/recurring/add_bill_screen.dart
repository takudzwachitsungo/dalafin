import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../core/bills/bill_catalog.dart';
import '../../core/money/money.dart';
import '../../core/money/rates.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/models.dart';
import '../../domain/recurring.dart';
import '../../domain/wallets.dart';
import '../log_spend/presentation/screens/log_spend_screen.dart' show expenseCategories;
import '../wallets/balance_picker.dart';
import 'income_rule_sheet.dart' show parseMonthDay;
import 'recurring_actions.dart';

/// A bill picked with [AddBillScreen.pickOnly], for the caller to save.
class BillChoice {
  const BillChoice({
    required this.name,
    required this.category,
    required this.amountCents,
    required this.currency,
    required this.monthDay,
  });
  final String name;
  final String category;
  final int amountCents;
  final String currency;
  final int monthDay;
}

/// Add a monthly bill: pick the service, then your plan (its price fills in), then the
/// wallet and the day. With [pickOnly] it returns a [BillChoice] instead of saving.
class AddBillScreen extends ConsumerStatefulWidget {
  const AddBillScreen({super.key, this.pickOnly = false});
  final bool pickOnly;

  @override
  ConsumerState<AddBillScreen> createState() => _AddBillScreenState();
}

class _AddBillScreenState extends ConsumerState<AddBillScreen> {
  BillService? _service;
  BillPlan? _plan;

  /// "Something else": the person names it and picks the category.
  bool _custom = false;
  final _name = TextEditingController();
  String _category = 'Bills & Utilities';

  final _amount = TextEditingController();

  /// Their own figure, which a change of wallet must not replace.
  bool _amountTyped = false;
  final _day = TextEditingController();

  /// The balance it's paid from; with [AddBillScreen.pickOnly] only the currency.
  String? _accountId;
  String _pickedCurrency = 'USD';
  bool _saving = false;

  bool get _onDetails => _service != null || _custom;

  @override
  void initState() {
    super.initState();
    _day.text = '${ref.read(clockProvider)().day}';
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _day.dispose();
    super.dispose();
  }

  void _open(BillService? service) => setState(() {
        _service = service;
        _custom = service == null;
        _plan = service != null && service.plans.length == 1 ? service.plans.single : null;
        _amountTyped = false;
        _fillAmount();
      });

  void _backToList() => setState(() {
        _service = null;
        _plan = null;
        _custom = false;
      });

  void _pickPlan(BillPlan plan) => setState(() {
        _plan = plan;
        if (plan.priceCents != null) _amountTyped = false;
        _fillAmount();
      });

  List<Wallet> _wallets(WidgetRef ref) => groupWallets([
        for (final a in ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[])
          if (a.account.accountType != 'investment') a,
      ]);

  /// The balance picked, else the first wallet's side in the service's currency.
  AccountWithBalance? _balance(List<Wallet> wallets) {
    for (final w in wallets) {
      for (final b in w.balances) {
        if (b.account.id == _accountId) return b;
      }
    }
    final first = wallets.firstOrNull;
    return first == null ? null : first.balanceIn(_service?.currency ?? 'USD') ?? first.balances.first;
  }

  /// Puts the plan's price in, in the currency it will be paid in.
  void _fillAmount() {
    if (_amountTyped) return;
    final price = _plan?.priceCents;
    final cents = price == null ? null : _convert(price, _service!.currency, _payCurrency());
    _amount.text = cents == null ? '' : '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
  }

  String _payCurrency() {
    if (widget.pickOnly) return _pickedCurrency;
    final rows = ref.read(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    final wallets = groupWallets([for (final a in rows) if (a.account.accountType != 'investment') a]);
    return _balance(wallets)?.account.currency ?? 'USD';
  }

  /// [cents] of [from] in [to] at today's rate; null when a rate is missing.
  int? _convert(int cents, String from, String to) {
    if (from == to) return cents;
    final Rates rates = ref.read(ratesProvider);
    final usd = rates.toUsdCents(cents, from);
    final rate = rates.rateFor(to);
    return usd == null || rate == null ? null : (usd * rate).round();
  }

  String get _billName {
    if (_custom) return _name.text.trim();
    final service = _service!;
    return service.plans.length == 1 || _plan == null ? service.name : '${service.name} ${_plan!.name}';
  }

  Future<void> _save(String? accountId, String currency) async {
    final now = ref.read(clockProvider)();
    final cents = parseToCents(_amount.text.trim())!;
    final category = _custom ? _category : _service!.category;
    final day = parseMonthDay(_day.text)!;
    if (widget.pickOnly) {
      Navigator.pop(context,
          BillChoice(name: _billName, category: category, amountCents: cents, currency: currency, monthDay: day));
      return;
    }
    setState(() => _saving = true);
    final added = await ref.read(recurringActionsProvider).addRule(RecurringRule(
          id: const Uuid().v4(),
          amountCents: cents,
          category: category,
          note: _billName,
          accountId: accountId!,
          repeat: Repeat.monthly,
          monthDay: day,
          startDay: DateTime(now.year, now.month, now.day + 1),
          fixed: true,
        ));
    if (!mounted) return;
    showToast(
      context,
      added == null
          ? 'No ${currencyLabel(currency)} rate yet; add it to your fixed bills in Plan'
          : added > (ref.read(ratesProvider).toUsdCents(cents, currency) ?? added)
              ? 'Added ${formatCents(added)} a month, fees included, to your fixed bills'
              : 'Added ${formatCents(added)} a month to your fixed bills',
      kind: added == null ? ToastKind.info : ToastKind.success,
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_onDetails,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _backToList();
        },
        child: Scaffold(
          backgroundColor: DT.bg,
          body: SafeArea(child: _onDetails ? _details() : _list()),
        ),
      );

  Widget _list() {
    final catalog = ref.watch(billCatalogProvider);
    final groups = <String, List<BillService>>{};
    for (final s in catalog.services) {
      groups.putIfAbsent(s.group, () => []).add(s);
    }
    return ListView(key: const PageStorageKey('bill_list'), padding: pagePadding(), children: [
      const PageHeader(title: 'Add a bill', subtitle: 'Logged for you every month'),
      const SizedBox(height: 14),
      _checked(catalog),
      const SizedBox(height: 18),
      for (final g in groups.entries) ...[
        SectionHeader(g.key),
        GroupCard(children: [
          for (final s in g.value)
            GroupRow(
              key: Key('bill_svc_${s.id}'),
              icon: _groupIcon(g.key, s.category),
              color: DT.categoryColor(s.category),
              title: s.name,
              subtitle: _priceHint(s),
              onTap: () => _open(s),
            ),
        ]),
        const SizedBox(height: 20),
      ],
      GroupCard(children: [
        GroupRow(
          key: const Key('bill_custom'),
          icon: Iconsax.add_copy,
          color: DT.limeInk,
          title: 'Something else',
          subtitle: 'Any other bill you pay every month',
          onTap: () => _open(null),
        ),
      ]),
    ]);
  }

  Widget _details() {
    final service = _service;
    final wallets = _wallets(ref);
    final balance = widget.pickOnly ? null : _balance(wallets);
    final currency = widget.pickOnly ? _pickedCurrency : balance?.account.currency ?? 'USD';
    final planFixed = ref.watch(settingsProvider).fixedExpensesCents;
    final badDay = parseMonthDay(_day.text) == null;
    final valid = (parseToCents(_amount.text.trim()) ?? 0) > 0 &&
        !badDay &&
        (!_custom || _name.text.trim().isNotEmpty) &&
        (widget.pickOnly || balance != null);

    return Column(children: [
      Expanded(
        child: ListView(key: const ValueKey('bill_details'), padding: pagePadding(bottom: 16), children: [
          PageHeader(title: service?.name ?? 'Something else', subtitle: 'Every month'),
          const SizedBox(height: 18),
          if (_custom) ...[
            DTextField(
              key: const Key('bill_name'),
              controller: _name,
              label: 'What is it?',
              hint: 'e.g. Nursery, gym, security',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            const FieldLabel('Category'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in expenseCategories)
                SelectPill(
                  key: Key('bill_cat_$c'),
                  label: c,
                  icon: DT.categoryIcon(c),
                  color: DT.categoryColor(c),
                  selected: c == _category,
                  onTap: () => setState(() => _category = c),
                ),
            ]),
            const SizedBox(height: 18),
          ],
          if (service != null && service.plans.length > 1) ...[
            const FieldLabel('Which plan are you on?'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final p in service.plans)
                SelectPill(
                  key: Key('bill_plan_${p.id}'),
                  label: p.priceCents == null ? p.name : '${p.name} · ${formatMoney(p.priceCents!, service.currency)}',
                  selected: p.id == _plan?.id,
                  onTap: () => _pickPlan(p),
                ),
            ]),
            const SizedBox(height: 18),
          ],
          DTextField(
            key: const Key('bill_amount'),
            controller: _amount,
            label: 'Amount each month',
            hint: 'Type your price',
            prefix: currency == 'USD' ? r'$ ' : '${currencyLabel(currency)} ',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (t) => setState(() => _amountTyped = t.trim().isNotEmpty),
          ),
          if (service?.source != null) ...[
            const SizedBox(height: 8),
            _checked(ref.watch(billCatalogProvider)),
          ],
          const SizedBox(height: 18),
          if (widget.pickOnly)
            ChoiceChips<String>(
              label: 'Paid in',
              keyPrefix: 'bill_cur',
              options: const [('USD', 'USD', 'USD'), ('ZWG', 'ZiG', 'ZWG')],
              selected: currency,
              onChanged: (c) => setState(() {
                _pickedCurrency = c;
                _fillAmount();
              }),
            )
          else ...[
            const FieldLabel('Paid from'),
            BalancePicker(
              wallets: wallets,
              selectedAccountId: balance?.account.id,
              keyPrefix: 'bill',
              onPick: (b) => setState(() {
                _accountId = b.account.id;
                _fillAmount();
              }),
            ),
          ],
          const SizedBox(height: 18),
          DTextField(
            key: const Key('bill_day'),
            controller: _day,
            label: 'Day of the month',
            hint: '1',
            errorText: badDay && _day.text.trim().isNotEmpty ? 'Use a day from 1 to 31' : null,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          Text('Dalafin only records it, starting tomorrow. It never pays anything for you.', style: DT.caption),
          if (!widget.pickOnly && planFixed > 0) ...[
            const SizedBox(height: 8),
            Text(
              'Your plan already has ${formatCents(planFixed)} of fixed bills and this adds to it. '
              'If you had counted it there, take it out in Plan.',
              key: const Key('bill_plan_note'),
              style: DT.caption,
            ),
          ],
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(DT.gutter, 8, DT.gutter, 16),
        child: PrimaryButton(
          buttonKey: const Key('bill_save'),
          label: 'Add bill',
          onPressed: valid && !_saving ? () => _save(balance?.account.id, currency) : null,
        ),
      ),
    ]);
  }

  static Widget _checked(BillCatalog catalog) => Text(
        'Prices checked ${_longDate(catalog.checkedOn)}. Tax and card fees can change what you pay.',
        key: const Key('bill_checked'),
        style: DT.caption,
      );

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _longDate(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? iso : '${d.day} ${_months[d.month - 1]} ${d.year}';
  }

  static String _priceHint(BillService s) {
    final prices = [for (final p in s.plans) if (p.priceCents != null) p.priceCents!]..sort();
    if (prices.isEmpty) return 'Type your price';
    final from = formatMoney(prices.first, s.currency);
    return prices.length == 1 ? '$from a month' : 'From $from a month';
  }

  static IconData _groupIcon(String group, String category) => switch (group) {
        'Music' => Iconsax.music_copy,
        'TV' => Iconsax.monitor_copy,
        'Internet' => Iconsax.wifi_copy,
        'Apps & storage' => Iconsax.cloud_copy,
        _ => DT.categoryIcon(category),
      };
}
