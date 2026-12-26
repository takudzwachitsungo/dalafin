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
          padding: pagePadding(),
          children: [
            PageHeader(
              title: 'Wishlist',
              trailing: RoundIconButton(
                key: const Key('add_wishlist'),
                icon: Iconsax.add_copy,
                tooltip: 'Put something on ice',
                onPressed: () => showFormSheet<void>(context, const _AddWishlistDialog()),
              ),
            ),
            const SizedBox(height: 16),
            HeroCard(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Row(children: [
                      Icon(Iconsax.cloud_snow_copy, size: 16),
                      SizedBox(width: 6),
                      Flexible(
                        child: Text('Saved by letting go',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    KeyedSubtree(
                      key: const Key('icebox_saved'),
                      child: MoneyText(savedCents,
                          style: DT.hero.copyWith(color: DT.onLime, fontSize: 46, letterSpacing: -1.4)),
                    ),
                    const SizedBox(height: 4),
                    Text('$lettingGo ${lettingGo == 1 ? 'thing' : 'things'} you decided you didn\'t need',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w500, color: DT.onLime.withValues(alpha: 0.7))),
                  ]),
                  Text('${active.length} cooling off',
                      key: const Key('icebox_waiting'),
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Wants cool off for 14–45 days depending on price. If you still want it when the timer ends, buy it guilt-free.',
              style: DT.caption.copyWith(fontSize: 13, height: 1.45),
            ),
            const SizedBox(height: 24),
            const SectionHeader('Cooling off'),
            if (active.isEmpty)
              DCard(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  IconTile(icon: Iconsax.cloud_snow_copy, color: DT.sky, size: 48),
                  const SizedBox(height: 14),
                  Text('Nothing on ice. Tap + to add something you want, and decide later.',
                      textAlign: TextAlign.center, style: DT.body.copyWith(color: DT.text2, height: 1.45)),
                ]),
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
              Text(item.name, style: DT.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Text(
                isReady ? 'Ready to buy' : '$remaining ${remaining == 1 ? 'day' : 'days'} left to cool off',
                style: DT.caption.copyWith(color: accent, fontWeight: FontWeight.w600),
              ),
            ]),
          ),
          const SizedBox(width: 10),
          Text(formatCents(item.priceCents), style: DT.bodyStrong.copyWith(fontSize: 15)),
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
    return FormSheet(
      title: 'Put it on ice',
      icon: Iconsax.cloud_snow_copy,
      iconColor: DT.sky,
      submitLabel: 'Put on ice',
      submitKey: const Key('wl_save'),
      onSubmit: valid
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
      children: [
        DTextField(
            key: const Key('wl_name'),
            controller: _name,
            label: 'What is it?',
            hint: 'Shoes, headphones…',
            onChanged: (_) => setState(() {})),
        DTextField(
          key: const Key('wl_price'),
          controller: _price,
          label: 'Price',
          hint: '0.00',
          prefix: r'$ ',
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        Row(children: [
          Icon(Iconsax.timer_1_copy, size: 16, color: DT.sky),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
                price > 0
                    ? 'Cooldown: ${cooldownDaysFor(price)} days before you can buy it'
                    : 'The pricier it is, the longer it waits.',
                style: DT.caption.copyWith(color: price > 0 ? DT.sky : DT.text2)),
          ),
        ]),
      ],
    );
  }
}
