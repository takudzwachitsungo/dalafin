import 'models.dart';

/// Cooldown created by the Emergency Pause "Wait 24h" option.
const int pauseCooldownDays = 1;

/// Icebox cooldown scaled by price (Design Decision 10).
int cooldownDaysFor(int priceCents) {
  if (priceCents <= 5000) return 14;
  if (priceCents <= 15000) return 30;
  return 45;
}

DateTime readyAt(WishlistItem item) => item.addedAt.add(Duration(days: item.cooldownDays));

/// `ready` is computed: a waiting item whose cooldown has passed.
String effectiveStatus(WishlistItem item, DateTime now) {
  if (item.status != 'waiting') return item.status;
  return now.isBefore(readyAt(item)) ? 'waiting' : 'ready';
}

/// Whole days until ready, rounded up; 0 once ready.
int daysRemaining(WishlistItem item, DateTime now) {
  final left = readyAt(item).difference(now);
  if (left <= Duration.zero) return 0;
  return (left.inMinutes + Duration.minutesPerDay - 1) ~/ Duration.minutesPerDay;
}
