import 'package:material_ui/material_ui.dart';

import '../theme/palette.dart';
import 'common.dart';

/// Colours offered for new subjects and D-days.
const subjectColors = <(String, int)>[
  ('Coral', 0xFFF0563A),
  ('Amber', 0xFFE8A13A),
  ('Olive', 0xFF9AAA3C),
  ('Green', 0xFF3FA66B),
  ('Teal', 0xFF2AA5A0),
  ('Blue', 0xFF3F8EDB),
  ('Indigo', 0xFF6672D9),
  ('Violet', 0xFF9B6BD3),
  ('Pink', 0xFFD9619A),
  ('Slate', 0xFF78879A),
];

class ColorPicker extends StatelessWidget {
  const ColorPicker({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 2,
    runSpacing: 2,
    children: [
      for (final (name, color) in subjectColors)
        Tooltip(
          message: name,
          child: Pressable(
            label: '$name colour',
            selected: color == value,
            onPressed: () => onChanged(color),
            child: Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              child: Container(
                width: 20,
                height: 20,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: color == value
                        ? context.palette.ink
                        : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(color),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
