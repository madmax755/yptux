import 'package:material_ui/material_ui.dart';

import '../../core/study_day.dart';
import '../../data/models.dart';
import '../theme/format.dart';
import '../theme/palette.dart';

/// A 24-hour strip of one study day, starting at the rollover hour.
class Timeline extends StatelessWidget {
  const Timeline({
    super.key,
    required this.date,
    required this.resetHour,
    required this.sessions,
    this.now,
    this.height = 28,
  });

  /// Local midnight of the study day.
  final DateTime date;
  final int resetHour;
  final List<StudySession> sessions;

  /// Draws a marker when it falls inside the day.
  final DateTime? now;
  final double height;

  @override
  Widget build(BuildContext context) {
    final start = StudyDay.startOf(StudyDay.format(date), resetHour: resetHour);
    final span = StudyDay.endOf(
      StudyDay.format(date),
      resetHour: resetHour,
    ).difference(start).inSeconds;
    double at(DateTime t) =>
        (t.difference(start).inSeconds / span).clamp(0.0, 1.0);
    final marker = now == null ? null : at(now!);

    return Semantics(
      label: sessions.isEmpty
          ? 'Timeline: no sessions'
          : 'Timeline: ${sessions.map(_describe).join(', ')}',
      child: Column(
        children: [
          SizedBox(
            height: height,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _GridPainter(
                          track: context.palette.faint,
                          line: context.palette.canvas,
                        ),
                      ),
                    ),
                    for (final s in sessions)
                      Positioned(
                        left: at(s.start) * width,
                        width: ((at(s.end) - at(s.start)) * width).clamp(
                          2,
                          width,
                        ),
                        top: 0,
                        bottom: 0,
                        child: Tooltip(
                          message: _describe(s),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: s.color == null
                                  ? context.palette.muted
                                  : Color(s.color!),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    if (marker != null && marker > 0 && marker < 1)
                      Positioned(
                        left: marker * width - 1,
                        width: 2,
                        top: -4,
                        bottom: -4,
                        child: ColoredBox(color: context.palette.accent),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 4),
          ExcludeSemantics(child: _Hours(resetHour: resetHour)),
        ],
      ),
    );
  }

  static String _describe(StudySession s) =>
      '${s.subject}, ${formatClock(s.start)} to ${formatClock(s.end)}, '
      '${formatShort(s.duration)}';
}

class _Hours extends StatelessWidget {
  const _Hours({required this.resetHour});

  final int resetHour;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final step = constraints.maxWidth < 480 ? 6 : 3;
      return Row(
        children: [
          for (var h = 0; h < 24; h += step)
            Expanded(
              child: Text(
                ((resetHour + h) % 24).toString().padLeft(2, '0'),
                style: context.text.labelSmall,
                maxLines: 1,
              ),
            ),
        ],
      );
    },
  );
}

class _GridPainter extends CustomPainter {
  const _GridPainter({required this.track, required this.line});

  final Color track;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3)),
      Paint()..color = track,
    );
    final paint = Paint()..color = line;
    for (var h = 3; h < 24; h += 3) {
      canvas.drawRect(
        Rect.fromLTWH(size.width * h / 24, 0, 1, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.track != track || old.line != line;
}
