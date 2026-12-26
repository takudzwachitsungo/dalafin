import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../core/providers.dart';
import '../../../core/ui/kit.dart';
import '../../reports/presentation/screens/trends_reports_screen.dart';
import '../../settings/settings_screen.dart';
import '../../wishlist/presentation/screens/wishlist_screen.dart';

const getStartedDismissedKey = 'get_started_dismissed';
const reminderTimeKey = 'reminder_time';

/// What a new person has done of the first steps.
class GetStartedState {
  const GetStartedState({
    required this.spent,
    required this.wished,
    required this.limited,
    required this.reminded,
    required this.dismissed,
  });
  final bool spent, wished, limited, reminded, dismissed;

  bool get allDone => spent && wished && limited && reminded;
  bool get visible => !dismissed && !allDone;
}

final getStartedProvider = FutureProvider<GetStartedState>((ref) async {
  ref.watch(dataVersionProvider);
  final prefs = ref.watch(sharedPrefsProvider);
  final txns = ref.watch(transactionRepositoryProvider);
  return GetStartedState(
    spent: await txns.hasAnyExpense(),
    wished: (await ref.watch(wishlistRepositoryProvider).list()).isNotEmpty,
    limited: (await txns.getCategoryLimits()).isNotEmpty,
    reminded: prefs.getString(reminderTimeKey) != null,
    dismissed: prefs.getBool(getStartedDismissedKey) ?? false,
  );
});

/// A short checklist on Home for someone new. Each row opens the right screen;
/// it goes away when everything is done or the person closes it.
class GetStartedCard extends ConsumerWidget {
  const GetStartedCard({super.key, required this.state, required this.onLogSpend});
  final GetStartedState state;
  final VoidCallback onLogSpend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(Widget screen) => Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    final done = [state.spent, state.wished, state.limited, state.reminded].where((d) => d).length;
    return DCard(
      key: const Key('get_started'),
      padding: const EdgeInsets.fromLTRB(18, 12, 8, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Get started', style: DT.label.copyWith(fontSize: 16))),
          Text('$done of 4', style: DT.caption),
          IconButton(
            key: const Key('gs_dismiss'),
            tooltip: 'Hide',
            icon: Icon(Iconsax.close_circle_copy, color: DT.text3, size: 20),
            onPressed: () async {
              await ref.read(sharedPrefsProvider).setBool(getStartedDismissedKey, true);
              ref.invalidate(getStartedProvider);
            },
          ),
        ]),
        _Step(keyName: 'gs_spend', label: 'Log your first spend', done: state.spent, onTap: onLogSpend),
        _Step(
            keyName: 'gs_wish',
            label: 'Put something on your wishlist',
            done: state.wished,
            onTap: () => open(const WishlistScreen())),
        _Step(
            keyName: 'gs_limit',
            label: 'Set a category limit',
            done: state.limited,
            onTap: () => open(const TrendsReportsScreen())),
        _Step(
            keyName: 'gs_reminder',
            label: 'Turn on a daily reminder',
            done: state.reminded,
            onTap: () => open(const SettingsScreen())),
      ]),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.keyName, required this.label, required this.done, required this.onTap});
  final String keyName;
  final String label;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        key: Key(keyName),
        onTap: done ? null : onTap,
        borderRadius: BorderRadius.circular(DT.rSmall),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(children: [
            Icon(done ? Iconsax.tick_circle : Iconsax.record_copy,
                size: 20, color: done ? DT.limeInk : DT.text3, semanticLabel: done ? 'done' : 'to do'),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label,
                  style: DT.body.copyWith(
                    color: done ? DT.text3 : DT.text,
                    decoration: done ? TextDecoration.lineThrough : null,
                  )),
            ),
            if (!done) Icon(Iconsax.arrow_right_3_copy, size: 16, color: DT.text3),
            const SizedBox(width: 10),
          ]),
        ),
      );
}
