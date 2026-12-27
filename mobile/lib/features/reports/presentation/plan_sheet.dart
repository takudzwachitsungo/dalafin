import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../core/money/money.dart';
import '../../../core/providers.dart';
import '../../../core/ui/kit.dart';
import '../../../domain/budget_engine.dart';
import '../../../domain/models.dart';

/// Opens the monthly plan (income, fixed bills, savings) as a form sheet.
Future<void> showPlanSheet(BuildContext context) => showFormSheet<void>(context, const PlanSheet());

/// Monthly income, fixed bills and savings, with a live preview of the daily limit.
class PlanSheet extends ConsumerStatefulWidget {
  const PlanSheet({super.key});

  @override
  ConsumerState<PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends ConsumerState<PlanSheet> {
  late final TextEditingController _income;
  late final TextEditingController _fixed;
  late final TextEditingController _savings;

  static String _input(int cents) => '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    final s = ref.read(settingsProvider);
    _income = TextEditingController(text: _input(s.monthlyIncomeCents));
    _fixed = TextEditingController(text: _input(s.fixedExpensesCents));
    _savings = TextEditingController(text: _input(s.savingsTargetCents));
  }

  @override
  void dispose() {
    _income.dispose();
    _fixed.dispose();
    _savings.dispose();
    super.dispose();
  }

  int? _cents(TextEditingController c) => c.text.trim().isEmpty ? 0 : parseToCents(c.text.trim());

  BudgetSettings? _draft() {
    final income = _cents(_income), fixed = _cents(_fixed), savings = _cents(_savings);
    if (income == null || fixed == null || savings == null || income == 0) return null;
    return ref
        .read(settingsProvider)
        .copyWith(monthlyIncomeCents: income, fixedExpensesCents: fixed, savingsTargetCents: savings);
  }

  Future<void> _save(BudgetSettings draft) async {
    await ref.read(settingsProvider.notifier).save(draft);
    ref.read(dataVersionProvider.notifier).state++;
    if (mounted) Navigator.of(context).pop();
  }

  Widget _field(String key, TextEditingController c, String label) => DTextField(
        key: Key(key),
        controller: c,
        label: label,
        prefix: r'$ ',
        onChanged: (_) => setState(() {}),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      );

  @override
  Widget build(BuildContext context) {
    final draft = _draft();
    final now = ref.watch(clockProvider)();
    return FormSheet(
      title: 'Monthly plan',
      icon: Iconsax.chart_21_copy,
      submitKey: const Key('settings_save'),
      submitLabel: 'Save plan',
      onSubmit: draft == null ? null : () => _save(draft),
      children: [
        _field('settings_income', _income, 'Monthly income'),
        _field('settings_fixed', _fixed, 'Fixed bills each month'),
        _field('settings_savings', _savings, 'Savings target each month'),
        Row(children: [
          Expanded(child: Text('Safe daily spend', style: DT.body.copyWith(color: DT.text2))),
          Text(
            draft == null ? 'Enter a monthly income.' : formatCents(dailyLimitCents(draft, now)),
            style: DT.cardNumber.copyWith(color: DT.limeInk, fontSize: 20),
          ),
        ]),
      ],
    );
  }
}
