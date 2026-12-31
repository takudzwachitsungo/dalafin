import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/money/money.dart';
import '../../core/ui/kit.dart';
import '../../domain/loans.dart';
import 'loan_form.dart';
import 'loan_screen.dart';
import 'loans.dart';

/// Money lent and borrowed: open loans first, then the closed ones.
class LoansScreen extends ConsumerWidget {
  const LoansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loans = ref.watch(loansProvider).valueOrNull ?? const <LoanView>[];
    void add() => showFormSheet<void>(context, const LoanForm());
    int byDue(LoanView a, LoanView b) {
      final (x, y) = (a.status.nextDue?.date, b.status.nextDue?.date);
      if (x == null || y == null) return x == y ? 0 : (x == null ? 1 : -1);
      return x.compareTo(y);
    }

    final open = loans.where((v) => !v.status.closed).toList()..sort(byDue);
    final lent = open.where((v) => v.loan.lent).toList();
    final borrowed = open.where((v) => !v.loan.lent).toList();
    final closed = loans.where((v) => v.status.closed).toList();
    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: ListView(padding: pagePadding(bottom: 28), children: [
          PageHeader(
            title: 'Loans',
            subtitle: 'Money you lent or borrowed',
            onBack: () => Navigator.maybePop(context),
            trailing: RoundIconButton(key: const Key('loan_add'), icon: Iconsax.add_copy, tooltip: 'Add a loan', onPressed: add),
          ),
          const SizedBox(height: 18),
          if (loans.isEmpty)
            EmptyState(
              icon: Iconsax.money_change_copy,
              message: 'Lent someone money, or borrowed some? Keep track of what is left and get a reminder when it is due.',
              actionKey: const Key('empty_add_loan'),
              actionLabel: 'Add a loan',
              onAction: add,
            ),
          for (final (title, list, direction) in [
            ('Owed to you', lent, LoanDirection.lent),
            ('You owe', borrowed, LoanDirection.borrowed),
          ])
            if (list.isNotEmpty) ...[
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(title, style: DT.section)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(totalsText(owedTotals(open, direction)), style: DT.section, textAlign: TextAlign.right),
                ),
              ]),
              GroupCard(children: [for (final v in list) _LoanRow(v)]),
              const SizedBox(height: 22),
            ],
          if (closed.isNotEmpty) ...[
            const SectionHeader('Closed'),
            GroupCard(children: [for (final v in closed) _LoanRow(v)]),
          ],
        ]),
      ),
    );
  }
}

class _LoanRow extends StatelessWidget {
  const _LoanRow(this.v);
  final LoanView v;

  @override
  Widget build(BuildContext context) {
    final l = v.loan;
    final late = v.status.overdueCents > 0;
    return InkWell(
      key: Key('loan_${l.id}'),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LoanScreen(loanId: l.id))),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          IconTile(
              icon: l.lent ? Iconsax.money_send_copy : Iconsax.money_recive_copy,
              color: v.status.closed ? DT.text3 : (l.lent ? DT.limeInk : DT.coral),
              size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.person, style: DT.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(loanCaption(v),
                  style: DT.caption.copyWith(color: late ? DT.danger : null), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 10),
          Text(formatMoney(v.status.closed ? l.principalCents : v.status.leftCents, l.currency),
              style: DT.bodyStrong.copyWith(color: v.status.closed ? DT.text3 : null)),
        ]),
      ),
    );
  }
}

/// Wallets tab card: what is owed to you and what you owe. Not part of Total worth.
class LoansCard extends ConsumerWidget {
  const LoansCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loans = ref.watch(loansProvider).valueOrNull ?? const <LoanView>[];
    final owed = totalsText(owedTotals(loans, LoanDirection.lent));
    final owe = totalsText(owedTotals(loans, LoanDirection.borrowed));
    final late = loans.where((v) => v.status.overdueCents > 0).length;
    return DCard(
      key: const Key('loans_card'),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoansScreen())),
      child: Row(children: [
        IconTile(icon: Iconsax.money_change_copy, color: DT.amber, size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Loans', style: DT.section),
            const SizedBox(height: 2),
            if (owed.isEmpty && owe.isEmpty) Text('Money you lend or borrow, with reminders', style: DT.caption),
            if (owed.isNotEmpty)
              Text('Owed to you $owed', style: DT.caption, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (owe.isNotEmpty) Text('You owe $owe', style: DT.caption, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (late > 0) Text('$late overdue', style: DT.captionStrong.copyWith(color: DT.danger)),
          ]),
        ),
        Icon(Iconsax.arrow_right_3_copy, size: 18, color: DT.text3),
      ]),
    );
  }
}
