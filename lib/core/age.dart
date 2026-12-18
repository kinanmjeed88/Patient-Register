import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';

/// Formats the age from [dateOfBirth] until [today] (a Baghdad calendar
/// date), spec section 3:
///
/// - no date of birth -> [notRegistered]
/// - under 1 month  -> days
/// - under 1 year   -> months
/// - otherwise      -> years
///
/// Arabic plural forms: 1 -> singular, 2 -> dual, 3..10 -> plural,
/// 11+ -> singular accusative (سنة / شهراً / يوماً).
///
/// [today] defaults to today in Baghdad; it exists for deterministic tests.
String formatAge(DateTime? dateOfBirth, {DateTime? today}) {
  if (dateOfBirth == null) return notRegistered;

  final ref = today ?? todayInBaghdad();
  var years = ref.year - dateOfBirth.year;
  var months = ref.month - dateOfBirth.month;
  var days = ref.day - dateOfBirth.day;

  if (days < 0) {
    months -= 1;
    // Day 0 of the reference month is the last day of the previous month.
    days += DateTime(ref.year, ref.month, 0).day;
  }
  if (months < 0) {
    years -= 1;
    months += 12;
  }

  if (years > 0) {
    return _count(years, 'سنة', 'سنتان', 'سنوات', 'سنة');
  }
  if (months > 0) {
    return _count(months, 'شهر', 'شهران', 'أشهر', 'شهراً');
  }
  return _count(days, 'يوم', 'يومان', 'أيام', 'يوماً');
}

String _count(int n, String one, String two, String few, String many) {
  if (n <= 1) return one;
  if (n == 2) return two;
  if (n <= 10) return '$n $few';
  return '$n $many';
}
