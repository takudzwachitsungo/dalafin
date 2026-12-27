import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/models.dart';
import '../../domain/rounds.dart';
import 'round_form.dart';
import 'rounds.dart';

class RoundScreen extends ConsumerWidget {
  const RoundScreen({super.key, required this.roundId});
  final String roundId;

  Future<Account?> _pickWallet(BuildContext context, WidgetRef ref, String title, String currency) async {
    final wallets = (await ref.read(accountsProvider.future))
        .where((w) => w.account.isActive && w.account.accountType != 'investment')
        .toList()
      ..sort((a, b) => (a.account.currency == currency ? 0 : 1).compareTo(b.account.currency == currency ? 0 : 1));
    if (!context.mounted) return null;
    return showDSheet<Account>(
      context,
      ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 16, 16, 16), children: [
        Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 12), child: Text(title, style: DT.title.copyWith(fontSize: 18))),
        if (wallets.isEmpty) Text('Add a wallet first.', style: DT.body),
        GroupCard(children: [
          for (final w in wallets)
            GroupRow(
              key: Key('round_wallet_${w.account.id}'),
              icon: Iconsax.wallet_2_copy,
              color: DT.limeInk,
              title: w.account.name,
              subtitle: formatMoney(w.balanceCents, w.account.currency),
              onTap: () => Navigator.pop(context, w.account),
            ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = (ref.watch(roundsProvider).valueOrNull ?? const <Round>[]).where((x) => x.id == roundId).firstOrNull;
    if (r == null) return Scaffold(backgroundColor: DT.bg, body: const SizedBox.shrink());
    final events = ref.watch(roundEventsProvider(r.id)).valueOrNull ?? const <RoundEvent>[];
    final today = ref.watch(clockProvider)();
    final actions = ref.read(roundActionsProvider);
    final due = duePeriod(r, events, today);
    final mine = payoutPeriod(r, events, today);
    final pot = payoutCents(r);
    String money(int c) => formatMoney(c, r.currency);
    final lastPaid = events.where((e) => e.type == RoundEventType.paid).toList()
      ..sort((a, b) => b.periodIndex.compareTo(a.periodIndex));
    final schedule = roundSchedule(r, maxPeriods: r.keepGoing ? r.members.length * 2 : 60);
    final paidTurns = {for (final e in events) if (e.type == RoundEventType.paid) e.periodIndex};

    Future<void> pay() async {
      if (due == null) return;
      final w = await _pickWallet(context, ref, 'Pay ${money(r.contributionCents)} from', r.currency);
      if (w != null) await actions.pay(r, due, w);
    }

    Future<void> receive() async {
      if (mine == null) return;
      final w = await _pickWallet(context, ref, 'Received ${money(pot)} into', r.currency);
      if (w != null) await actions.receive(r, mine, w);
    }

    Future<void> delete() async {
      final yes = await confirmDialog(context,
          icon: Iconsax.trash_copy,
          title: 'Delete ${r.name}?',
          message: 'Its reminders stop. Payments already logged stay in your wallets and History.',
          confirmLabel: 'Delete',
          danger: true);
      if (!yes) return;
      await actions.delete(r);
      if (context.mounted) Navigator.pop(context);
    }

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: ListView(padding: pagePadding(bottom: 28), children: [
          PageHeader(
            title: r.name,
            subtitle: '${money(r.contributionCents)} ${frequencyLabel(r.frequency)} · ${r.members.length} members',
            onBack: () => Navigator.maybePop(context),
            trailing: RoundIconButton(
                key: const Key('round_edit'),
                icon: Iconsax.edit_2_copy,
                tooltip: 'Edit',
                onPressed: () => showFormSheet<void>(context, RoundForm(round: r))),
          ),
          const SizedBox(height: 16),
          DCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                mine == null
                    ? 'You have received your turn'
                    : 'You receive ${money(pot)} on ${longDay(mine.date)} '
                        '(${ordinalTurn(mine.recipientIndex + 1)} of ${r.members.length})',
                key: const Key('round_position'),
                style: DT.label.copyWith(fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                due == null
                    ? 'No more payments: this round has finished.'
                    : due.recipientIndex == r.myIndex
                        ? 'Next turn ${longDay(due.date)} is yours: pay in ${money(r.contributionCents)}, receive ${money(pot)}.'
                        : 'Next: ${money(r.contributionCents)} on ${longDay(due.date)} to ${r.members[due.recipientIndex]}',
                style: DT.caption,
              ),
              if (lastPaid.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('Paid for ${dayMonth(periodAt(r, lastPaid.first.periodIndex).date)}',
                    style: DT.caption.copyWith(color: DT.limeInk)),
              ],
            ]),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: ActionButton(
                key: const Key('round_pay'),
                icon: Iconsax.money_send_copy,
                label: 'I paid',
                color: DT.coral,
                onTap: due == null ? () {} : pay,
              ),
            ),
            Expanded(
              child: ActionButton(
                key: const Key('round_received'),
                icon: Iconsax.money_recive_copy,
                label: 'I received',
                color: DT.limeInk,
                onTap: mine == null ? () {} : receive,
              ),
            ),
            Expanded(
              child: ActionButton(
                key: const Key('round_delete'),
                icon: Iconsax.trash_copy,
                label: 'Delete',
                color: DT.danger,
                onTap: delete,
              ),
            ),
          ]),
          if (due != null) ...[
            const SizedBox(height: 22),
            SectionHeader('Who has paid for ${dayMonth(due.date)}'),
            GroupCard(children: [
              for (var i = 0; i < r.members.length; i++)
                if (i != r.myIndex)
                  _MemberTick(
                    key: Key('member_paid_$i'),
                    name: r.members[i],
                    paid: events.any(
                        (e) => e.type == RoundEventType.memberPaid && e.periodIndex == due.index && e.memberIndex == i),
                    onTap: () => actions.toggleMemberPaid(r, due, i, events),
                  ),
            ]),
          ],
          const SizedBox(height: 22),
          const SectionHeader('Turns'),
          GroupCard(children: [
            for (final p in schedule)
              GroupRow(
                key: Key('turn_${p.index}'),
                icon: p.recipientIndex == r.myIndex ? Iconsax.crown_1_copy : Iconsax.user_copy,
                color: p.recipientIndex == r.myIndex ? DT.limeInk : DT.purple,
                title: '${longDay(p.date)} · ${p.recipientIndex == r.myIndex ? 'You' : r.members[p.recipientIndex]}',
                subtitle: [
                  if (r.keepGoing) 'Round ${p.cycle + 1}',
                  if (paidTurns.contains(p.index)) 'You paid',
                  if (events.any((e) => e.type == RoundEventType.received && e.periodIndex == p.index)) 'Received',
                ].join(' · ').ifEmpty(null),
              ),
          ]),
          if (events.any((e) => e.txnId != null)) ...[
            const SizedBox(height: 22),
            const SectionHeader('Logged'),
            GroupCard(children: [
              for (final e in events.where((e) => e.txnId != null))
                GroupRow(
                  key: Key('event_${e.id}'),
                  icon: e.type == RoundEventType.paid ? Iconsax.money_send_copy : Iconsax.money_recive_copy,
                  color: e.type == RoundEventType.paid ? DT.coral : DT.limeInk,
                  title: '${e.type == RoundEventType.paid ? 'Paid' : 'Received'} ${money(e.amountCents)}',
                  subtitle: 'For ${dayMonth(periodAt(r, e.periodIndex).date)}',
                  trailing: TextButton(
                    key: Key('undo_${e.id}'),
                    onPressed: () => actions.undo(e),
                    child: Text('Undo', style: DT.label.copyWith(color: DT.text2)),
                  ),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _MemberTick extends StatelessWidget {
  const _MemberTick({super.key, required this.name, required this.paid, required this.onTap});
  final String name;
  final bool paid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GroupRow(
        icon: paid ? Iconsax.tick_circle_copy : Iconsax.clock_copy,
        color: paid ? DT.limeInk : DT.text3,
        title: name,
        subtitle: paid ? 'Paid' : 'Not yet',
        onTap: onTap,
        trailing: const SizedBox.shrink(),
      );
}

extension on String {
  String? ifEmpty(String? other) => isEmpty ? other : this;
}
