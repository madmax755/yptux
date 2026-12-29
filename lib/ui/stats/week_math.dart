import '../../core/study_day.dart';
import '../../state/controllers.dart';

/// Totals for Monday to Sunday of this week and the one before it.
class Weeks {
  Weeks(List<DayTotal> history, DateTime today) {
    final byDate = {for (final d in history) d.date: d.total};
    Duration on(int offset) =>
        byDate[StudyDay.format(
          DateTime(today.year, today.month, today.day + offset),
        )] ??
        Duration.zero;
    final monday = 1 - today.weekday;
    current = [for (var i = 0; i < 7; i++) on(monday + i)];
    previous = [for (var i = 0; i < 7; i++) on(monday - 7 + i)];
  }

  late final List<Duration> current;
  late final List<Duration> previous;

  static Duration sum(Iterable<Duration> days) =>
      days.fold(Duration.zero, (a, b) => a + b);
}
