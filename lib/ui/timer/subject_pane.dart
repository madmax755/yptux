import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/controllers.dart';
import '../widgets/common.dart';
import 'subject_editor.dart';
import 'subject_tile.dart';

/// Subject list with inline add, edit, archive and reorder.
class SubjectPane extends StatefulWidget {
  const SubjectPane({super.key, required this.scrolls});

  /// False when an outer scroll view does the scrolling.
  final bool scrolls;

  @override
  State<SubjectPane> createState() => _SubjectPaneState();
}

class _SubjectPaneState extends State<SubjectPane> {
  bool _adding = false;
  bool _showArchived = false;
  int? _editing;

  TimerController get _timer => context.read<TimerController>();

  void _closeEditor() => setState(() {
    _adding = false;
    _editing = null;
  });

  void _move(int from, int to) {
    final list = [..._timer.subjects];
    list.insert(to, list.removeAt(from));
    unawaited(_timer.reorder(list));
  }

  Widget _row(List<Subject> subjects, int index) {
    final subject = subjects[index];
    return Padding(
      key: ValueKey(subject.id),
      padding: const EdgeInsets.only(bottom: 2),
      child: _editing == subject.id
          ? SubjectEditor(
              initialTitle: subject.title,
              initialColor: subject.color,
              onCancel: _closeEditor,
              onSave: (title, color) {
                unawaited(
                  _timer.updateSubject(
                    subject.copyWith(title: title, color: color),
                  ),
                );
                _closeEditor();
              },
            )
          : SubjectTile(
              subject: subject,
              index: index,
              onEdit: () => setState(() {
                _adding = false;
                _editing = subject.id;
              }),
              onArchive: () =>
                  unawaited(_timer.setArchived(subject, archived: true)),
              onMoveUp: index == 0 ? null : () => _move(index, index - 1),
              onMoveDown: index == subjects.length - 1
                  ? null
                  : () => _move(index, index + 1),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subjects = context.select<TimerController, List<Subject>>(
      (t) => [...t.subjects],
    );
    final archived = context.select<TimerController, List<Subject>>(
      (t) => [...t.archivedSubjects],
    );
    final loading = context.select<TimerController, bool>((t) => t.loading);

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
      child: SectionHeader(
        'Subjects',
        trailing: IconButton(
          tooltip: 'Add subject',
          onPressed: () => setState(() {
            _adding = true;
            _editing = null;
          }),
          icon: const Icon(Icons.add),
        ),
      ),
    );
    final addEditor = _adding
        ? Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: SubjectEditor(
              onCancel: _closeEditor,
              onSave: (title, color) {
                unawaited(_timer.createSubject(title, color));
                _closeEditor();
              },
            ),
          )
        : null;

    final Widget? placeholder;
    if (subjects.isNotEmpty || _adding) {
      placeholder = null;
    } else if (loading) {
      placeholder = const LoadingView('Loading subjects');
    } else {
      placeholder = MessageView(
        title: 'No subjects yet',
        detail: 'Add what you are studying to start timing it.',
        actionLabel: 'Add subject',
        onAction: () => setState(() => _adding = true),
      );
    }

    final list = ReorderableListView.builder(
      shrinkWrap: !widget.scrolls,
      physics: widget.scrolls ? null : const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      buildDefaultDragHandles: false,
      itemCount: subjects.length,
      onReorderItem: _move,
      itemBuilder: (context, index) => _row(subjects, index),
      footer: archived.isEmpty ? null : _archived(archived),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        ?addEditor,
        ?placeholder,
        if (widget.scrolls) Expanded(child: list) else list,
      ],
    );
  }

  Widget _archived(List<Subject> archived) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          onPressed: () => setState(() => _showArchived = !_showArchived),
          icon: Icon(
            _showArchived ? Icons.expand_less : Icons.expand_more,
            size: 18,
          ),
          label: Text('Archived (${archived.length})'),
        ),
        if (_showArchived)
          for (final s in archived) ArchivedTile(subject: s),
      ],
    ),
  );
}
