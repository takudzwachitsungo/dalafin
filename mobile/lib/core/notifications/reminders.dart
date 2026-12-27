import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Notification ids for the repeating reminders.
const dailyReminderId = 1;
const reflectionReminderId = 2;

/// Repeating daily notifications (the spend reminder, the nightly reflection).
abstract class ReminderScheduler {
  Future<void> scheduleDaily(int id, int hour, int minute, {required String title, required String body});

  /// A one-off reminder at [at] (local time). Past times are skipped.
  Future<void> scheduleOnce(int id, DateTime at, {required String title, required String body});
  Future<void> cancel(int id);
}

/// Real reminders through flutter_local_notifications.
///
/// The phone's time zone name isn't known without another package, so the time
/// is turned into an instant and repeated daily in UTC. That keeps the same
/// local time wherever clocks don't change for summer time (as in Zimbabwe).
class LocalReminderScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> _init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    ));
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    _ready = true;
  }

  @override
  Future<void> scheduleDaily(int id, int hour, int minute, {required String title, required String body}) async {
    await _init();
    final now = DateTime.now();
    var at = DateTime(now.year, now.month, now.day, hour, minute);
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(at, tz.UTC),
      const NotificationDetails(
        android: AndroidNotificationDetails('dura_daily', 'Daily reminders',
            channelDescription: 'Your daily reminder and nightly reflection'),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  @override
  Future<void> scheduleOnce(int id, DateTime at, {required String title, required String body}) async {
    if (!at.isAfter(DateTime.now())) return;
    await _init();
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(at, tz.UTC),
      const NotificationDetails(
        android: AndroidNotificationDetails('dura_due', 'Due dates',
            channelDescription: 'Payments coming up, like your round contribution'),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  @override
  Future<void> cancel(int id) async {
    await _init();
    await _plugin.cancel(id);
  }
}

final reminderSchedulerProvider = Provider<ReminderScheduler>((ref) => LocalReminderScheduler());
