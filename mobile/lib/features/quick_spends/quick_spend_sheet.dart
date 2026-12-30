import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/models.dart';
import '../../domain/quick_spend.dart';
import '../../domain/wallets.dart';
import '../log_spend/presentation/screens/log_spend_screen.dart' show expenseCategories;
import '../wallets/balance_picker.dart';
import 'quick_spends_row.dart';

/// Add a one-tap spend, or change or delete [existing].
class QuickSpendSheet extends ConsumerStatefulWidget {
  const QuickSpendSheet({super.key, this.existing});
  final QuickSpend? existing;

  @override
  ConsumerState<QuickSpendSheet> createState() => _QuickSpendSheetState();
}

class _QuickSpendSheetState extends ConsumerState<QuickSpendSheet> {
  final _label = TextEditingController();
  final _amount = TextEditingController();
  String _category = 'Transport';
  String? _accountId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final q = widget.existing;
    if (q == null) return;
    _label.text = q.label;
    _amount.text = '${q.amountCents ~/ 100}.${(q.amountCents % 100).toString().padLeft(2, '0')}';
    _category = q.category;
    _accountId = q.accountId;
  }

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save(String accountId) async {
    setState(() => _saving = true);
    final repo = ref.read(quickSpendRepositoryProvider);
    final existing = widget.existing;
    final label = _label.text.trim();
    final cents = parseToCents(_amount.text.trim())!;
    if (existing != null) {
      await repo.update(existing.copyWith(label: label, amountCents: cents, category: _category, accountId: accountId));
    } else {
      final all = await repo.list();
      await repo.create(QuickSpend(
        id: const Uuid().v4(),
        label: label,
        amountCents: cents,
        category: _category,
        accountId: accountId,
        position: all.isEmpty ? 0 : all.last.position + 1,
      ));
    }
    ref.read(dataVersionProvider.notifier).state++;
    if (!mounted) return;
    if (existing == null) showToast(context, 'Tap $label to log it. Hold it to change it.');
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    setState(() => _saving = true);
    await ref.read(quickSpendRepositoryProvider).delete(widget.existing!.id);
    ref.read(dataVersionProvider.notifier).state++;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (final a in ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[])
        if (a.account.accountType != 'investment') a,
    ];
    final wallets = groupWallets(rows);
    final picked = rows.where((a) => a.account.id == _accountId).firstOrNull ??
        (wallets.isEmpty ? null : rememberedBalance(wallets.first, ref.watch(sharedPrefsProvider)));
    final currency = picked?.account.currency ?? 'USD';
    final valid =
        _label.text.trim().isNotEmpty && (parseToCents(_amount.text.trim()) ?? 0) > 0 && picked != null;

    return FormSheet(
      title: widget.existing == null ? 'Quick spend' : 'Change quick spend',
      icon: Iconsax.flash_copy,
      submitLabel: 'Save',
      submitKey: const Key('qse_save'),
      onSubmit: valid && !_saving ? () => _save(picked.account.id) : null,
      children: [
        DTextField(
          key: const Key('qse_label'),
          controller: _label,
          label: 'What do you buy often?',
          hint: 'Kombi, lunch, bread',
          onChanged: (_) => setState(() {}),
        ),
        DTextField(
          key: const Key('qse_amount'),
          controller: _amount,
          label: 'Usual price',
          hint: '0.00',
          prefix: currency == 'USD' ? r'$ ' : '${currencyLabel(currency)} ',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FieldLabel('Paid from'),
          BalancePicker(
            wallets: wallets,
            selectedAccountId: picked?.account.id,
            keyPrefix: 'qse',
            onPick: (b) => setState(() => _accountId = b.account.id),
          ),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FieldLabel('Category'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in expenseCategories)
              SelectPill(
                key: Key('qse_cat_$c'),
                label: c,
                icon: DT.categoryIcon(c),
                color: DT.categoryColor(c),
                selected: c == _category,
                onTap: () => setState(() => _category = c),
              ),
          ]),
        ]),
        if (widget.existing != null)
          GhostButton(
            buttonKey: const Key('qse_delete'),
            label: 'Delete',
            icon: Iconsax.trash_copy,
            color: DT.danger,
            onPressed: _saving ? null : _delete,
          ),
      ],
    );
  }
}
