import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/ui/kit.dart';
import '../../core/money/money.dart';
import '../../core/money/rates.dart';
import '../../core/providers.dart';
import '../../domain/models.dart';
import '../loans/loan_screen.dart';
import '../loans/loans.dart';
import '../log_spend/presentation/screens/log_spend_screen.dart';
import '../wallets/money_movement_sheet.dart';
import '../wallets/edit_wallet_sheet.dart';
import '../../domain/wallets.dart';

const int historyDays = 90;

/// Last 90 days of transactions, newest first; optionally for one wallet (all its balances).
final historyProvider = FutureProvider.family<List<Txn>, String?>((ref, walletId) async {
  ref.watch(dataVersionProvider);
  final now = ref.watch(clockProvider)();
  final from = DateTime(now.year, now.month, now.day - (historyDays - 1));
  final to = DateTime(now.year, now.month, now.day + 1);
  final all = await ref.watch(transactionRepositoryProvider).inRange(from, to);
  if (walletId == null) return all;
  final ids = {
    for (final a in await ref.watch(accountRepositoryProvider).listWithBalances())
      if ((a.account.walletId ?? a.account.id) == walletId) a.account.id,
  };
  return all.where((t) => ids.contains(t.accountId) || ids.contains(t.toAccountId)).toList();
});

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key, this.walletId});

  /// A wallet's id (`walletId`, or the row id of a one-balance wallet); null for everything.
  final String? walletId;

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  /// Rows swiped away; hidden at once because the provider reloads async.
  final Set<String> _hidden = {};

  Future<void> _delete(Txn txn, String title) async {
    setState(() => _hidden.add(txn.id));
    final actions = ref.read(transactionActionsProvider);
    await actions.delete(txn.id);
    if (!mounted) return;
    showToast(context, 'Deleted $title', actionLabel: 'Undo', onAction: () async {
      await actions.add(txn);
      if (mounted) setState(() => _hidden.remove(txn.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final walletId = widget.walletId;
    final txns = (ref.watch(historyProvider(walletId)).valueOrNull ?? const <Txn>[])
        .where((t) => !_hidden.contains(t.id))
        .toList();
    final rows = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    final accounts = {for (final a in rows) a.account.id: a.account};
    final wallet = walletId == null ? null : groupWallets(rows).where((w) => w.id == walletId).firstOrNull;
    final title = walletId == null ? 'History' : (wallet?.name ?? 'History');

    final loanOf = ref.watch(loanOfTxnProvider);
    final now = ref.watch(clockProvider)();
    final rates = ref.watch(ratesProvider);
    // One card per day, newest first, under a day label.
    final days = <String, List<Txn>>{};
    for (final t in txns) {
      days.putIfAbsent(dayKey(t.occurredAt), () => []).add(t);
    }
    final sections = <Widget>[];
    for (final group in days.values) {
      final spent = _daySpent(group, accounts, rates);
      sections.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
        child: Row(children: [
          Expanded(child: Text(_dayLabel(group.first.occurredAt, now), style: DT.label)),
          if (spent.isNotEmpty) Text(spent, style: DT.captionStrong),
        ]),
      ));
      sections.add(DCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (var i = 0; i < group.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, indent: 68, endIndent: 16, color: DT.stroke),
            _TxnRow(txn: group[i], accounts: accounts, loanId: loanOf[group[i].id], onDelete: _delete),
          ],
        ]),
      ));
    }

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(DT.gutter, 12, DT.gutter, 0),
            child: PageHeader(
              title: title,
              subtitle: txns.isEmpty ? null : 'Last $historyDays days · swipe left to delete',
              trailing: wallet == null
                  ? null
                  : RoundIconButton(
                      key: const Key('edit_wallet'),
                      icon: Iconsax.edit_2_copy,
                      tooltip: 'Edit wallet',
                      onPressed: () => showFormSheet<void>(context, EditWalletSheet(wallet: wallet)),
                    ),
            ),
          ),
          Expanded(
            child: txns.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: DT.gutter),
                      child: EmptyState(
                        icon: Iconsax.receipt_item_copy,
                        message: 'Nothing logged in the last $historyDays days.',
                        actionKey: const Key('empty_log_spend'),
                        actionLabel: 'Log a spend',
                        onAction: () => Navigator.push(context,
                            MaterialPageRoute(fullscreenDialog: true, builder: (_) => const LogSpendScreen())),
                      ),
                    ),
                  )
                : ListView(padding: const EdgeInsets.fromLTRB(DT.gutter, 0, DT.gutter, 32), children: sections),
          ),
        ]),
      ),
    );
  }

  /// The day's spending in USD, as Home counts it. Money with no rate is shown beside it in its own currency.
  static String _daySpent(List<Txn> day, Map<String, Account> accounts, Rates rates) {
    final byCurrency = <String, int>{};
    for (final t in day.where((t) => t.countsAsSpending)) {
      final currency = accounts[t.accountId]?.currency ?? 'USD';
      byCurrency[currency] = (byCurrency[currency] ?? 0) + t.totalCents;
    }
    var usd = 0;
    final apart = <String>[];
    for (final e in byCurrency.entries) {
      final cents = rates.toUsdCents(e.value, e.key);
      cents == null ? apart.add(formatMoney(e.value, e.key)) : usd += cents;
    }
    return [if (usd > 0) formatCents(usd), ...apart].map((m) => '−$m').join(' · ');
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
  const _TxnRow({required this.txn, required this.accounts, required this.onDelete, this.loanId});
  final Txn txn;

  /// The loan this entry belongs to; it is changed from there, so the two never disagree.
  final String? loanId;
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
          '−${formatMoney(txn.totalCents, currency)}',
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
        color: DT.danger,
        child: const Icon(Iconsax.trash_copy, color: Colors.white),
      ),
      confirmDismiss: (_) async {
        if (loanId != null) {
          showToast(context, 'Part of a loan. Tap it to change the loan.');
          return false;
        }
        return confirmDialog(
          context,
          icon: Iconsax.trash_copy,
          title: 'Delete this entry?',
          message: '$title · $amount',
          confirmLabel: 'Delete',
          danger: true,
        );
      },
      onDismissed: (_) => onDelete(txn, title),
      child: InkWell(
        onTap: () => _edit(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
              child: Icon(icon, color: color, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: DT.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(subtitle, style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            const SizedBox(width: 10),
            Text(amount, style: DT.bodyStrong.copyWith(color: txn.type == TxnType.income ? DT.limeInk : DT.text)),
          ]),
        ),
      ),
    );
  }

  void _edit(BuildContext context) {
    final loan = loanId;
    if (loan != null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => LoanScreen(loanId: loan)));
      return;
    }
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
