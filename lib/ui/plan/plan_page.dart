import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/controllers.dart';
import '../widgets/common.dart';
import 'dday_section.dart';
import 'todo_section.dart';

class PlanPage extends StatefulWidget {
  const PlanPage({super.key});

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _load() {
    if (mounted) unawaited(context.read<PlannerController>().load());
  }

  @override
  Widget build(BuildContext context) {
    final error = context.select<PlannerController, String?>((p) => p.error);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PageHeader('Plan'),
                  if (error != null) ErrorBanner(error, onRetry: _load),
                  if (wide)
                    const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: TodoSection()),
                        SizedBox(width: 16),
                        SizedBox(width: 320, child: DDaySection()),
                      ],
                    )
                  else ...const [
                    TodoSection(),
                    SizedBox(height: 16),
                    DDaySection(),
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
