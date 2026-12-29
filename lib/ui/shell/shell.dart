import 'package:material_ui/material_ui.dart';

import '../groups/groups_page.dart';
import '../plan/plan_page.dart';
import '../settings/settings_page.dart';
import '../stats/stats_page.dart';
import '../timer/timer_page.dart';
import 'nav_rail.dart';
import 'pages.dart';
import 'status_strip.dart';

class Shell extends StatelessWidget {
  const Shell({
    super.key,
    required this.page,
    required this.onPage,
    required this.secretBackendLabel,
  });

  final AppPage page;
  final ValueChanged<AppPage> onPage;
  final String secretBackendLabel;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Row(
      children: [
        NavRail(page: page, onPage: onPage),
        const VerticalDivider(),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StatusStrip(onReview: () => onPage(AppPage.settings)),
              Expanded(
                child: FocusTraversalGroup(
                  child: switch (page) {
                    AppPage.timer => const TimerPage(),
                    AppPage.stats => const StatsPage(),
                    AppPage.groups => const GroupsPage(),
                    AppPage.plan => const PlanPage(),
                    AppPage.settings => SettingsPage(
                      secretBackendLabel: secretBackendLabel,
                    ),
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
