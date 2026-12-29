import 'package:material_ui/material_ui.dart';

import '../widgets/common.dart';
import 'account_groups.dart';
import 'preference_groups.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.secretBackendLabel});

  final String secretBackendLabel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final account = AccountGroups(secretBackendLabel: secretBackendLabel);
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 1040 : 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PageHeader('Settings'),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Expanded(child: PreferenceGroups()),
                      const SizedBox(width: 24),
                      Expanded(child: account),
                    ],
                  )
                else ...[
                  const PreferenceGroups(),
                  account,
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
