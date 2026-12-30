import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/models.dart';
import '../../domain/recurring.dart';
import '../../domain/wallets.dart';
import '../wallets/balance_picker.dart';
import 'recurring.dart';

/// Monday first, matching [DateTime.monday] … [DateTime.sunday].
const weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// A typed day of the month, or null when it isn't 1–31.
int? parseMonthDay(String text) {
  final day = int.tryParse(text.trim());
  return day == null || day < 1 || day > 31 ? null : day;
}

/// Add money that comes in regularly (salary, rent received). It starts tomorrow:
/// anything that came in today is already in the balance.
class IncomeRuleSheet extends ConsumerStatefulWidget {
  const IncomeRuleSheet({super.key});

  @override
  ConsumerState<IncomeRuleSheet> createState() => _IncomeRuleSheetState();
}

class _IncomeRuleSheetState extends ConsumerState<IncomeRuleSheet> {
  final _title = TextEditingController();
  final _amount = TextEditingController();
  late final _day = TextEditingController(text: '${ref.read(clockProvider)().day}');
  late int _weekday = ref.read(clockProvider)().weekday;
  Repeat _repeat = Repeat.monthly;
  String? _accountId;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _day.dispose();
    super.dispose();
  }

  Future<void> _save(String accountId) async {
    setState(() => _saving = true);
    final now = ref.read(clockProvider)();
    final title = _title.text.trim();
    await ref.read(recurringRepositoryProvider).create(RecurringRule(
          id: const Uuid().v4(),
          type: RecurringType.income,
          amountCents: parseToCents(_amount.text)!,
          category: 'Income',
          note: title.isEmpty ? 'Salary' : title,
          accountId: accountId,
          repeat: _repeat,
          weekday: _weekday,
          monthDay: parseMonthDay(_day.text) ?? now.day,
          startDay: DateTime(now.year, now.month, now.day + 1),
        ));
    ref.read(dataVersionProvider.notifier).state++;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final rows = (ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[])
        .where((a) => a.account.accountType != 'investment')
        .toList();
    final wallets = groupWallets(rows);
    final accountId = _accountId ??
        (wallets.isEmpty ? null : rememberedBalance(wallets.first, ref.watch(sharedPrefsProvider)).account.id);
    final currency = rows.where((a) => a.account.id == accountId).firstOrNull?.account.currency ?? 'USD';
    final monthly = _repeat == Repeat.monthly;
    final badDay = monthly && parseMonthDay(_day.text) == null;
    final valid = (parseToCents(_amount.text) ?? 0) > 0 && accountId != null && !badDay;

    return FormSheet(
      title: 'Regular income',
      icon: Iconsax.money_recive_copy,
      submitLabel: 'Save',
      submitKey: const Key('ir_save'),
      onSubmit: valid && !_saving ? () => _save(accountId) : null,
      children: [
        DTextField(key: const Key('ir_title'), controller: _title, label: 'What is it?', hint: 'Salary'),
        DTextField(
          key: const Key('ir_amount'),
          controller: _amount,
          label: 'Amount',
          hint: '0.00',
          prefix: currency == 'USD' ? r'$ ' : '${currencyLabel(currency)} ',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FieldLabel('Goes into'),
          BalancePicker(
            wallets: wallets,
            selectedAccountId: accountId,
            keyPrefix: 'ir',
            onPick: (b) => setState(() => _accountId = b.account.id),
          ),
        ]),
        ChoiceChips<Repeat>(
          label: 'How often',
          keyPrefix: 'ir_rep',
          options: const [(Repeat.monthly, 'Every month', 'monthly'), (Repeat.weekly, 'Every week', 'weekly')],
          selected: _repeat,
          onChanged: (r) => setState(() => _repeat = r),
        ),
        if (monthly)
          DTextField(
            key: const Key('ir_day'),
            controller: _day,
            label: 'Day of the month',
            hint: '25',
            errorText: badDay && _day.text.trim().isNotEmpty ? 'Use a day from 1 to 31' : null,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
          )
        else
          ChoiceChips<int>(
            label: 'Day',
            keyPrefix: 'ir_wd',
            options: [for (var d = 1; d <= 7; d++) (d, weekdayShort[d - 1], '$d')],
            selected: _weekday,
            onChanged: (d) => setState(() => _weekday = d),
          ),
        Text('Dalafin adds it to the wallet on that day, starting tomorrow.', style: DT.caption),
      ],
    );
  }
}
