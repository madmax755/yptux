import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Rebuilds only when [select] yields a different value, whether that comes
/// from the controller notifying or from time passing. Ticking displays use
/// this so nothing around them rebuilds every second.
class Live<C extends ChangeNotifier, T> extends StatefulWidget {
  const Live({super.key, required this.select, required this.builder});

  final T Function(C controller) select;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<Live<C, T>> createState() => _LiveState<C, T>();
}

class _LiveState<C extends ChangeNotifier, T> extends State<Live<C, T>> {
  late final Timer _timer;
  T? _shown;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (widget.select(context.read<C>()) != _shown) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = context.select<C, T>(widget.select);
    _shown = value;
    return widget.builder(context, value);
  }
}

/// Rebuilds [builder] once a second, for durations computed from an instant.
class EverySecond extends StatefulWidget {
  const EverySecond({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  State<EverySecond> createState() => _EverySecondState();
}

class _EverySecondState extends State<EverySecond> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
