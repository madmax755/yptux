import 'package:material_ui/material_ui.dart';

import '../theme/palette.dart';

const _shortcuts = <(String, String)>[
  ('Space', 'Start, pause or resume'),
  ('S', 'Stop'),
  ('1 to 9', 'Start that subject'),
  ('Ctrl+1 to 5', 'Switch page'),
  ('Ctrl+M', 'Mini player'),
  ('Ctrl+,', 'Settings'),
  ('Ctrl+R', 'Refresh'),
  ('Ctrl+Q', 'Quit'),
  ('F1 or ?', 'This list'),
];

class ShortcutList extends StatelessWidget {
  const ShortcutList({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (keys, action) in _shortcuts)
        MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(child: Text(action)),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: context.palette.hairline),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(keys, style: context.text.labelMedium),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

Future<void> showShortcutsDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Keyboard shortcuts'),
    scrollable: true,
    content: const SizedBox(width: 340, child: ShortcutList()),
    actions: [
      TextButton(
        autofocus: true,
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  ),
);
