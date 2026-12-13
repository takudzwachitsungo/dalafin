import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/constants/app_colors.dart';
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

    final rows = <Widget>[];
    String? lastDay;
    for (final t in txns) {
      final day = dayKey(t.occurredAt);
      if (day != lastDay) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text(DateFormat('EEE d MMM').format(t.occurredAt),
              style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textSecondary, fontSize: 13)),
        ));
        lastDay = day;
      }
      rows.add(_TxnRow(txn: t, accounts: accounts, onDelete: _delete));
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(title, style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold))),
      body: txns.isEmpty
          ? const Center(child: Text('Nothing logged in the last 90 days.', style: TextStyle(color: AppColors.textSecondary)))
          : ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: rows),
    );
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
          AppColors.textPrimary,
          Icons.shopping_bag_outlined,
        ),
      TxnType.income => (
          txn.note ?? 'Income',
          _name(txn.accountId),
          '+${formatMoney(txn.amountCents, currency)}',
          AppColors.safeGreen,
          Icons.south_west,
        ),
      TxnType.transfer => (
          txn.note ?? 'Transfer',
          '${_name(txn.accountId)} → ${_name(txn.toAccountId)}${txn.feeCents > 0 ? ' · fee ${formatMoney(txn.feeCents, currency)}' : ''}',
          formatMoney(txn.amountCents, currency),
          AppColors.infoIndigo,
          Icons.swap_horiz,
        ),
    };

    return Dismissible(
      key: Key('txn_${txn.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(color: AppColors.dangerRed, borderRadius: BorderRadius.circular(14)),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      confirmDismiss: (_) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete this entry?'),
          content: Text('$title · $amount'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete', style: TextStyle(color: AppColors.dangerRed)),
            ),
          ],
        ),
      ).then((v) => v ?? false),
      onDismissed: (_) => onDelete(txn, title),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppColors.glassBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
          onTap: () => _edit(context),
          leading: CircleAvatar(backgroundColor: AppColors.surfaceLight, child: Icon(icon, color: color, size: 20)),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
          subtitle: Text(subtitle, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          trailing: Text(amount, style: TextStyle(fontWeight: FontWeight.bold, color: color)),
          ),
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
