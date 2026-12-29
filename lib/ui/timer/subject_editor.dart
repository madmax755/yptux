import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/color_picker.dart';
import '../widgets/common.dart';

/// Inline form for a new or existing subject. Enter saves, Escape cancels.
class SubjectEditor extends StatefulWidget {
  const SubjectEditor({
    super.key,
    required this.onSave,
    required this.onCancel,
    this.initialTitle = '',
    this.initialColor,
  });

  final void Function(String title, int color) onSave;
  final VoidCallback onCancel;
  final String initialTitle;
  final int? initialColor;

  @override
  State<SubjectEditor> createState() => _SubjectEditorState();
}

class _SubjectEditorState extends State<SubjectEditor> {
  late final _title = TextEditingController(text: widget.initialTitle);
  late int _color = widget.initialColor ?? subjectColors.first.$2;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isNotEmpty) widget.onSave(title, _color);
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): widget.onCancel,
    },
    child: Panel(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _title,
            autofocus: true,
            maxLength: 40,
            onSubmitted: (_) => _save(),
            decoration: const InputDecoration(
              labelText: 'Subject name',
              counterText: '',
            ),
          ),
          const SizedBox(height: 8),
          ColorPicker(
            value: _color,
            onChanged: (color) => setState(() => _color = color),
          ),
          const SizedBox(height: 8),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: widget.onCancel,
                child: const Text('Cancel'),
              ),
              FilledButton(onPressed: _save, child: const Text('Save')),
            ],
          ),
        ],
      ),
    ),
  );
}
