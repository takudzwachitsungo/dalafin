import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../core/fees/fee_rules_provider.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/loans.dart';
import '../../domain/models.dart';
import '../rounds/rounds.dart' show longDay;
import '../wallets/balance_picker.dart' show currencyLabel;
import 'loan_wallet_field.dart';
import 'loans.dart';

String _input(int cents) => '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

/// Add or change money lent or borrowed.
class LoanForm extends ConsumerStatefulWidget {
  const LoanForm({super.key, this.editing});
  final LoanView? editing;

  @override
  ConsumerState<LoanForm> createState() => _LoanFormState();
}

class _LoanFormState extends ConsumerState<LoanForm> {
  late final Loan? _old = widget.editing?.loan;
  late final _person = TextEditingController(text: _old?.person ?? '');
  late final _amount = TextEditingController(text: _old == null ? '' : _input(_old!.principalCents));
  late final _rate = TextEditingController(
      text: _old == null || _old!.rateBp == 0 ? '' : rateText(_old!.rateBp).replaceAll('%', ''));
  late final _count = TextEditingController(text: '${_old?.plan == LoanPlan.monthly ? _old!.instalments : 3}');
  late final _instalment =
      TextEditingController(text: _old?.instalmentCents == null ? '' : _input(_old!.instalmentCents!));
  late final _note = TextEditingController(text: _old?.note ?? '');
  late LoanDirection _direction = _old?.direction ?? LoanDirection.lent;
  late String _currency = _old?.currency ?? 'USD';
  late DateTime _start = _old?.startDate ?? _today;
  late LoanPlan _plan = _old?.plan ?? LoanPlan.none;
  late LoanInterest _interest = _old?.interest ?? LoanInterest.none;
  late bool _reducing = _old?.reducing ?? false;

  /// Null follows the start date: one month later.
  late DateTime? _due = _old?.dueDate;
  String? _walletId;
  Account? _wallet;
  bool _saving = false;

  DateTime get _today {
    final n = ref.read(clockProvider)();
    return DateTime(n.year, n.month, n.day);
  }

  /// Money already moved, so its direction and currency are settled.
  bool get _settled => _old != null && (_old!.txnId != null || widget.editing!.payments.isNotEmpty);

  DateTime get _dueDate => _due ?? addMonths(_start, 1);

