import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/money/money.dart';
import '../../../../core/ui/kit.dart';
import '../../../../domain/recurring.dart';
import '../../../recurring/recurring.dart';
import '../../../../core/providers.dart';
import '../../../../core/utils/tariff_calculator.dart';
import '../../../../core/fees/fee_engine.dart';
import '../../../../core/fees/fee_rules_provider.dart';
import '../../../../domain/models.dart';
import '../../../../domain/quick_spend.dart';
import '../../../../domain/wallets.dart';
import '../../../../features/quick_spends/quick_spends_row.dart';
import '../../../../features/wallets/balance_picker.dart';
import '../../../../domain/wishlist_rules.dart';

const List<String> expenseCategories = [
  'Food & Dining',
  'Groceries',
  'Transport',
  'Airtime & Data',
  'Bills & Utilities',
  'Rent',
  'School fees',
  'Family support',
  'Gifts & Birthdays',
  'Entertainment',
  'Shopping',
  'Health & Fitness',
  'Other',
];

/// Costs people plan for, so a big one isn't an impulse to pause on.
const Set<String> plannedCategories = {'Bills & Utilities', 'Rent', 'School fees'};

/// Expenses at or above this (outside [plannedCategories]) trigger the Emergency Pause.
const int emergencyPauseThresholdCents = 5000;
const int minJustificationChars = 20;

/// Whether a spend is big enough, and unplanned enough, to pause and think about.
/// The threshold is a USD amount, so ZiG spends never pause.
bool needsPause({required int amountCents, required String currency, required String category}) =>
    currency == 'USD' && amountCents >= emergencyPauseThresholdCents && !plannedCategories.contains(category);

class LogSpendScreen extends ConsumerStatefulWidget {
  const LogSpendScreen(
      {super.key, this.editing, this.prefill, this.prefillName, this.prefillCents, this.fromWishlistId});

  /// When set, the screen edits this expense instead of creating one.
  final Txn? editing;

  /// A quick spend too big to log without a pause: starts filled in with it.
  final QuickSpend? prefill;
  final String? prefillName;
  final int? prefillCents;

  /// Wishlist item to mark `purchased` once the expense is saved.
  final String? fromWishlistId;

  @override
  ConsumerState<LogSpendScreen> createState() => _LogSpendScreenState();
}

class _LogSpendScreenState extends ConsumerState<LogSpendScreen> {
  String _amountStr = '';
  final _noteController = TextEditingController();
  String _selectedCategory = expenseCategories.first;
  String? _selectedAccountId;
  bool _showBeforeYouBuy = false;
  bool _saving = false;

  /// Repeat this spend automatically (new expenses only).
  Repeat? _repeat;

  /// How it's paid, once the person picks one; else the wallet's last or default.
  String? _kind;

