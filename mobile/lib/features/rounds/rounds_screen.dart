import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/rounds.dart';
import 'round_form.dart';
import 'round_screen.dart';
import 'rounds.dart';

/// Your rounds: who receives when, and what you owe next.
class RoundsScreen extends ConsumerWidget {
  const RoundsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rounds = ref.watch(roundsProvider).valueOrNull ?? const <Round>[];
    final today = ref.watch(clockProvider)();
    void add() => showFormSheet<void>(context, const RoundForm());

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: ListView(padding: pagePadding(bottom: 28), children: [
          PageHeader(
            title: 'Rounds',
            subtitle: 'Everyone pays in, one person receives each turn',
            onBack: () => Navigator.maybePop(context),
            trailing: RoundIconButton(key: const Key('add_round'), icon: Iconsax.add_copy, tooltip: 'Add round', onPressed: add),
          ),
          const SizedBox(height: 16),
          if (rounds.isEmpty)
            EmptyState(
              icon: Iconsax.people_copy,
              message: 'Add a round you\'re part of. Dalafin reminds you before each payment and shows when it\'s your turn.',
              actionKey: const Key('empty_add_round'),
              actionLabel: 'Add a round',
              onAction: add,
            )
          else
            for (final r in rounds) ...[
              _RoundRow(round: r, today: today),
              const SizedBox(height: 10),
            ],
        ]),
      ),
    );
  }
}

class _RoundRow extends ConsumerWidget {
  const _RoundRow({required this.round, required this.today});
  final Round round;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = round;
    final events = ref.watch(roundEventsProvider(r.id)).valueOrNull ?? const <RoundEvent>[];
    final due = duePeriod(r, events, today);
    final amount = formatMoney(r.contributionCents, r.currency);
    return DCard(
      key: Key('round_${r.id}'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RoundScreen(roundId: r.id))),
      child: Row(children: [
        IconTile(icon: Iconsax.people_copy, color: DT.purple, size: 42),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.name, style: DT.label.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(
              due == null
                  ? 'Finished · ${r.members.length} members'
                  : '$amount ${frequencyLabel(r.frequency)} · next ${dayMonth(due.date)}'
                      '${due.recipientIndex == r.myIndex ? ' · your turn' : ''}',
              style: DT.caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ]),
        ),
        Icon(Iconsax.arrow_right_3_copy, size: 18, color: DT.text3),
      ]),
    );
  }
}

/// Wallets tab card: how many rounds and what's next.
class RoundsCard extends ConsumerWidget {
  const RoundsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rounds = ref.watch(roundsProvider).valueOrNull ?? const <Round>[];
    final today = ref.watch(clockProvider)();
    final next = [
      for (final r in rounds)
        if (nextPeriod(r, today) case final p?) (r, p)
    ]..sort((a, b) => a.$2.date.compareTo(b.$2.date));
    return DCard(
      key: const Key('rounds_card'),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RoundsScreen())),
      child: Row(children: [
        IconTile(icon: Iconsax.people_copy, color: DT.purple, size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Rounds', style: DT.label.copyWith(fontSize: 15)),
            Text(
              rounds.isEmpty
                  ? 'Add a round you\'re part of'
                  : next.isEmpty
                      ? '${rounds.length} round${rounds.length == 1 ? '' : 's'}, all finished'
                      : '${formatMoney(next.first.$1.contributionCents, next.first.$1.currency)} next on '
                          '${dayMonth(next.first.$2.date)} · ${next.first.$1.name}',
              style: DT.caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ]),
        ),
        Icon(Iconsax.arrow_right_3_copy, size: 18, color: DT.text3),
      ]),
    );
  }
}
