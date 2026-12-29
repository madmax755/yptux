import 'package:material_ui/material_ui.dart';

enum AppPage {
  timer('Timer', Icons.timer_outlined),
  stats('Stats', Icons.bar_chart),
  groups('Groups', Icons.group_outlined),
  plan('Plan', Icons.event_note_outlined),
  settings('Settings', Icons.settings_outlined);

  const AppPage(this.label, this.icon);

  final String label;
  final IconData icon;
}