  /// A fee the person typed in (fee and tax together), overriding the rules.
  int? _feeOverride;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null) {
      _amountStr = _centsToInput(e.amountCents);
      _noteController.text = e.note ?? '';
      _selectedCategory = e.category ?? expenseCategories.last;
      _selectedAccountId = e.accountId;
    } else if (widget.prefill case final q?) {
      _amountStr = _centsToInput(q.amountCents);
      _noteController.text = q.label;
      _selectedCategory = q.category;
      _selectedAccountId = q.accountId;
    } else {
      if (widget.prefillCents != null) _amountStr = _centsToInput(widget.prefillCents!);
      if (widget.prefillName != null) _noteController.text = widget.prefillName!;
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  static String _centsToInput(int cents) => '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

  int get _amountCents => parseToCents(_amountStr) ?? 0;

  /// A blank new expense: the only time one-tap spends make sense here.
  bool get _fresh =>
      widget.editing == null && widget.prefill == null && widget.prefillCents == null && widget.fromWishlistId == null;

  void _handleKeyPress(String key) {
    var next = _amountStr;
    if (key == '.') {
      if (next.contains('.')) return;
      if (next.isEmpty) next = '0';
    }
    next += key;
    if (next.length > 9 || parseToCents(next) == null) return; // max 2 decimals
    setState(() => _amountStr = next);
  }

  void _handleDelete() {
    if (_amountStr.isEmpty) return;
    setState(() => _amountStr = _amountStr.substring(0, _amountStr.length - 1));
  }

  AccountWithBalance? _selectedAccount(List<AccountWithBalance> accounts) {
    if (accounts.isEmpty) return null;
    final picked = accounts.where((a) => a.account.id == _selectedAccountId).firstOrNull;
    return picked ?? rememberedBalance(groupWallets(accounts).first, ref.read(sharedPrefsProvider));
  }

  @override
  Widget build(BuildContext context) {
    // Investment wallets hold value; spending comes out of the others.
    final accounts = (ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[])
        .where((a) => a.account.accountType != 'investment')
        .toList();
    final account = _selectedAccount(accounts);
    final income = ref.watch(settingsProvider).monthlyIncomeCents;

    final amountCents = _amountCents;
    final provider = providerFor(account?.account.tariff ?? TariffType.none);
    final kind = _kindFor(account, provider);
    final currency = account?.account.currency ?? 'USD';
    final quote = quoteFee(ref.watch(feeRulesProvider), amountCents, provider, kind, currency);
    final charge = _chargeFor(account, kind, quote);
    final tariff = TariffResult(charge, amountCents + charge);
    final hourlyRateCents = income / 160.0;
    final hoursWorked = hourlyRateCents > 0 ? amountCents / hourlyRateCents : 0.0;
    final futureValue5YrCents = (amountCents * 1.4025).round(); // 7% p.a. for 5 years
    final canSave = amountCents > 0 && account != null && !_saving;
    // The budget, pause and purchase analysis are in USD; ZiG wallets only track balances in v1.
    final isUsd = (account?.account.currency ?? 'USD') == 'USD';

    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(DT.gutter, 12, DT.gutter, 0),
            child: Row(children: [
              if (canPop)
                RoundIconButton(
                  key: const Key('close_log_spend'),
                  icon: Iconsax.close_circle_copy,
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).maybePop(),
                )
              else
                const SizedBox(width: 44),
              Expanded(
                child: Text(widget.editing == null ? 'Log expense' : 'Edit expense',
                    textAlign: TextAlign.center, style: DT.label.copyWith(fontSize: 17, letterSpacing: -0.2)),
              ),
              const SizedBox(width: 44),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(DT.gutter, 24, DT.gutter, 16),
              children: [
                _amountDisplay(isUsd, tariff, quote, provider, currency),
                if (amountCents > 0 && income > 0 && isUsd) ...[
                  const SizedBox(height: 14),
                  Center(
                    child: _showBeforeYouBuy
                        ? _beforeYouBuyCard(hoursWorked, futureValue5YrCents)
                        : GestureDetector(
                            onTap: () => setState(() => _showBeforeYouBuy = true),
                            child: DChip('Before you buy', icon: Iconsax.chart_2_copy, color: DT.purple),
                          ),
                  ),
                ],
                const SizedBox(height: 28),
                const SectionHeader('From'),
                BalancePicker(
                  wallets: groupWallets(accounts),
                  selectedAccountId: account?.account.id,
                  horizontal: true,
                  onPick: (a) => setState(() => _selectedAccountId = a.account.id),
                ),
                if (kindsFor(provider).length > 1) ...[
                  const SizedBox(height: 16),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final k in kindsFor(provider))
                      SelectPill(
                        key: Key('kind_$k'),
                        label: kindLabel(k),
                        selected: k == kind,
                        onTap: () => setState(() {
                          _kind = k;
                          _feeOverride = null;
                        }),
                      ),
                  ]),
                ],
                const SizedBox(height: 22),
                const SectionHeader('Category'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final cat in expenseCategories)
                    SelectPill(
                      label: cat,
                      icon: DT.categoryIcon(cat),
                      color: DT.categoryColor(cat),
                      selected: _selectedCategory == cat,
                      onTap: () => setState(() => _selectedCategory = cat),
                    ),
                ]),
                const SizedBox(height: 22),
                DTextField(controller: _noteController, label: "What's it for? (optional)", hint: 'Coffee, lunch, groceries…'),
                if (widget.editing == null) ...[
                  const SizedBox(height: 14),
                  GroupCard(children: [
                    GroupRow(
                      key: const Key('log_repeat'),
                      icon: Iconsax.repeat_copy,
                      color: DT.sky,
                      title: 'Repeat',
                      subtitle: _repeat == null ? "Doesn't repeat" : describeRepeat(_draftRule(_repeat!, 0, '')),
                      onTap: _chooseRepeat,
                    ),
                  ]),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(DT.gutter, 16, DT.gutter, 12),
            decoration: BoxDecoration(
              color: DT.surface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(DT.rHero)),
              boxShadow: DT.isDark ? null : const [BoxShadow(color: Color(0x12000000), blurRadius: 24, offset: Offset(0, -6))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // While the system keyboard is up (typing the note) the keypad steps aside.
              if (MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                if (_fresh) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: QuickSpendsRow(onLogged: () => Navigator.of(context).maybePop()),
                  ),
                  const SizedBox(height: 12),
                ],
                _keypad(),
                const SizedBox(height: 12),
              ],
              PrimaryButton(
                buttonKey: const Key('save_expense'),
                label: widget.editing == null ? 'Save expense' : 'Save changes',
                icon: Iconsax.tick_circle_copy,
                onPressed: canSave ? () => _onSavePressed(account, tariff) : null,
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  /// The kind in use: picked now, else (editing) the spend's own, else the
  /// wallet's last-used, else the provider's default.
  String _kindFor(AccountWithBalance? account, String provider) {
    final kinds = kindsFor(provider);
    final editing = widget.editing;
    for (final k in [
      _kind,
      if (editing != null && editing.accountId == account?.account.id) editing.kind,
      if (account != null) ref.read(sharedPrefsProvider).getString('kind_${account.account.id}'),
    ]) {
      if (k != null && kinds.contains(k)) return k;
    }
    return kinds.first;
  }

  /// Fee + tax to store. An edit that keeps amount, wallet and kind keeps the
  /// spend's own fee (rules may have changed since); a typed fee wins.
  int _chargeFor(AccountWithBalance? account, String kind, FeeQuote quote) {
    if (_feeOverride != null) return _feeOverride!;
    final e = widget.editing;
    if (e != null &&
        e.amountCents == _amountCents &&
        e.accountId == account?.account.id &&
        (_kind == null || _kind == e.kind)) {
      return e.feeCents;
    }
    return quote.chargeCents;
  }

  String _breakdown(FeeQuote q, String provider, String currency, TariffResult charged) {
    if (_feeOverride != null) return 'Fee set by you: ${formatMoney(_feeOverride!, currency)}';
    if (charged.feeCents != q.chargeCents) return 'Fee kept from before: ${formatMoney(charged.feeCents, currency)}';
    if (!q.ruleFound) return 'Fee unknown. Tap to enter it';
    if (q.chargeCents == 0) return 'No fees';
    final parts = <String>[
      if (q.feeCents > 0)
        q.percentBp > 0
            ? '${providerLabel(provider)} ${_pctLabel(q.percentBp)}% ${formatMoney(q.feeCents, currency)}'
            : '${providerLabel(provider)} fee ${formatMoney(q.feeCents, currency)}',
      if (q.taxCents > 0) 'IMTT ${formatMoney(q.taxCents, currency)}',
    ];
    return parts.join(' + ');
  }

  static String _pctLabel(int bp) {
    final s = (bp / 100).toStringAsFixed(2);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  Future<void> _editFee(String currency, int current) async {
    final cents = await showFormSheet<int>(context, _FeeSheet(currency: currency, initialCents: current));
    if (cents != null && mounted) setState(() => _feeOverride = cents);
  }

  Widget _amountDisplay(bool isUsd, TariffResult tariff, FeeQuote quote, String provider, String currency) =>
      Column(children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(isUsd ? '\$' : 'ZiG', style: DT.hero.copyWith(fontSize: 34, color: DT.text2)),
              if (!isUsd) const SizedBox(width: 8),
              const SizedBox(width: 4),
              Text(
                _amountStr.isEmpty ? '0' : _amountStr,
                style: DT.hero.copyWith(fontSize: 64, letterSpacing: -2, color: _amountStr.isEmpty ? DT.text3 : DT.text),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (tariff.feeCents > 0)
          DChip('+${formatMoney(tariff.feeCents, currency)} fee · ${formatMoney(tariff.totalCents, currency)} total',
              icon: Iconsax.receipt_item_copy, color: DT.amber)
        else if (_amountCents == 0)
          Text('No fee from this wallet', style: DT.caption),
        if (_amountCents > 0) ...[
          const SizedBox(height: 6),
          GestureDetector(
            key: const Key('fee_breakdown'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _editFee(currency, tariff.feeCents),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(_breakdown(quote, provider, currency, tariff),
                  textAlign: TextAlign.center, style: DT.caption.copyWith(decoration: TextDecoration.underline)),
            ),
          ),
        ],
        if (quote.overLimit && quote.limitCents != null) ...[
          const SizedBox(height: 6),
          DChip("Over ${providerLabel(provider)}'s ${formatMoney(quote.limitCents!, currency)} limit",
              key: const Key('over_limit'), icon: Iconsax.warning_2_copy, color: DT.danger),
        ],
      ]);

  Widget _beforeYouBuyCard(double hoursWorked, int futureValue5YrCents) => DCard(
        padding: const EdgeInsets.all(16),
        onTap: () => setState(() => _showBeforeYouBuy = false),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Hours of work', style: DT.caption),
              const SizedBox(height: 4),
              Text('${hoursWorked.toStringAsFixed(1)} h', style: DT.cardNumber.copyWith(fontSize: 20, color: DT.amber)),
            ]),
          ),
          Container(width: 1, height: 36, color: DT.stroke),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Invested 5 yrs', style: DT.caption),
              const SizedBox(height: 4),
              MoneyText(futureValue5YrCents, style: DT.cardNumber.copyWith(fontSize: 20), color: DT.limeInk),
            ]),
          ),
        ]),
      );

  Widget _keypad() {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', 'DEL'];
    return GridView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        childAspectRatio: 2.4,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: keys.length,
      itemBuilder: (ctx, idx) {
        final k = keys[idx];
        return Material(
          color: DT.surfaceHigh,
          borderRadius: BorderRadius.circular(DT.rSmall),
          child: InkWell(
            key: Key('key_$k'),
            onTap: () => k == 'DEL' ? _handleDelete() : _handleKeyPress(k),
            borderRadius: BorderRadius.circular(DT.rSmall),
            child: Center(
              child: k == 'DEL'
                  ? Icon(Iconsax.arrow_left_copy, size: 22, color: DT.text2)
                  : Text(k, style: DT.hero.copyWith(fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: 0)),
            ),
          ),
        );
      },
    );
  }

  void _onSavePressed(AccountWithBalance account, TariffResult tariff) {
    // Edits and icebox purchases have already been thought through.
    final pause = widget.editing == null &&
        widget.fromWishlistId == null &&
        needsPause(amountCents: _amountCents, currency: account.account.currency, category: _selectedCategory);
    if (pause) {
      _showEmergencyPauseDialog(account, tariff);
    } else {
      _save(account, tariff, null);
    }
  }

  Future<void> _showEmergencyPauseDialog(AccountWithBalance account, TariffResult tariff) async {
    final choice = await showDialog<_PauseChoice>(
      context: context,
      builder: (ctx) => _EmergencyPauseDialog(amountCents: _amountCents),
    );
    if (choice == null || !mounted) return;
    if (choice.wait) {
      await _waitInstead();
    } else {
      await _save(account, tariff, choice.reason);
    }
  }

  Future<void> _waitInstead() async {
    final now = ref.read(clockProvider)();
    final note = _noteController.text.trim();
    await ref.read(wishlistRepositoryProvider).add(WishlistItem(
          id: const Uuid().v4(),
          name: note.isNotEmpty ? note : _selectedCategory,
          priceCents: _amountCents,
          cooldownDays: pauseCooldownDays,
          addedAt: now,
        ));
    ref.read(dataVersionProvider.notifier).state++;
    if (!mounted) return;
    showToast(context, 'Paused for 24 hours. Find it in your Wishlist.');
    _finish();
  }

  RecurringRule _draftRule(Repeat repeat, int amountCents, String accountId) {
    final now = ref.read(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final note = _noteController.text.trim();
    return RecurringRule(
      id: const Uuid().v4(),
      amountCents: amountCents,
      category: _selectedCategory,
      note: note.isEmpty ? null : note,
      accountId: accountId,
      repeat: repeat,
      weekday: today.weekday,
      monthDay: today.day,
      startDay: today,
      lastRunDay: today, // today's is the one being logged now
    );
  }

  Future<void> _chooseRepeat() async {
    FocusScope.of(context).unfocus();
    Widget option(String key, String label, Repeat? value) => GroupRow(
          key: Key(key),
          icon: value == null ? Iconsax.close_circle_copy : Iconsax.repeat_copy,
          color: value == null ? DT.text2 : DT.sky,
          title: label,
          trailing: _repeat == value ? Icon(Iconsax.tick_circle, color: DT.limeInk) : const SizedBox.shrink(),
          onTap: () => Navigator.pop(context, (value,)),
        );
    String label(Repeat r) => describeRepeat(_draftRule(r, 0, ''));
    final picked = await showDSheet<(Repeat?,)>(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(DT.gutter, 8, DT.gutter, DT.gutter),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Repeat this spend', style: DT.label.copyWith(fontSize: 16)),
          const SizedBox(height: 4),
          Text('Dalafin logs it for you when it comes round.', style: DT.caption),
          const SizedBox(height: 14),
          GroupCard(children: [
            option('repeat_none', "Doesn't repeat", null),
            option('repeat_daily', label(Repeat.daily), Repeat.daily),
            option('repeat_weekdays', 'Weekdays (Mon–Fri)', Repeat.weekdays),
            option('repeat_weekly', label(Repeat.weekly), Repeat.weekly),
            option('repeat_monthly', label(Repeat.monthly), Repeat.monthly),
          ]),
        ]),
      ),
    );
    if (picked != null && mounted) setState(() => _repeat = picked.$1);
  }

  Future<void> _save(AccountWithBalance account, TariffResult tariff, String? emergencyReason) async {
    setState(() => _saving = true);
    final actions = ref.read(transactionActionsProvider);
    final note = _noteController.text.trim().isEmpty ? null : _noteController.text.trim();
    final editing = widget.editing;
    if (editing != null) {
      await actions.update(Txn(
        id: editing.id,
        type: TxnType.expense,
        accountId: account.account.id,
        amountCents: _amountCents,
        feeCents: tariff.feeCents,
        category: _selectedCategory,
        occurredAt: editing.occurredAt,
        isImpulse: editing.isImpulse,
        note: note,
        emergencyReason: editing.emergencyReason,
        fixed: editing.fixed,
        kind: _kindFor(account, providerFor(account.account.tariff)),
      ));
    } else {
      await actions.add(Txn(
        id: const Uuid().v4(),
        type: TxnType.expense,
        accountId: account.account.id,
        amountCents: _amountCents,
        feeCents: tariff.feeCents,
        category: _selectedCategory,
        occurredAt: ref.read(clockProvider)(),
        isImpulse: emergencyReason != null,
        note: note,
        emergencyReason: emergencyReason,
        kind: _kindFor(account, providerFor(account.account.tariff)),
      ));
    }
    await ref
        .read(sharedPrefsProvider)
        .setString('kind_${account.account.id}', _kindFor(account, providerFor(account.account.tariff)));
    final repeat = _repeat;
    if (editing == null && repeat != null) {
      await ref.read(recurringRepositoryProvider).create(_draftRule(repeat, _amountCents, account.account.id));
      ref.read(dataVersionProvider.notifier).state++;
    }
    final wishlistId = widget.fromWishlistId;
    if (wishlistId != null) {
      await ref.read(wishlistRepositoryProvider).setStatus(wishlistId, 'purchased', ref.read(clockProvider)());
      ref.read(dataVersionProvider.notifier).state++;
    }
    if (!mounted) return;
    showToast(context, 'Logged ${formatMoney(tariff.totalCents, account.account.currency)} from ${account.account.name}',
        kind: ToastKind.success);
    _finish();
  }

  /// Pop when pushed; on the Log tab, reset the form instead.
  void _finish() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _amountStr = '';
      _noteController.clear();
      _selectedCategory = expenseCategories.first;
      _showBeforeYouBuy = false;
      _repeat = null;
      _kind = null;
      _feeOverride = null;
      _saving = false;
    });
  }
}

