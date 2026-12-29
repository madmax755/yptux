import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../clock.dart';
import '../theme/format.dart';
import '../widgets/color_picker.dart';

Future<void> showDDayDialog(BuildContext context) {
  final planner = context.read<PlannerController>();
  final today = context.today();
  return showDialog<void>(
    context: context,
    builder: (context) => _DDayDialog(planner: planner, today: today),
  );
}

class _DDayDialog extends StatefulWidget {
  const _DDayDialog({required this.planner, required this.today});

  final PlannerController planner;
  final DateTime today;

  @override
  State<_DDayDialog> createState() => _DDayDialogState();
}

class _DDayDialogState extends State<_DDayDialog> {
  final _title = TextEditingController();
  late DateTime _date = widget.today;
  int _color = subjectColors.first.$2;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    unawaited(widget.planner.addDDay(title, _date, _color));
    Navigator.pop(context);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      currentDate: widget.today,
      firstDate: DateTime(widget.today.year - 5),
      lastDate: DateTime(widget.today.year + 10, 12, 31),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New D-day'),
    scrollable: true,
    content: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _title,
            autofocus: true,
            maxLength: 40,
            onSubmitted: (_) => _save(),
            decoration: const InputDecoration(
              labelText: 'Title',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today, size: 16),
            label: Text('${formatDate(_date)} ${_date.year}'),
          ),
          const SizedBox(height: 12),
          ColorPicker(
            value: _color,
            onChanged: (color) => setState(() => _color = color),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Add')),
    ],
  );
}
