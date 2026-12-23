import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/ui/kit.dart';
import '../../../../core/money/money.dart';
import '../../../../core/providers.dart';
import '../../../../domain/models.dart';
import '../../../../domain/wishlist_rules.dart';
import '../../../log_spend/presentation/screens/log_spend_screen.dart';

class WishlistScreen extends ConsumerWidget {
  const WishlistScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final all = ref.watch(wishlistProvider).valueOrNull ?? const <WishlistItem>[];
    final active = all.where((i) => i.status == 'waiting').toList()..sort((a, b) => readyAt(a).compareTo(readyAt(b)));
    final savedCents = all.where((i) => i.status == 'let_go').fold<int>(0, (s, i) => s + i.priceCents);
    final lettingGo = all.where((i) => i.status == 'let_go').length;

    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Row(children: [
              if (Navigator.of(context).canPop()) ...[
                RoundIconButton(icon: Iconsax.arrow_left_copy, tooltip: 'Back', onPressed: () => Navigator.of(context).maybePop()),
                const SizedBox(width: 12),
              ],
              Expanded(child: Text('Wishlist', style: DT.title)),
              RoundIconButton(
                key: const Key('add_wishlist'),
                icon: Iconsax.add_copy,
                tooltip: 'Put something on ice',
                onPressed: () => showDialog<void>(context: context, builder: (_) => const _AddWishlistDialog()),
              ),
            ]),
            const SizedBox(height: 20),
            HeroCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Iconsax.cloud_snow_copy, size: 16),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text('Saved by letting go',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                  ),
                ]),
                const SizedBox(height: 6),
                KeyedSubtree(
                  key: const Key('icebox_saved'),
                  child: MoneyText(savedCents, style: DT.hero.copyWith(color: DT.onLime)),
                ),
                const SizedBox(height: 6),
                Text('$lettingGo ${lettingGo == 1 ? 'thing' : 'things'} you decided you didn\'t need',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
              ]),
            ),
            const SizedBox(height: 14),
            Text(
              'Wants cool off for 14–45 days depending on price. If you still want it when the timer ends, buy it guilt-free.',
              style: TextStyle(color: DT.text2, fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 20),
            if (active.isEmpty)
              DCard(
                padding: EdgeInsets.all(24),
                child: Text('Nothing on ice. Add things you want so you can decide later.',
                    textAlign: TextAlign.center, style: TextStyle(color: DT.text2)),
              )
            else
              for (final item in active) ...[_ItemCard(item: item, now: now), const SizedBox(height: 10)],
          ],
        ),
      ),
    );
  }
}

class _ItemCard extends ConsumerWidget {
  const _ItemCard({required this.item, required this.now});
  final WishlistItem item;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isReady = effectiveStatus(item, now) == 'ready';
    final remaining = daysRemaining(item, now);
    final total = item.cooldownDays <= 0 ? 1 : item.cooldownDays;
    final progress = isReady ? 1.0 : ((total - remaining) / total).clamp(0.0, 1.0);
    final accent = isReady ? DT.limeInk : DT.sky;

    return DCard(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        Row(children: [
          SizedBox(
            width: 46,
            height: 46,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 3.5,
                  strokeCap: StrokeCap.round,
                  backgroundColor: DT.surfaceHigh,
                  valueColor: AlwaysStoppedAnimation(accent),
                ),
              ),
              Icon(isReady ? Iconsax.tick_circle_copy : Iconsax.cloud_snow_copy, color: accent, size: 20),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.name, style: DT.label.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Text(
                isReady ? 'Ready to buy!' : '$remaining ${remaining == 1 ? 'day' : 'days'} cooldown remaining',
                style: TextStyle(color: accent, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ]),
          ),
          const SizedBox(width: 10),
          Text(formatCents(item.priceCents), style: DT.bodyStrong.copyWith(fontSize: 16)),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: GhostButton(
              buttonKey: Key('letgo_${item.id}'),
              label: 'Let it go',
              icon: Iconsax.happyemoji_copy,
              color: DT.limeInk,
              onPressed: () async {
                await ref.read(wishlistRepositoryProvider).setStatus(item.id, 'let_go', ref.read(clockProvider)());
                ref.read(dataVersionProvider.notifier).state++;
              },
            ),
          ),
          if (isReady) ...[
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 50,
                child: PrimaryButton(
                  buttonKey: Key('buy_${item.id}'),
                  label: 'Buy it',
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => LogSpendScreen(prefillName: item.name, prefillCents: item.priceCents, fromWishlistId: item.id),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ]),
      ]),
    );
  }
}

class _AddWishlistDialog extends ConsumerStatefulWidget {
  const _AddWishlistDialog();

  @override
  ConsumerState<_AddWishlistDialog> createState() => _AddWishlistDialogState();
}

class _AddWishlistDialogState extends ConsumerState<_AddWishlistDialog> {
  final _name = TextEditingController();
  final _price = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final price = parseToCents(_price.text.trim()) ?? 0;
    final valid = _name.text.trim().isNotEmpty && price > 0;
    return AlertDialog(
      title: Text('Put it on ice', style: TextStyle(color: DT.text, fontWeight: FontWeight.w700)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DTextField(key: const Key('wl_name'), controller: _name, label: 'What is it?', hint: 'Shoes, headphones…',
              onChanged: (_) => setState(() {})),
          const SizedBox(height: 12),
          DTextField(
            key: const Key('wl_price'),
            controller: _price,
            label: 'Price',
            prefix: r'$ ',
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          if (price > 0)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('Cooldown: ${cooldownDaysFor(price)} days',
                  style: DT.caption.copyWith(color: DT.sky)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text('Cancel', style: TextStyle(color: DT.text2))),
        ElevatedButton(
          onPressed: valid
              ? () async {
                  await ref.read(wishlistRepositoryProvider).add(WishlistItem(
                        id: const Uuid().v4(),
                        name: _name.text.trim(),
                        priceCents: price,
                        cooldownDays: cooldownDaysFor(price),
                        addedAt: ref.read(clockProvider)(),
                      ));
                  ref.read(dataVersionProvider.notifier).state++;
                  if (context.mounted) Navigator.pop(context);
                }
              : null,
          style: ElevatedButton.styleFrom(backgroundColor: DT.lime, foregroundColor: DT.onLime, shape: const StadiumBorder()),
          child: const Text('Put on Ice', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}