class _PauseChoice {
  const _PauseChoice.wait()
      : wait = true,
        reason = null;
  const _PauseChoice.override(this.reason) : wait = false;
  final bool wait;
  final String? reason;
}

/// Owns its text controller so it outlives the dialog's exit animation.
class _EmergencyPauseDialog extends StatefulWidget {
  const _EmergencyPauseDialog({required this.amountCents});
  final int amountCents;

  @override
  State<_EmergencyPauseDialog> createState() => _EmergencyPauseDialogState();
}

class _EmergencyPauseDialogState extends State<_EmergencyPauseDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final length = _reason.text.trim().length;
    return DDialog(
      icon: Iconsax.pause_copy,
      iconColor: DT.amber,
      title: 'Emergency pause',
      message: Text.rich(TextSpan(children: [
        const TextSpan(text: 'This is '),
        TextSpan(text: formatCents(widget.amountCents), style: TextStyle(color: DT.text, fontWeight: FontWeight.w700)),
        const TextSpan(text: '. Put it on ice for 24 hours, or write why you need it now.'),
      ])),
      children: [
        TextField(
          key: const Key('pause_reason'),
          controller: _reason,
          maxLines: 3,
          onChanged: (_) => setState(() {}),
          style: DT.body.copyWith(fontSize: 15),
          cursorColor: DT.limeInk,
          decoration: InputDecoration(
            hintText: 'Why do you really need this right now?',
            hintStyle: DT.body.copyWith(fontSize: 15, color: DT.text3),
            filled: true,
            fillColor: DT.surfaceHigh,
            contentPadding: const EdgeInsets.all(16),
            counterText: '$length/$minJustificationChars',
            counterStyle: DT.caption.copyWith(color: length >= minJustificationChars ? DT.limeInk : DT.text3),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: DT.limeInk, width: 1.5)),
          ),
        ),
        const SizedBox(height: 16),
        PrimaryButton(
          buttonKey: const Key('pause_wait'),
          label: 'Wait 24 hours',
          icon: Iconsax.cloud_snow_copy,
          onPressed: () => Navigator.pop(context, const _PauseChoice.wait()),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: GhostButton(label: 'Cancel', color: DT.text2, onPressed: () => Navigator.pop(context)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GhostButton(
              buttonKey: const Key('pause_override'),
              label: 'Buy anyway',
              color: DT.danger,
              onPressed: length >= minJustificationChars
                  ? () => Navigator.pop(context, _PauseChoice.override(_reason.text.trim()))
                  : null,
            ),
          ),
        ]),
      ],
    );
  }
}


/// Type the fee yourself (fee and tax together).
class _FeeSheet extends StatefulWidget {
  const _FeeSheet({required this.currency, required this.initialCents});
  final String currency;
  final int initialCents;

  @override
  State<_FeeSheet> createState() => _FeeSheetState();
}

class _FeeSheetState extends State<_FeeSheet> {
  late final _c = TextEditingController(
      text: '${widget.initialCents ~/ 100}.${(widget.initialCents % 100).toString().padLeft(2, '0')}');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cents = parseToCents(_c.text.trim());
    return FormSheet(
      title: 'Fee for this spend',
      icon: Iconsax.receipt_item_copy,
      submitKey: const Key('fee_save'),
      submitLabel: 'Use this fee',
      // Read the box when tapped, not when last drawn.
      onSubmit: cents == null
          ? null
          : () {
              final now = parseToCents(_c.text.trim());
              if (now != null) Navigator.pop(context, now);
            },
      children: [
        Text('If the fee on your receipt or SMS is different, type it here. It includes any tax.',
            style: DT.caption.copyWith(height: 1.4)),
        DTextField(
          key: const Key('fee_field'),
          controller: _c,
          label: 'Fee (${widget.currency == 'ZWG' ? 'ZiG' : widget.currency})',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}
