import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'settings.dart';

/// The clinic time zone: all times are stored as UTC (`timestamptz`) and
/// displayed/calculated in Asia/Baghdad through this file only.
const String clinicTimeZone = 'Asia/Baghdad';

bool _timezoneInitialized = false;

/// Initializes the timezone database once and pins the local location to
/// Asia/Baghdad. Safe to call multiple times.
void initializeClinicTimezone() {
  if (_timezoneInitialized) return;
  tzdata.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation(clinicTimeZone));
  _timezoneInitialized = true;
}

/// The Asia/Baghdad location (initializes on first use).
tz.Location get baghdadLocation {
  initializeClinicTimezone();
  return tz.getLocation(clinicTimeZone);
}

/// Converts an incoming instant (UTC from Supabase) to Baghdad wall time.
tz.TZDateTime toBaghdad(DateTime instant) {
  initializeClinicTimezone();
  return tz.TZDateTime.from(instant.toUtc(), baghdadLocation);
}

/// Current instant as Baghdad wall time.
tz.TZDateTime nowInBaghdad() {
  initializeClinicTimezone();
  return tz.TZDateTime.now(baghdadLocation);
}

/// Today's calendar date (y/m/d) in Baghdad for [instant] (defaults to now).
DateTime todayInBaghdad([DateTime? instant]) {
  final b = toBaghdad(instant ?? DateTime.now().toUtc());
  return DateTime(b.year, b.month, b.day);
}

/// 00:00 Baghdad of the day containing [instant], returned as UTC.
DateTime startOfDayUtc(DateTime instant) {
  final b = toBaghdad(instant);
  return _asUtc(tz.TZDateTime(baghdadLocation, b.year, b.month, b.day));
}

/// 00:00 of the next Baghdad day (exclusive end of [instant]'s day), UTC.
DateTime endOfDayUtc(DateTime instant) {
  final b = toBaghdad(instant);
  final next = DateTime.utc(b.year, b.month, b.day + 1);
  return _asUtc(tz.TZDateTime(baghdadLocation, next.year, next.month, next.day));
}

/// Sunday 00:00 Baghdad of the week containing [instant] (weeks start on
/// Sunday), returned as UTC.
DateTime startOfWeekUtc(DateTime instant) {
  final b = toBaghdad(instant);
  // DateTime.weekday: Monday=1 .. Sunday=7 -> Sunday must give 0.
  final date = DateTime.utc(b.year, b.month, b.day - (b.weekday % 7));
  return _asUtc(tz.TZDateTime(baghdadLocation, date.year, date.month, date.day));
}

/// First day 00:00 Baghdad of the month containing [instant], as UTC.
DateTime startOfMonthUtc(DateTime instant) {
  final b = toBaghdad(instant);
  return _asUtc(tz.TZDateTime(baghdadLocation, b.year, b.month, 1));
}

/// January 1st 00:00 Baghdad of the year containing [instant], as UTC.
DateTime startOfYearUtc(DateTime instant) {
  final b = toBaghdad(instant);
  return _asUtc(tz.TZDateTime(baghdadLocation, b.year, 1, 1));
}

/// `dd/MM/yyyy` with western digits (never an Arabic-Indic digit).
String formatDate(DateTime instant) {
  final b = toBaghdad(instant);
  return '${_p2(b.day)}/${_p2(b.month)}/${b.year}';
}

/// 12-hour clock with Arabic ص/م and western digits, e.g. `09:05 ص`.
String formatTime12(DateTime instant) {
  final b = toBaghdad(instant);
  return formatClock(b.hour, b.minute);
}

/// 12-hour clock from raw [hour] (0-23) and [minute], western digits.
/// Arabic uses ص/م; English uses AM/PM.
String formatClock(int hour, int minute) {
  var h = hour % 12;
  if (h == 0) h = 12;
  final suffix = hour < 12 ? tr('ص', 'AM') : tr('م', 'PM');
  return '${_p2(h)}:${_p2(minute)} $suffix';
}

/// `dd/MM/yyyy - hh:mm ص` in one string.
String formatDateTime(DateTime instant) =>
    '${formatDate(instant)} - ${formatTime12(instant)}';

String _p2(int n) => n.toString().padLeft(2, '0');

/// A TZDateTime is an instant; expose it as a plain UTC [DateTime] so it can
/// be passed straight to Supabase queries (`.toIso8601String()`).
DateTime _asUtc(tz.TZDateTime t) =>
    DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch, isUtc: true);