  @override
  void dispose() {
    for (final c in [_person, _amount, _rate, _count, _instalment, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(DateTime current, void Function(DateTime) onPicked, {DateTime? first, DateTime? last}) async {
    final from = first ?? DateTime(_today.year - 20);
    final to = last ?? DateTime(_today.year + 30, 12, 31);
    final initial = current.isBefore(from) ? from : (current.isAfter(to) ? to : current);
    final picked = await showDatePicker(context: context, initialDate: initial, firstDate: from, lastDate: to);
    if (picked != null && mounted) setState(() => onPicked(DateTime(picked.year, picked.month, picked.day)));
  }

  /// The loan as typed, or null while something is missing or wrong.
  Loan? _typed() {
    final amount = parseToCents(_amount.text.trim());
    if (_person.text.trim().isEmpty || amount == null || amount <= 0) return null;
    final monthly = _plan == LoanPlan.monthly;
    final n = monthly ? int.tryParse(_count.text.trim()) : 1;
    if (n == null || n < 1 || n > 360) return null;
    final rate = _interest == LoanInterest.none ? 0 : parseToCents(_rate.text.trim());
    if (rate == null || (_interest != LoanInterest.none && rate <= 0) || rate > 100000) return null;
    final typed = monthly && _instalment.text.trim().isNotEmpty ? parseToCents(_instalment.text.trim()) : null;
    if (monthly && _instalment.text.trim().isNotEmpty && typed == null) return null;
    if (_plan != LoanPlan.none && _dueDate.isBefore(_start)) return null;
    return Loan(
      id: _old?.id ?? '',
      direction: _direction,
      person: _person.text.trim(),
      principalCents: amount,
      currency: _currency,
      startDate: _start,
      plan: _plan,
      dueDate: _plan == LoanPlan.none ? null : _dueDate,
      instalments: n,
      interest: _interest,
      rateBp: rate,
      reducing: _reducing && _canReduce,
      instalmentCents: typed,
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      txnId: _old?.txnId,
      closedOn: _old?.closedOn,
    );
  }

  bool get _canReduce =>
      _plan == LoanPlan.monthly && (_interest == LoanInterest.month || _interest == LoanInterest.year);

  bool _tooSmall(Loan l) => l.instalmentCents != null && l.instalmentCents! * l.instalments < l.principalCents;

  /// "Tendai pays back $115.00: 3 × $38.33, the last on 5 Mar 2027."
  String? _summary(Loan l) {
    if (_tooSmall(l)) return null;
    final who = l.lent ? '${l.person} pays back' : 'You pay back';
    final schedule = loanSchedule(l);
    if (schedule.isEmpty) {
      return switch (l.interest) {
        LoanInterest.none => '$who ${formatMoney(l.principalCents, l.currency)}, whenever.',
        LoanInterest.once => '$who ${formatMoney(l.principalCents + (l.principalCents * l.rateBp / 10000).round(), l.currency)}, whenever.',
        _ => '$who ${formatMoney(l.principalCents, l.currency)} plus interest that grows each day until it is paid.',
      };
    }
    final total = formatMoney(schedule.fold(0, (s, i) => s + i.amountCents), l.currency);
    if (l.plan == LoanPlan.date) return '$who $total on ${longDay(schedule.single.date)}.';
    return '$who $total: ${schedule.length} × ${formatMoney(schedule.first.amountCents, l.currency)}, '
        'the last on ${longDay(schedule.last.date)}.';
  }

  Future<void> _save(Loan l) async {
    if (_saving) return; // a double tap is one loan
    setState(() => _saving = true);
    final actions = ref.read(loanActionsProvider);
    try {
      if (_old != null) {
        await actions.update(l);
      } else {
        await actions.create(Loan.fromMap({...l.toMap(), 'id': const Uuid().v4()}), wallet: _wallet);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(context, 'Could not save. Nothing was changed.', kind: ToastKind.error);
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l = _typed();
    final lent = _direction == LoanDirection.lent;
    final monthly = _plan == LoanPlan.monthly;
    final small = l != null && _tooSmall(l);
    final wallet = _wallet;
    final fee = l == null || wallet == null || !lent ? 0 : loanSendingFee(ref.watch(feeRulesProvider), l.principalCents, wallet);
    final ready = l != null && !small && (_old != null || _walletId != null);
    final summary = l == null ? null : _summary(l);
    void redraw(String _) => setState(() {});

    return FormSheet(
      title: _old == null ? 'Add a loan' : 'Edit loan',
      icon: Iconsax.money_change_copy,
      iconColor: DT.amber,
      submitLabel: 'Save',
      submitKey: const Key('loan_save'),
      onSubmit: ready && !_saving ? () => _save(l) : null,
      children: [
        if (!_settled)
          ChoiceChips<LoanDirection>(
            label: 'What happened?',
            keyPrefix: 'loan_dir',
            options: const [
              (LoanDirection.lent, 'I lent money', 'lent'),
              (LoanDirection.borrowed, 'I borrowed money', 'borrowed'),
            ],
            selected: _direction,
            onChanged: (v) => setState(() => _direction = v),
          ),
        DTextField(
          key: const Key('loan_person'),
          controller: _person,
          label: lent ? 'Who to?' : 'Who from?',
          hint: lent ? 'Name' : 'Name, or a bank',
          onChanged: redraw,
        ),
        if (!_settled)
          ChoiceChips<String>(
            label: 'Currency',
            keyPrefix: 'loan_cur',
            options: [
              for (final c in {'USD', 'ZWG', 'ZAR', _currency, for (final a in ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[]) a.account.currency})
                (c, currencyLabel(c), c.toLowerCase())
            ],
            selected: _currency,
            onChanged: (v) => setState(() {
              _currency = v;
              _wallet = null;
              if (_walletId != noWallet) _walletId = null;
            }),
          ),
        _money('loan_amount', _amount, 'How much?'),
        DateRow(
          key: const Key('loan_start'),
          title: lent ? 'Date lent' : 'Date borrowed',
          text: longDay(_start),
          onTap: () => _pick(_start, (d) => _start = d, last: _today),
        ),
        ChoiceChips<LoanPlan>(
          label: 'Paid back',
          keyPrefix: 'loan_plan',
          options: const [
            (LoanPlan.none, 'No date', 'none'),
            (LoanPlan.date, 'On one date', 'date'),
            (LoanPlan.monthly, 'Every month', 'monthly'),
          ],
          selected: _plan,
          onChanged: (v) => setState(() => _plan = v),
        ),
        if (_plan != LoanPlan.none)
          DateRow(
            key: const Key('loan_due'),
            title: monthly ? 'First payment' : 'Due',
            text: _dueDate.isBefore(_start) ? '${longDay(_dueDate)}: before the loan, pick a later date' : longDay(_dueDate),
            onTap: () => _pick(_dueDate, (d) => _due = d, first: _start),
          ),
        if (monthly)
          DTextField(
            key: const Key('loan_count'),
            controller: _count,
            label: 'How many payments?',
            hint: '3',
            keyboardType: TextInputType.number,
            onChanged: redraw,
          ),
        ChoiceChips<LoanInterest>(
          label: 'Interest',
          keyPrefix: 'loan_int',
          options: const [
            (LoanInterest.none, 'None', 'none'),
            (LoanInterest.once, 'One charge', 'once'),
            (LoanInterest.month, 'Per month', 'month'),
            (LoanInterest.year, 'Per year', 'year'),
          ],
          selected: _interest,
          onChanged: (v) => setState(() => _interest = v),
        ),
        if (_interest != LoanInterest.none)
          DTextField(
            key: const Key('loan_rate'),
            controller: _rate,
            label: 'Interest rate (%)',
            hint: _interest == LoanInterest.year ? '12' : '10',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: redraw,
          ),
        if (_canReduce)
          ChoiceChips<bool>(
            label: 'Interest is on',
            keyPrefix: 'loan_method',
            options: const [
              (false, 'The full amount', 'flat'),
              (true, "What's still owed (banks)", 'bank'),
            ],
            selected: _reducing,
            onChanged: (v) => setState(() => _reducing = v),
          ),
        if (monthly)
          _money('loan_instalment', _instalment, 'Payment each month, if you were given one',
              hint: 'Worked out for you', error: small ? 'That adds up to less than the loan' : null),
        if (_old == null)
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LoanWalletField(
              label: lent ? 'Which wallet did it come from?' : 'Which wallet did it go into?',
              currency: _currency,
              selected: _walletId,
              keyPrefix: 'loan_wallet',
              onPick: (id, account) => setState(() {
                _walletId = id;
                _wallet = account;
              }),
            ),
            if (_start.isBefore(_today)) ...[
              const SizedBox(height: 6),
              Text('Is this money already in the balances Dalafin shows? Then pick "Don\'t change a wallet".',
                  key: const Key('loan_wallet_hint'), style: DT.caption),
            ],
            if (fee > 0) ...[
              const SizedBox(height: 6),
              Text('Plus the usual sending fee: ${formatMoney(fee, _currency)}.', style: DT.caption),
            ],
          ]),
        DTextField(key: const Key('loan_note'), controller: _note, label: 'Note', hint: 'Optional'),
        if (summary != null) Text(summary, key: const Key('loan_summary'), style: DT.bodyStrong),
      ],
    );
  }

  Widget _money(String key, TextEditingController c, String label, {String hint = '0.00', String? error}) => DTextField(
        key: Key(key),
        controller: c,
        label: label,
        hint: hint,
        prefix: '${formatMoney(0, _currency).replaceAll('0.00', '').trim()} ',
        errorText: error,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() {}),
      );
}

/// Record money paid back, all of it or a part.
class LoanPaymentForm extends ConsumerStatefulWidget {
  const LoanPaymentForm({super.key, required this.view});
  final LoanView view;

  @override
  ConsumerState<LoanPaymentForm> createState() => _LoanPaymentFormState();
}

class _LoanPaymentFormState extends ConsumerState<LoanPaymentForm> {
  late final _amount =
      TextEditingController(text: _input(widget.view.status.nextDue?.leftCents ?? widget.view.status.leftCents));
  late DateTime _date = _today;
  String? _walletId;
  Account? _wallet;
  bool _saving = false;

  DateTime get _today {
    final n = ref.read(clockProvider)();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final start = widget.view.loan.startDate;
    final first = start.isAfter(_today) ? _today : start;
    final picked = await showDatePicker(context: context, initialDate: _date, firstDate: first, lastDate: _today);
    if (picked != null && mounted) setState(() => _date = DateTime(picked.year, picked.month, picked.day));
  }

  Future<void> _save(int cents) async {
    if (_saving) return; // a double tap is one payment
    setState(() => _saving = true);
    try {
      await ref.read(loanActionsProvider).pay(widget.view.loan, cents, _date, wallet: _wallet);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(context, 'Could not save. Nothing was changed.', kind: ToastKind.error);
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.view.loan;
    final cents = parseToCents(_amount.text.trim());
    final left = widget.view.status.leftCents;
    final wallet = _wallet;
    final fee = cents == null || wallet == null || l.lent ? 0 : loanSendingFee(ref.watch(feeRulesProvider), cents, wallet);
    return FormSheet(
      title: l.lent ? '${l.person} paid back' : 'I paid ${l.person}',
      icon: Iconsax.money_tick_copy,
      submitLabel: 'Save payment',
      submitKey: const Key('pay_save'),
      onSubmit: cents != null && cents > 0 && _walletId != null && !_saving ? () => _save(cents) : null,
      children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DTextField(
            key: const Key('pay_amount'),
            controller: _amount,
            label: 'How much?',
            hint: '0.00',
            prefix: '${formatMoney(0, l.currency).replaceAll('0.00', '').trim()} ',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 6),
          Text(
            cents != null && cents > left
                ? '${formatMoney(cents - left, l.currency)} more than what is left. The loan closes.'
                : '${formatMoney(left, l.currency)} left to pay.',
            style: DT.caption,
          ),
        ]),
        DateRow(key: const Key('pay_date'), title: 'Date', text: longDay(_date), onTap: _pickDate),
        LoanWalletField(
          label: l.lent ? 'Which wallet did it go into?' : 'Which wallet did you pay from?',
          currency: l.currency,
          selected: _walletId,
          keyPrefix: 'pay_wallet',
          onPick: (id, account) => setState(() {
            _walletId = id;
            _wallet = account;
          }),
        ),
        if (fee > 0) Text('Plus the usual sending fee: ${formatMoney(fee, l.currency)}.', style: DT.caption),
      ],
    );
  }
}
