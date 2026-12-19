import 'package:clinic_app/core/settings.dart';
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
    return _count(years, 'سنة', 'سنتان', 'سنوات', 'سنة', 'year', 'years');
  }
  if (months > 0) {
    return _count(months, 'شهر', 'شهران', 'أشهر', 'شهراً', 'month', 'months');
  }
  return _count(days, 'يوم', 'يومان', 'أيام', 'يوماً', 'day', 'days');
}

String _count(
  int n,
  String one,
  String two,
  String few,
  String many,
  String enOne,
  String enMany,
) {
  if (AppSettings.localeCode == 'en') {
    return '$n ${n == 1 ? enOne : enMany}';
  }
  if (n <= 1) return one;
  if (n == 2) return two;
  if (n <= 10) return '$n $few';
  return '$n $many';
}

/// Full years between [dateOfBirth] and [today] (Baghdad calendar date),
/// used to prefill the age input on the patient form. `null` when there is
/// no date of birth.
int? yearsBetween(DateTime? dateOfBirth, {DateTime? today}) {
  if (dateOfBirth == null) return null;
  final ref = today ?? todayInBaghdad();
  var years = ref.year - dateOfBirth.year;
  if (ref.month < dateOfBirth.month ||
      (ref.month == dateOfBirth.month && ref.day < dateOfBirth.day)) {
    years -= 1;
  }
  return years < 0 ? 0 : years;
}

/// Converts an age in whole years to the approximate date of birth stored in
/// the database: January 1 of the birth year (app convention — the form
/// enters age, never a birth date; displaying age is always exact).
DateTime dateOfBirthFromAge(int age, {DateTime? today}) {
  final ref = today ?? todayInBaghdad();
  return DateTime.utc(ref.year - age, 1, 1);
}
