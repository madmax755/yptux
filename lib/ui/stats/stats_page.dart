import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../clock.dart';
import '../widgets/common.dart';
import 'day_panel.dart';
import 'heatmap.dart';
import 'ranking_panel.dart';
import 'week_math.dart';
import 'week_panel.dart';

class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _load() {
    if (mounted) unawaited(context.read<StatsController>().load());
  }

  @override
  Widget build(BuildContext context) {
    final stats = context.watch<StatsController>();
    final error = stats.error;
    if (stats.history.isEmpty) {
      if (stats.loading) return const LoadingView('Loading stats');
      return MessageView(
        title: error == null ? 'No study time yet' : "Couldn't load stats",
        detail: error ?? 'Your days will show up here once you start a timer.',
        actionLabel: error == null ? 'Refresh' : 'Retry',
        onAction: _load,
      );
    }

    final today = context.today();
    final resetHour = context.select<SettingsController, int>(
      (s) => s.value.dayResetHour,
    );
    final heatmap = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('Last 26 weeks', trailing: HeatLegend()),
          const SizedBox(height: 8),
          Center(
            child: Heatmap(
              history: stats.history,
              selected: stats.selectedDay,
              onSelect: (day) => unawaited(stats.selectDay(day)),
            ),
          ),
        ],
      ),
    );
    final week = WeekPanel(
      weeks: Weeks(stats.history, today),
      today: today,
      streak: stats.streak,
    );
    final day = DayPanel(
      date: stats.selectedDay,
      day: stats.day,
      loading: stats.loading,
      resetHour: resetHour,
    );
    final ranking = RankingPanel(
      period: stats.rankPeriod,
      entries: stats.ranking,
      rank: stats.categoryRank,
      category: context.select<AuthController, String>(
        (a) => a.profile?.category ?? '',
      ),
      loading: stats.loading,
      onPeriod: (p) => unawaited(stats.selectRankPeriod(p)),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 820;
        const gap = SizedBox(width: 16, height: 16);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PageHeader('Stats'),
                  if (error != null) ErrorBanner(error, onRetry: _load),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [heatmap, gap, day],
                          ),
                        ),
                        gap,
                        SizedBox(
                          width: 320,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [week, gap, ranking],
                          ),
                        ),
                      ],
                    )
                  else ...[
                    heatmap,
                    gap,
                    week,
                    gap,
                    day,
                    gap,
                    ranking,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
