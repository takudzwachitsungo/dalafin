import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/ui/kit.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../domain/models.dart';
import '../log_spend/presentation/screens/log_spend_screen.dart';
import '../wallets/money_movement_sheet.dart';

const int historyDays = 90;

/// Last 90 days of transactions, newest first; optionally for one wallet.
final historyProvider = FutureProvider.family<List<Txn>, String?>((ref, accountId) async {
  ref.watch(dataVersionProvider);
  final now = ref.watch(clockProvider)();
  final from = DateTime(now.year, now.month, now.day - (historyDays - 1));
  final to = DateTime(now.year, now.month, now.day + 1);
  final all = await ref.watch(transactionRepositoryProvider).inRange(from, to);
  if (accountId == null) return all;
  return all.where((t) => t.accountId == accountId || t.toAccountId == accountId).toList();
});

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key, this.accountId});
  final String? accountId;

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  /// Rows swiped away; hidden at once because the provider reloads async.
  final Set<String> _hidden = {};

  Future<void> _delete(Txn txn, String title) async {
    setState(() => _hidden.add(txn.id));
    final actions = ref.read(transactionActionsProvider);
    final messenger = ScaffoldMessenger.of(context);
    await actions.delete(txn.id);
    messenger.showSnackBar(SnackBar(
      content: Text('Deleted $title'),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          await actions.add(txn);
          if (mounted) setState(() => _hidden.remove(txn.id));
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final accountId = widget.accountId;
    final txns = (ref.watch(historyProvider(accountId)).valueOrNull ?? const <Txn>[])
        .where((t) => !_hidden.contains(t.id))
        .toList();
    final accounts = {
      for (final a in ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[]) a.account.id: a.account
    };
    final title = accountId == null ? 'History' : (accounts[accountId]?.name ?? 'History');

    final now = ref.watch(clockProvider)();
    final rows = <Widget>[];
    String? lastDay;
    for (final t in txns) {
      final day = dayKey(t.occurredAt);
      if (day != lastDay) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
          child: Text(_dayLabel(t.occurredAt, now), style: DT.caption.copyWith(fontWeight: FontWeight.w700)),
        ));
        lastDay = day;
      }
      rows.add(_TxnRow(txn: t, accounts: accounts, onDelete: _delete));
    }

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Row(children: [
              if (Navigator.of(context).canPop())
                RoundIconButton(icon: Iconsax.arrow_left_copy, tooltip: 'Back', onPressed: () => Navigator.of(context).maybePop()),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: DT.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
          ),
          Expanded(
            child: txns.isEmpty
                ? Center(child: Text('Nothing logged in the last 90 days.', style: DT.caption))
                : ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: rows),
          ),
        ]),
      ),
    );
  }

  static String _dayLabel(DateTime at, DateTime now) {
    final d = DateTime(at.year, at.month, at.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return DateFormat('EEE d MMM').format(at);
  }
}

class _TxnRow extends StatelessWidget {
  const _TxnRow({required this.txn, required this.accounts, required this.onDelete});
  final Txn txn;
  final Map<String, Account> accounts;
  final Future<void> Function(Txn txn, String title) onDelete;

  String _name(String? id) => accounts[id]?.name ?? 'Wallet';

  @override
  Widget build(BuildContext context) {
    final currency = accounts[txn.accountId]?.currency ?? 'USD';
    final (title, subtitle, amount, color, icon) = switch (txn.type) {
      TxnType.expense => (
          txn.note ?? txn.category ?? 'Expense',
          '${txn.category ?? 'Other'} · ${_name(txn.accountId)}${txn.feeCents > 0 ? ' · fee ${formatMoney(txn.feeCents, currency)}' : ''}',
          '-${formatMoney(txn.totalCents, currency)}',
          DT.categoryColor(txn.category ?? ''),
          DT.categoryIcon(txn.category ?? ''),
        ),
      TxnType.income => (
          txn.note ?? 'Income',
          'Into ${_name(txn.accountId)}',
          '+${formatMoney(txn.amountCents, currency)}',
          DT.limeInk,
          Iconsax.money_recive_copy,
        ),
      TxnType.transfer => (
          txn.note ?? 'Transfer',
          '${_name(txn.accountId)} → ${_name(txn.toAccountId)}${txn.feeCents > 0 ? ' · fee ${formatMoney(txn.feeCents, currency)}' : ''}',
          formatMoney(txn.amountCents, currency),
          DT.sky,
          Iconsax.arrow_swap_horizontal_copy,
        ),
    };

    return Dismissible(
      key: Key('txn_${txn.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(color: DT.danger.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(DT.rCard)),
        child: const Icon(Iconsax.trash_copy, color: Colors.white),
      ),
      confirmDismiss: (_) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Delete this entry?', style: TextStyle(fontWeight: FontWeight.w700, color: DT.text)),
          content: Text('$title · $amount', style: DT.body.copyWith(color: DT.text2)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: TextStyle(color: DT.text2))),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Delete', style: TextStyle(color: DT.danger, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ).then((v) => v ?? false),
      onDismissed: (_) => onDelete(txn, title),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DCard(
          padding: const EdgeInsets.all(14),
          onTap: () => _edit(context),
          child: Row(children: [
            IconTile(icon: icon, color: color, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: DT.label.copyWith(fontSize: 14.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 3),
                Text(subtitle, style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            const SizedBox(width: 10),
            Text(amount,
                style: DT.bodyStrong.copyWith(color: txn.type == TxnType.income ? DT.limeInk : DT.text, fontSize: 14.5)),
          ]),
        ),
      ),
    );
  }

  void _edit(BuildContext context) {
    switch (txn.type) {
      case TxnType.expense:
        Navigator.push(context, MaterialPageRoute(builder: (_) => LogSpendScreen(editing: txn)));
      case TxnType.income:
        MoneyMovementSheet.show(context, MoneyMovementSheet.income(editing: txn));
      case TxnType.transfer:
        MoneyMovementSheet.show(context, MoneyMovementSheet.transfer(editing: txn));
    }
  }
}
