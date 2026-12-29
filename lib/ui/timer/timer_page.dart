import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../theme/palette.dart';
import 'session_panel.dart';
import 'subject_pane.dart';
import 'today_strip.dart';

class TimerPage extends StatefulWidget {
  const TimerPage({super.key});

  @override
  State<TimerPage> createState() => _TimerPageState();
}

class _TimerPageState extends State<TimerPage> {
  @override
  void initState() {
    super.initState();
    // The D-day line comes from the planner.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(context.read<PlannerController>().load());
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      if (width < 600) {
        return const SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(24, 24, 24, 16),
                child: SessionPanel(),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(24, 8, 24, 20),
                child: TodayStrip(),
              ),
              Divider(),
              SubjectPane(scrolls: false),
            ],
          ),
        );
      }
      final inset = (width * 0.04).clamp(28.0, 72.0);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: inset, vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SessionPanel(),
                      SizedBox(height: 40),
                      TodayStrip(),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const VerticalDivider(),
          SizedBox(
            width: (width * 0.32).clamp(240, 440),
            child: ColoredBox(
              color: context.palette.surface,
              child: const SubjectPane(scrolls: true),
            ),
          ),
        ],
      );
    },
  );
}
