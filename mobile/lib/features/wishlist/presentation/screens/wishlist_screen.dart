import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/constants/app_colors.dart';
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
    final active = all.where((i) => i.status == 'waiting').toList()
      ..sort((a, b) => readyAt(a).compareTo(readyAt(b)));
    final savedCents = all.where((i) => i.status == 'let_go').fold<int>(0, (s, i) => s + i.priceCents);

    return Scaffold(
      appBar: AppBar(title: const Text('Wishlist Icebox')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.infoIndigo.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.infoIndigo.withValues(alpha: 0.3)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.ac_unit, color: AppColors.infoIndigo, size: 24),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Impulse Icebox cools non-essentials for 14-45 days. If you still want it when the timer expires, buy it!',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text('Saved by letting go: ${formatCents(savedCents)}',
                style: const TextStyle(color: AppColors.safeGreen, fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 12),
            Expanded(
              child: active.isEmpty
                  ? const Center(
                      child: Text('Nothing on ice. Add things you want so you can decide later.',
                          textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary)),
                    )
                  : ListView(children: [for (final item in active) _ItemCard(item: item, now: now)]),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('add_wishlist'),
        onPressed: () => showDialog<void>(context: context, builder: (_) => const _AddWishlistDialog()),
        backgroundColor: AppColors.infoIndigo,
        child: const Icon(Icons.add, color: Colors.white),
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
    final accent = isReady ? AppColors.primaryEmerald : AppColors.warningAmber;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: accent.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
                child: Icon(isReady ? Icons.check_circle_outline : Icons.hourglass_top, color: accent),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textPrimary)),
                    const SizedBox(height: 4),
                    Text(
                      isReady ? 'Ready to buy!' : '$remaining ${remaining == 1 ? 'day' : 'days'} cooldown remaining',
                      style: TextStyle(color: accent, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              Text(formatCents(item.priceCents),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textPrimary)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                key: Key('letgo_${item.id}'),
                onPressed: () async {
                  await ref.read(wishlistRepositoryProvider).setStatus(item.id, 'let_go', ref.read(clockProvider)());
                  ref.read(dataVersionProvider.notifier).state++;
                },
                child: const Text('Let it go', style: TextStyle(color: AppColors.safeGreen, fontWeight: FontWeight.bold)),
              ),
              if (isReady) ...[
                const SizedBox(width: 8),
                ElevatedButton(
                  key: Key('buy_${item.id}'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => LogSpendScreen(
                        prefillName: item.name,
                        prefillCents: item.priceCents,
                        fromWishlistId: item.id,
                      ),
                    ),
                  ),
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.textPrimary),
                  child: const Text('Buy it', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            ],
          ),
        ],
      ),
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
      backgroundColor: AppColors.surface,
      title: const Text('Add to Wishlist Icebox', style: TextStyle(color: AppColors.textPrimary)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('wl_name'),
            controller: _name,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(hintText: 'Item name (e.g. Shoes)'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('wl_price'),
            controller: _price,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(hintText: r'Price ($)'),
          ),
          if (price > 0)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('Cooldown: ${cooldownDaysFor(price)} days',
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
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
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.infoIndigo),
          child: const Text('Put on Ice', style: TextStyle(color: Colors.white)),
        ),
      ],
    );
  }
}
