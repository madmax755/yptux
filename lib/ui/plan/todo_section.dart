import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/controllers.dart';
import '../clock.dart';
import '../theme/format.dart';
import '../theme/palette.dart';
import '../widgets/common.dart';

class TodoSection extends StatefulWidget {
  const TodoSection({super.key});

  @override
  State<TodoSection> createState() => _TodoSectionState();
}

class _TodoSectionState extends State<TodoSection> {
  final _input = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    final title = _input.text.trim();
    if (title.isEmpty) return;
    unawaited(context.read<PlannerController>().addTodo(title));
    _input.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final planner = context.watch<PlannerController>();
    final day = planner.selectedDay;
    final today = context.today();
    final offset = daysBetween(today, day);
    final label = switch (offset) {
      0 => 'Today',
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      _ => formatDate(day),
    };
    final todos = planner.todos;
    final done = todos.where((t) => t.done).length;

    void shift(int by) => unawaited(
      planner.selectDay(DateTime(day.year, day.month, day.day + by)),
    );

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('To-do', style: context.text.titleSmall),
                ),
              ),
              if (offset != 0)
                TextButton(
                  onPressed: () => unawaited(planner.selectDay(today)),
                  child: const Text('Today'),
                ),
              IconButton(
                tooltip: 'Previous day',
                onPressed: () => shift(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 88),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: context.text.labelLarge,
                ),
              ),
              IconButton(
                tooltip: 'Next day',
                onPressed: () => shift(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _input,
            focusNode: _focus,
            onSubmitted: (_) => _add(),
            decoration: InputDecoration(
              hintText: 'Add a to-do and press Enter',
              suffixIcon: IconButton(
                tooltip: 'Add to-do',
                onPressed: _add,
                icon: const Icon(Icons.add),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (todos.isEmpty && planner.loading)
            const LoadingView('Loading to-dos')
          else if (todos.isEmpty)
            MessageView(
              title: planner.error == null
                  ? 'Nothing planned for this day'
                  : "To-dos aren't loaded",
            )
          else ...[
            for (final todo in todos) _TodoRow(todo),
            const SizedBox(height: 8),
            Text(
              '$done of ${todos.length} done',
              style: context.text.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _TodoRow extends StatelessWidget {
  const _TodoRow(this.todo);

  final Todo todo;

  @override
  Widget build(BuildContext context) {
    final planner = context.read<PlannerController>();
    final color = context.select<TimerController, int?>(
      (t) => t.subjects.where((s) => s.id == todo.subjectId).firstOrNull?.color,
    );
    return Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: Row(
              children: [
                Checkbox(
                  value: todo.done,
                  onChanged: (_) => unawaited(planner.toggleTodo(todo)),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      todo.title,
                      style: todo.done
                          ? context.text.bodyMedium!.copyWith(
                              color: context.palette.muted,
                              decoration: TextDecoration.lineThrough,
                            )
                          : context.text.bodyMedium,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (color != null) SubjectDot(color, size: 8),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Delete ${todo.title}',
          onPressed: () => unawaited(planner.removeTodo(todo)),
          icon: const Icon(Icons.close, size: 16),
        ),
      ],
    );
  }
}
