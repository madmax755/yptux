/// YPT's day does not roll over at midnight but at [resetHour] (5 AM by
/// default) in the user's timezone.
abstract final class StudyDay {
  static const int defaultResetHour = 5;

  static String of(DateTime instant, {int resetHour = defaultResetHour}) =>
      format(dateOf(instant, resetHour: resetHour));

  /// Local midnight of the calendar date naming the study day of [instant].
  static DateTime dateOf(DateTime instant, {int resetHour = defaultResetHour}) {
    final t = instant.toLocal();
    // Calendar arithmetic rather than Duration keeps this right across DST.
    return DateTime(t.year, t.month, t.hour < resetHour ? t.day - 1 : t.day);
  }

  static DateTime startOf(String ymd, {int resetHour = defaultResetHour}) {
    final d = DateTime.parse(ymd);
    return DateTime(d.year, d.month, d.day, resetHour);
  }

  static DateTime endOf(String ymd, {int resetHour = defaultResetHour}) {
    final d = DateTime.parse(ymd);
    return DateTime(d.year, d.month, d.day + 1, resetHour);
  }

  static String format(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
