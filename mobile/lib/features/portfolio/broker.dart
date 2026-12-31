import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/fees/fee_rules_provider.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/broker_fees.dart';

/// The broker you trade through: null until you pick, '' when you pay no broker. Prefs `share_broker`.
class BrokerNotifier extends StateNotifier<String?> {
  BrokerNotifier(this._prefs) : super(_prefs.getString(_key));
  final SharedPreferences _prefs;
  static const _key = 'share_broker';

  Future<void> set(String broker) async {
    state = broker;
    await _prefs.setString(_key, broker);
  }
}

final brokerProvider = StateNotifierProvider<BrokerNotifier, String?>((ref) => BrokerNotifier(ref.watch(sharedPrefsProvider)));

/// The broker's charges on a trade, or null when no broker is picked.
int? brokerFeeCents(ShareFees fees, String? broker, String exchange, {required bool buying, required int amountCents}) =>
    broker == null || broker.isEmpty ? null : fees.feeCents(exchange, buying: buying, amountCents: amountCents);

/// A fee box that fills itself in until you type in it.
class FeeEntry {
  final controller = TextEditingController();
  bool _typed = false;
  int? _worked;

  /// The worked-out fee changed (shares, price, exchange or broker).
  void work(int? cents) {
    if (cents == _worked) return; // nothing new: leave a box that was just cleared alone
    _worked = cents;
    if (!_typed) controller.text = cents == null || cents == 0 ? '' : _text(cents);
  }

  /// Empty means "work it out"; the box stays empty until something else changes, so a new fee can be typed.
  void onTyped() => _typed = controller.text.trim().isNotEmpty;

  /// Null when it can't be read.
  int? get cents {
    final t = controller.text.trim();
    return t.isEmpty ? (_worked ?? 0) : parseToCents(t);
  }

  String get hint => _worked == null ? '0.00' : _text(_worked!);

  static String _text(int cents) => formatCents(cents).replaceAll(RegExp(r'[\$,]'), '');

  void dispose() => controller.dispose();
}

/// The broker row and the fee box under it.
class BrokerFeeFields extends ConsumerWidget {
  const BrokerFeeFields({
    super.key,
    required this.entry,
    required this.exchange,
    required this.buying,
    required this.prefix,
    required this.fieldKey,
    required this.onChanged,
  });
  final FeeEntry entry;
  final String exchange;
  final bool buying;
  final String prefix;
  final Key fieldKey;

  /// Called after the fee or the broker changes.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final broker = ref.watch(brokerProvider);
    final ppm = ref.watch(feeRulesProvider).shares.ppm(exchange, buying: buying);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const FieldLabel('Broker'),
      BrokerRow(onChanged: onChanged),
      const SizedBox(height: 16),
      DTextField(
        key: fieldKey,
        controller: entry.controller,
        label: 'Broker fees and charges (total)',
        hint: entry.hint,
        prefix: prefix,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) {
          entry.onTyped();
          onChanged();
        },
      ),
      if (broker != null && broker.isNotEmpty && ppm > 0) ...[
        const SizedBox(height: 6),
        Text(
          'Worked out at ${percentPpm(ppm)}: commission, VAT and exchange levies'
          '${buying ? ', stamp duty' : (exchange == 'ZSE' ? ', capital gains tax' : '')}. '
          'If your broker\'s note says something else, type that.',
          style: DT.caption,
        ),
      ],
    ]);
  }
}

/// The broker you use; tap to pick another.
class BrokerRow extends ConsumerWidget {
  const BrokerRow({super.key, this.onChanged});
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final broker = ref.watch(brokerProvider);
    return Material(
      color: DT.surfaceHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const Key('broker_pick'),
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          final picked = await _pick(context, ref.read(feeRulesProvider).shares.brokers, broker);
          if (picked == null) return;
          await ref.read(brokerProvider.notifier).set(picked);
          onChanged?.call();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(children: [
            Icon(Iconsax.building_4_copy, size: 18, color: DT.text2),
            const SizedBox(width: 10),
            Expanded(
              child: Text(broker == null ? 'Pick your broker' : (broker.isEmpty ? 'No broker' : broker),
                  style: DT.input.copyWith(color: broker == null ? DT.text3 : DT.text), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Icon(Iconsax.arrow_down_1_copy, size: 18, color: DT.text3),
          ]),
        ),
      ),
    );
  }

  static Future<String?> _pick(BuildContext context, List<String> brokers, String? current) => showDSheet<String>(
        context,
        ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 16, 16, 16), children: [
          Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 4), child: Text('Which broker do you use?', style: DT.heading)),
          Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text('Dalafin remembers it and fills in the usual fees.', style: DT.caption)),
          GroupCard(children: [
            for (final (value, label, key) in [
              for (final b in brokers) (b, b, b),
              ('Another broker', 'Another broker', 'other'),
              ('', 'No broker', 'none'),
            ])
              GroupRow(
                key: Key('broker_$key'),
                icon: value.isEmpty ? Iconsax.slash_copy : Iconsax.building_4_copy,
                color: value == current ? DT.limeInk : DT.sky,
                title: label,
                trailing: value == current ? Icon(Iconsax.tick_circle_copy, size: 20, color: DT.limeInk) : const SizedBox.shrink(),
                onTap: () => Navigator.pop(context, value),
              ),
          ]),
        ]),
      );
}
