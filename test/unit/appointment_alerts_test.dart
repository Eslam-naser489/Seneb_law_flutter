import 'package:flutter_test/flutter_test.dart';
import 'package:seneb_law/core/notifications/app_reminders.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  test(
    'Cairo appointments retain minutes and schedule only future offsets',
    () {
      tzdata.initializeTimeZones();
      final cairo = tz.getLocation('Africa/Cairo');
      final appointment = DateTime(2027, 1, 1, 0, 15);
      final now = tz.TZDateTime(cairo, 2026, 12, 29);
      final alerts = appointmentAlerts(now, [appointment], 'جلسة').toList();
      expect(alerts.map((a) => a.$1), [
        tz.TZDateTime(cairo, 2026, 12, 31, 0, 15),
        tz.TZDateTime(cairo, 2026, 12, 31, 23, 15),
        tz.TZDateTime(cairo, 2027, 1, 1, 0, 15),
      ]);
      expect(appointmentAlerts(alerts.first.$1, [appointment], 'جلسة'), [
        alerts[1],
        alerts.last,
      ]);
      expect(appointmentAlerts(alerts.last.$1, [appointment], 'جلسة'), isEmpty);
    },
  );

  test('five-minute hearings and cases get only the on-time alert', () {
    tzdata.initializeTimeZones();
    final cairo = tz.getLocation('Africa/Cairo');
    final now = tz.TZDateTime(cairo, 2026, 12, 12, 18, 41);
    final appointment = DateTime(2026, 12, 12, 18, 46);
    for (final kind in ['جلسة', 'قضية']) {
      expect(appointmentAlerts(now, [appointment], kind), [
        (now.add(const Duration(minutes: 5)), 'موعد $kind الآن.'),
      ]);
    }
  });
}
