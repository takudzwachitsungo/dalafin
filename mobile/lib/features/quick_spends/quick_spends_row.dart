import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../core/fees/fee_engine.dart';
import '../../core/fees/fee_rules_provider.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../data/quick_spend_repository.dart';
import '../../domain/models.dart';
import '../../domain/quick_spend.dart';
import '../log_spend/presentation/screens/log_spend_screen.dart';
import 'quick_spend_sheet.dart';

final quickSpendRepositoryProvider = Provider((ref) => QuickSpendRepository(ref.watch(databaseProvider)));

final quickSpendsProvider = FutureProvider<List<QuickSpend>>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(quickSpendRepositoryProvider).list();
});

/// Logs [q] now, with an Undo. Returns whether it was logged: with its wallet gone it opens
/// the editor instead, and an amount big enough to pause on opens the Spend screen filled in.
Future<bool> logQuickSpend(BuildContext context, WidgetRef ref, QuickSpend q) async {
  final accounts = await ref.read(accountsProvider.future);
  if (!context.mounted) return false;
  final account = accounts.where((a) => a.account.id == q.accountId).firstOrNull?.account;
  if (account == null) {
    await showFormSheet<void>(context, QuickSpendSheet(existing: q));
    return false;
  }
  if (needsPause(amountCents: q.amountCents, currency: account.currency, category: q.category)) {
    await Navigator.push(
        context, MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => LogSpendScreen(prefill: q)));
    return false;
  }
  final provider = providerFor(account.tariff);
  final kind = kindsFor(provider).first;
  final id = const Uuid().v4();
  // Kept, not read later: Undo can be tapped after this screen has closed.
  final actions = ref.read(transactionActionsProvider);
  await actions.add(Txn(
    id: id,
    type: TxnType.expense,
    accountId: account.id,
    amountCents: q.amountCents,
    feeCents: quoteFee(ref.read(feeRulesProvider), q.amountCents, provider, kind, account.currency).chargeCents,
    category: q.category,
    note: q.label,
    kind: kind,
    occurredAt: ref.read(clockProvider)(),
  ));
  if (context.mounted) {
    showToast(
      context,
      'Logged ${q.label} ${formatMoney(q.amountCents, account.currency)}',
      kind: ToastKind.success,
      actionLabel: 'Undo',
      actionKey: const Key('qs_undo'),
      duration: const Duration(seconds: 5),
      onAction: () => actions.delete(id),
    );
  }
  return true;
}

/// One-tap spends in a scrolling row, ending with "+". Tap logs it; hold to change it.
class QuickSpendsRow extends ConsumerStatefulWidget {
  const QuickSpendsRow({super.key, this.onLogged});

  /// After one is logged (the Spend screen closes itself).
  final VoidCallback? onLogged;

  @override
  ConsumerState<QuickSpendsRow> createState() => _QuickSpendsRowState();
}

class _QuickSpendsRowState extends ConsumerState<QuickSpendsRow> {
  bool _busy = false;

  Future<void> _log(QuickSpend q) async {
    if (_busy) return; // a double tap is one kombi
    _busy = true;
    try {
      final logged = await logQuickSpend(context, ref, q);
      if (logged && mounted) widget.onLogged?.call();
    } finally {
      _busy = false;
    }
  }

  void _edit([QuickSpend? q]) => showFormSheet<void>(context, QuickSpendSheet(existing: q));

  @override
  Widget build(BuildContext context) {
    final quick = ref.watch(quickSpendsProvider).valueOrNull ?? const <QuickSpend>[];
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    String currency(QuickSpend q) =>
        accounts.where((a) => a.account.id == q.accountId).firstOrNull?.account.currency ?? 'USD';

    return SingleChildScrollView(
      key: const Key('quick_spends'),
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final q in quick) ...[
          GestureDetector(
            onLongPress: () => _edit(q),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: SelectPill(
                key: Key('qs_${q.id}'),
                label: '${q.label} ${formatMoney(q.amountCents, currency(q))}',
                icon: DT.categoryIcon(q.category),
                selected: false,
                onTap: () => _log(q),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        SelectPill(
          key: const Key('qs_add'),
          label: quick.isEmpty ? 'Add a quick spend' : 'Add',
          icon: Iconsax.add_copy,
          selected: false,
          onTap: _edit,
        ),
      ]),
    );
  }
}
