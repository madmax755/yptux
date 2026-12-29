import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/study_day.dart';
import '../../state/controllers.dart';
import '../theme/format.dart';
import '../theme/palette.dart';

Color heatColor(Palette p, Duration total) {
  final minutes = total.inMinutes;
  if (minutes == 0) return p.faint;
  final strength = switch (minutes) {
    < 60 => 0.28,
    < 180 => 0.5,
    < 300 => 0.75,
    _ => 1.0,
  };
  return Color.lerp(p.faint, p.accent, strength)!;
}

/// Weeks as columns, Monday at the top. One tab stop: arrow keys move the
/// selected day.
class Heatmap extends StatefulWidget {
  const Heatmap({
    super.key,
    required this.history,
    required this.selected,
    required this.onSelect,
  });

  final List<DayTotal> history;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  State<Heatmap> createState() => _HeatmapState();
}

class _HeatmapState extends State<Heatmap> {
  static const _gap = 3.0;
  static const _labels = 30.0;
  static final _steps = {
    LogicalKeyboardKey.arrowUp: -1,
    LogicalKeyboardKey.arrowDown: 1,
    LogicalKeyboardKey.arrowLeft: -7,
    LogicalKeyboardKey.arrowRight: 7,
  };

  bool _focused = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final step = _steps[event.logicalKey];
    if (step == null || event is KeyUpEvent) return KeyEventResult.ignored;
    final s = widget.selected;
    final next = DateTime(s.year, s.month, s.day + step);
    final first = DateTime.parse(widget.history.first.date);
    final last = DateTime.parse(widget.history.last.date);
    if (!next.isBefore(first) && !next.isAfter(last)) widget.onSelect(next);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.history;
    final first = DateTime.parse(history.first.date);
    final lead = first.weekday - 1;
    final weeks = ((lead + history.length) / 7).ceil();
    final selected = StudyDay.format(widget.selected);
    final total =
        history.where((d) => d.date == selected).firstOrNull?.total ??
        Duration.zero;

    return Semantics(
      label:
          'Study heatmap. Selected ${formatDate(widget.selected)}, '
          '${formatSpoken(total)}. Use the arrow keys to move.',
      child: Focus(
        onKeyEvent: _onKey,
        onFocusChange: (value) => setState(() => _focused = value),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: _focused
                ? Border.all(color: context.palette.ink, width: 2)
                : null,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cell = ((constraints.maxWidth - _labels) / weeks - _gap)
                  .clamp(6.0, 20.0)
                  .floorToDouble();
              final pitch = cell + _gap;
              return SizedBox(
                width: _labels + weeks * pitch,
                height: 20 + 7 * pitch,
                child: Stack(
                  children: [
                    for (final row in const [0, 2, 4])
                      Positioned(
                        left: 0,
                        top: 20 + row * pitch + cell / 2 - 8,
                        child: _label(context, weekdayName(row + 1)),
                      ),
                    ..._months(context, first, lead, weeks, pitch),
                    for (var i = 0; i < history.length; i++)
                      Positioned(
                        left: _labels + (i + lead) ~/ 7 * pitch,
                        top: 20 + (i + lead) % 7 * pitch,
                        width: pitch,
                        height: pitch,
                        child: _Cell(
                          day: history[i],
                          size: cell,
                          selected: history[i].date == selected,
                          onSelect: widget.onSelect,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) => ExcludeSemantics(
    child: Text(
      text,
      textScaler: TextScaler.noScaling,
      style: context.text.labelSmall,
    ),
  );

  List<Widget> _months(
    BuildContext context,
    DateTime first,
    int lead,
    int weeks,
    double pitch,
  ) {
    final labels = <Widget>[];
    var nextFree = 0.0;
    int? month;
    for (var week = 0; week < weeks; week++) {
      final monday = DateTime(
        first.year,
        first.month,
        first.day - lead + week * 7,
      );
      if (monday.month == month) continue;
      // A partial first month only gets a label if there is room before the
      // next one.
      final partial = month == null && monday.day > 14;
      month = monday.month;
      final x = max(_labels + week * pitch, nextFree);
      if (partial) continue;
      nextFree = x + 28;
      labels.add(
        Positioned(
          left: x,
          top: 0,
          child: _label(context, monthName(monday.month)),
        ),
      );
    }
    return labels;
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.day,
    required this.size,
    required this.selected,
    required this.onSelect,
  });

  final DayTotal day;
  final double size;
  final bool selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.parse(day.date);
    return Tooltip(
      message: '${formatDate(date)}  ${formatShort(day.total)}',
      waitDuration: Duration.zero,
      excludeFromSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: ValueKey('heat-${day.date}'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Focus.of(context).requestFocus();
            onSelect(date);
          },
          child: Align(
            alignment: Alignment.topLeft,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: heatColor(context.palette, day.total),
                borderRadius: BorderRadius.circular(2),
                border: selected
                    ? Border.all(color: context.palette.ink, width: 2)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class HeatLegend extends StatelessWidget {
  const HeatLegend({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Less', style: context.text.labelSmall),
        for (final hours in const [0.0, 0.5, 2, 4, 6])
          Container(
            width: 10,
            height: 10,
            margin: const EdgeInsets.only(left: 3),
            decoration: BoxDecoration(
              color: heatColor(
                context.palette,
                Duration(minutes: (hours * 60).round()),
              ),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        const SizedBox(width: 6),
        Text('More', style: context.text.labelSmall),
      ],
    ),
  );
}
