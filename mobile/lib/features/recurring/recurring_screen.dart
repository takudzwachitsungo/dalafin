import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/models.dart';
import '../../domain/recurring.dart';
import '../log_spend/presentation/screens/log_spend_screen.dart';
import '../wallets/balance_picker.dart' show currencyLabel;
import 'add_bill_screen.dart';
import 'income_rule_sheet.dart';
import 'recurring.dart';
import 'recurring_actions.dart';

/// Everything that logs itself, income then spending: what, how often, which wallet; pause or delete.
class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(recurringRulesProvider).valueOrNull ?? const <RecurringRule>[];
    final wallets = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    Account? walletOf(RecurringRule r) => wallets.where((w) => w.account.id == r.accountId).firstOrNull?.account;

    final actions = ref.read(recurringActionsProvider);

    Future<void> delete(RecurringRule r) async {
      final yes = await confirmDialog(
        context,
        icon: Iconsax.trash_copy,
        title: 'Stop ${r.title}?',
        message: 'It won\'t be logged any more. What\'s already logged stays in History.',
        confirmLabel: 'Delete',
        danger: true,
      );
      if (yes) await actions.deleteRule(r);
    }

    Widget card(RecurringRule r) {
      final income = r.type == RecurringType.income;
      final color = income ? DT.limeInk : DT.categoryColor(r.category);
      final wallet = walletOf(r);
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: DCard(
          key: Key('recurring_${r.id}'),
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          onTap: () => showFormSheet<void>(context, _AmountSheet(rule: r, currency: wallet?.currency ?? 'USD')),
          child: Row(children: [
            IconTile(
              icon: income ? Iconsax.money_recive_copy : DT.categoryIcon(r.category),
              color: r.paused ? DT.text3 : color,
              size: 42,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.title, style: DT.label.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  '${income ? '+' : ''}${formatMoney(r.amountCents, wallet?.currency ?? 'USD')} · ${describeRepeat(r)}'
                  '${wallet == null ? '' : ' · ${wallet.name}'}${r.paused ? ' · Paused' : ''}',
                  style: DT.caption,
                  maxLines: 2,
                ),
              ]),
            ),
            Switch(
              key: Key('rec_pause_${r.id}'),
              value: !r.paused,
              activeTrackColor: DT.lime,
              onChanged: (on) => actions.setPaused(r, !on),
            ),
            IconButton(
              key: Key('rec_delete_${r.id}'),
              tooltip: 'Delete',
              icon: Icon(Iconsax.trash_copy, color: DT.text2, size: 20),
              onPressed: () => delete(r),
            ),
          ]),
        ),
      );
    }

    final income = [for (final r in rules) if (r.type == RecurringType.income) r];
    final spending = [for (final r in rules) if (r.type == RecurringType.expense) r];

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: ListView(padding: pagePadding(), children: [
          const PageHeader(title: 'Recurring', subtitle: 'Logged for you on the day they come round'),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: GhostButton(
                buttonKey: const Key('rec_add_bill'),
                label: 'Add a bill',
                icon: Iconsax.receipt_item_copy,
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AddBillScreen())),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GhostButton(
                buttonKey: const Key('rec_add_income'),
                label: 'Add income',
                icon: Iconsax.money_recive_copy,
                onPressed: () => showFormSheet<void>(context, const IncomeRuleSheet()),
              ),
            ),
          ]),
          const SizedBox(height: 20),
          if (rules.isEmpty)
            EmptyState(
              key: const Key('rec_empty'),
              icon: Iconsax.repeat_copy,
              message: 'Nothing repeats yet. Add your salary or a bill here, or tap Repeat when you log a spend.',
              actionLabel: 'Log a spend',
              actionKey: const Key('rec_log_spend'),
              onAction: () => Navigator.push(
                  context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => const LogSpendScreen())),
            ),
          if (income.isNotEmpty) ...[
            const SectionHeader('Income', key: Key('rec_income_header')),
            for (final r in income) card(r),
            const SizedBox(height: 10),
          ],
          if (spending.isNotEmpty) ...[
            const SectionHeader('Spending', key: Key('rec_spending_header')),
            for (final r in spending) card(r),
          ],
        ]),
      ),
    );
  }
}

/// Prices go up and pay changes: a new amount from the next time it's logged.
class _AmountSheet extends ConsumerStatefulWidget {
  const _AmountSheet({required this.rule, required this.currency});
  final RecurringRule rule;
  final String currency;

  @override
  ConsumerState<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends ConsumerState<_AmountSheet> {
  late final _amount = TextEditingController(
      text: '${widget.rule.amountCents ~/ 100}.${(widget.rule.amountCents % 100).toString().padLeft(2, '0')}');
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save(int cents) async {
    setState(() => _saving = true);
    await ref.read(recurringActionsProvider).updateAmount(widget.rule, cents);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cents = parseToCents(_amount.text.trim()) ?? 0;
    return FormSheet(
      title: widget.rule.title,
      icon: Iconsax.edit_2_copy,
      submitLabel: 'Save',
      submitKey: const Key('rec_amount_save'),
      onSubmit: cents > 0 && !_saving ? () => _save(cents) : null,
      children: [
        DTextField(
          key: const Key('rec_amount'),
          controller: _amount,
          label: 'Amount',
          hint: '0.00',
          prefix: widget.currency == 'USD' ? r'$ ' : '${currencyLabel(widget.currency)} ',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        Text('Used from the next time it is logged. What\'s already in History stays the same.', style: DT.caption),
        if (widget.rule.fixed && widget.rule.planCents == 0)
          Text(
            'There was no ${currencyLabel(widget.currency)} rate when you added this, so it isn\'t in your plan by itself. '
            'If the amount changes, update your fixed bills in Plan.',
            key: const Key('rec_not_in_plan'),
            style: DT.caption,
          ),
      ],
    );
  }
}
