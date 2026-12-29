/// Text formatting for durations and dates. 24h clock throughout.
library;

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _two(int n) => n.toString().padLeft(2, '0');

/// `1h 24m`, for lists and totals. Some time is never shown as none.
String formatShort(Duration d) {
  final minutes = d.inMinutes;
  if (minutes == 0 && d > Duration.zero) return '<1m';
  if (minutes < 60) return '${minutes}m';
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60}h' : '${minutes ~/ 60}h ${rest}m';
}

/// `1:24:07`, for live timers.
String formatTimer(Duration d) =>
    '${d.inHours}:${_two(d.inMinutes % 60)}:${_two(d.inSeconds % 60)}';

/// `18:22`, for countdowns under an hour or more.
String formatCountdown(Duration d) =>
    '${_two(d.inMinutes)}:${_two(d.inSeconds % 60)}';

/// Spoken form for screen readers.
String formatSpoken(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  return [
    if (h > 0) '$h ${h == 1 ? 'hour' : 'hours'}',
    '$m ${m == 1 ? 'minute' : 'minutes'}',
  ].join(' ');
}

String formatClock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// `18 Mar`.
String formatDay(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// `Wed 18 Mar`.
String formatDate(DateTime d) => '${_weekdays[d.weekday - 1]} ${formatDay(d)}';

String monthName(int month) => _months[month - 1];
String weekdayName(int weekday) => _weekdays[weekday - 1];

/// Whole calendar days from [from] to [to], unaffected by DST.
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// `D-12`, `D-Day`, `D+3`.
String formatDDay(DateTime today, DateTime target) {
  final days = daysBetween(today, target);
  if (days == 0) return 'D-Day';
  return days > 0 ? 'D-$days' : 'D+${-days}';
}
