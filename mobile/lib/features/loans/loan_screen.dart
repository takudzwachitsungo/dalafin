import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/money/money.dart';
import '../../core/ui/kit.dart';
import '../../domain/loans.dart';
import '../rounds/rounds.dart' show longDay;
import 'loan_form.dart';
import 'loans.dart';

/// One loan: what is left, when it is due, its payments, and what to do next.
class LoanScreen extends ConsumerWidget {
  const LoanScreen({super.key, required this.loanId});
  final String loanId;

  /// A message for the person to send themselves.
  static String reminderText(LoanView v) {
    final l = v.loan;
    final s = v.status;
    final next = s.nextDue;
    final amount = formatMoney(s.overdueCents > 0 ? s.overdueCents : (next?.leftCents ?? s.leftCents), l.currency);
    final when = next == null
        ? 'from ${longDay(l.startDate)}'
        : s.overdueCents > 0
            ? 'was due on ${longDay(next.date)}'
            : 'is due on ${longDay(next.date)}';
    return next == null
        ? 'Hi ${l.person}, just a reminder about the $amount I lent you $when. Thank you!'
        : 'Hi ${l.person}, just a reminder that the $amount I lent you $when. Thank you!';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = (ref.watch(loansProvider).valueOrNull ?? const <LoanView>[]).where((x) => x.loan.id == loanId).firstOrNull;
    if (v == null) return Scaffold(backgroundColor: DT.bg, body: const SizedBox.shrink());
    final l = v.loan;
    final s = v.status;
    final actions = ref.read(loanActionsProvider);
    String money(int c) => formatMoney(c, l.currency);

    Future<void> close() async {
      final yes = await confirmDialog(context,
          icon: Iconsax.close_circle_copy,
          title: l.lent ? 'Write off ${money(s.leftCents)}?' : 'Mark ${money(s.leftCents)} as forgiven?',
          message: l.lent
              ? 'You stop expecting this money. The loan moves to Closed and reminders stop. Your wallets stay as they are.'
              : '${l.person} no longer expects this money. The loan moves to Closed and reminders stop.',
          confirmLabel: l.lent ? 'Write off' : 'Forgiven');
      if (yes) await actions.writeOff(l);
    }

    Future<void> delete() async {
      final yes = await confirmDialog(context,
          icon: Iconsax.trash_copy,
          title: 'Delete this loan?',
          message: 'It goes as if it never happened, with its payments and what they changed in your wallets.',
          confirmLabel: 'Delete',
          danger: true);
      if (!yes) return;
      await actions.delete(l);
      if (context.mounted) Navigator.pop(context);
    }

    Future<void> undo(LoanPayment p) async {
      final yes = await confirmDialog(context,
          icon: Iconsax.undo_copy,
          title: 'Remove this payment?',
          message: p.txnId == null
              ? '${money(p.amountCents)} on ${longDay(p.date)} is taken off the loan.'
              : '${money(p.amountCents)} on ${longDay(p.date)} is taken off the loan and out of the wallet.',
          confirmLabel: 'Remove',
          danger: true);
      if (yes) await actions.undoPayment(p);
    }

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: ListView(padding: pagePadding(bottom: 28), children: [
          PageHeader(
            title: l.person,
            subtitle: l.lent ? 'You lent' : 'You borrowed',
            onBack: () => Navigator.maybePop(context),
            trailing: RoundIconButton(
                key: const Key('loan_edit'),
                icon: Iconsax.edit_2_copy,
                tooltip: 'Edit',
                onPressed: () => showFormSheet<void>(context, LoanForm(editing: v))),
          ),
          const SizedBox(height: 16),
          DCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.closed ? 'Closed' : (l.lent ? 'Left to get back' : 'Left to pay'), style: DT.caption),
              const SizedBox(height: 6),
              Text(money(s.writtenOff || !s.closed ? s.leftCents : 0), style: DT.cardNumber),
              const SizedBox(height: 6),
              Text(loanCaption(v),
                  style: DT.bodyStrong.copyWith(color: s.overdueCents > 0 ? DT.danger : (s.closed ? DT.limeInk : null))),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  minHeight: 7,
                  value: s.totalCents == 0 ? 0 : (s.paidCents / s.totalCents).clamp(0.0, 1.0),
                  backgroundColor: DT.surfaceHigh,
                  color: DT.lime,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '${money(s.paidCents)} paid of ${money(s.totalCents)}'
                '${s.totalCents > l.principalCents ? ', with ${money(s.totalCents - l.principalCents)} interest' : ''}',
                style: DT.caption,
              ),
              if (s.excessCents > 0) ...[
                const SizedBox(height: 2),
                Text('${money(s.excessCents)} extra was paid.', style: DT.caption),
              ],
              const SizedBox(height: 2),
              Text(loanTerms(l), style: DT.caption),
              if (l.note != null) ...[const SizedBox(height: 2), Text(l.note!, style: DT.caption)],
            ]),
          ),
          const SizedBox(height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final b in [
              if (!s.closed)
                ActionButton(
                    key: const Key('loan_pay'),
                    icon: Iconsax.money_tick_copy,
                    label: l.lent ? 'Got paid' : 'I paid',
                    color: DT.limeInk,
                    onTap: () => showFormSheet<void>(context, LoanPaymentForm(view: v))),
              if (!s.closed && l.lent)
                ActionButton(
                    key: const Key('loan_remind'),
                    icon: Iconsax.message_copy,
                    label: 'Remind',
                    color: DT.sky,
                    onTap: () => ref.read(shareTextProvider)(reminderText(v))),
              if (!s.closed)
                ActionButton(
                    key: const Key('loan_close'),
                    icon: Iconsax.close_circle_copy,
                    label: l.lent ? 'Write off' : 'Forgiven',
                    color: DT.amber,
                    onTap: close),
              if (s.writtenOff)
                ActionButton(
                    key: const Key('loan_reopen'),
                    icon: Iconsax.undo_copy,
                    label: 'Reopen',
                    color: DT.sky,
                    onTap: () => actions.reopen(l)),
              ActionButton(
                  key: const Key('loan_delete'),
                  icon: Iconsax.trash_copy,
                  label: 'Delete',
                  color: DT.coral,
                  onTap: delete),
            ])
              Expanded(child: b),
          ]),
          if (l.plan == LoanPlan.monthly) ...[
            const SizedBox(height: 22),
            const SectionHeader('Payment plan'),
            GroupCard(children: [
              for (final i in s.schedule)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(children: [
                    Icon(i.leftCents <= 0 ? Iconsax.tick_circle_copy : Iconsax.record_copy,
                        size: 20, color: i.leftCents <= 0 ? DT.limeInk : DT.text3),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(longDay(i.date), style: DT.label),
                        if (i.interestCents > 0)
                          Text('${money(i.principalCents)} + ${money(i.interestCents)} interest', style: DT.caption),
                        if (i.paidCents > 0 && i.leftCents > 0) Text('${money(i.leftCents)} still to pay', style: DT.caption),
                      ]),
                    ),
                    const SizedBox(width: 10),
                    Text(money(i.amountCents), style: DT.bodyStrong),
                  ]),
                ),
            ]),
          ],
          if (v.payments.isNotEmpty) ...[
            const SizedBox(height: 22),
            const SectionHeader('Payments'),
            GroupCard(children: [
              for (final p in v.payments.reversed)
                GroupRow(
                  key: Key('payment_${p.id}'),
                  icon: Iconsax.money_tick_copy,
                  color: DT.limeInk,
                  title: money(p.amountCents),
                  subtitle: longDay(p.date),
                  trailing: IconButton(
                    key: Key('pay_undo_${p.id}'),
                    tooltip: 'Remove',
                    icon: Icon(Iconsax.trash_copy, size: 18, color: DT.text3),
                    onPressed: () => undo(p),
                  ),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}
