import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/wishlist_rules.dart';

WishlistItem item(int days, {String status = 'waiting'}) => WishlistItem(
    id: 'w', name: 'x', priceCents: 1000, cooldownDays: days, addedAt: DateTime(2026, 12, 1, 10), status: status);

void main() {
  test('cooldown_by_price', () {
    expect(cooldownDaysFor(5000), 14);
    expect(cooldownDaysFor(5001), 30);
    expect(cooldownDaysFor(15000), 30);
    expect(cooldownDaysFor(15001), 45);
    expect(pauseCooldownDays, 1);
  });

  test('waiting_becomes_ready_after_cooldown', () {
    expect(effectiveStatus(item(14), DateTime(2026, 12, 15, 9)), 'waiting');
    expect(effectiveStatus(item(14), DateTime(2026, 12, 15, 10)), 'ready');
    expect(effectiveStatus(item(1), DateTime(2026, 12, 2, 10)), 'ready', reason: '24h pause');
  });

  test('resolved_status_unchanged', () {
    expect(effectiveStatus(item(1, status: 'let_go'), DateTime(2027)), 'let_go');
    expect(effectiveStatus(item(1, status: 'purchased'), DateTime(2027)), 'purchased');
  });

  test('days_remaining_rounds_up', () {
    expect(daysRemaining(item(14), DateTime(2026, 12, 1, 10)), 14);
    expect(daysRemaining(item(14), DateTime(2026, 12, 14, 11)), 1);
    expect(daysRemaining(item(14), DateTime(2026, 12, 20)), 0);
  });
}
