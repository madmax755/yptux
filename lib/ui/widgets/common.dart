import 'package:material_ui/material_ui.dart';

import '../theme/palette.dart';

/// Small coloured square carrying a subject's colour.
class SubjectDot extends StatelessWidget {
  const SubjectDot(this.color, {super.key, this.size = 10});

  /// ARGB, or null for an unknown subject.
  final int? color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color == null ? context.palette.muted : Color(color!),
      borderRadius: BorderRadius.circular(size / 3),
    ),
  );
}

/// Title of a block of content, with an optional trailing control.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 32),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: context.text.titleSmall),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Page heading shared by every page except the timer.
class PageHeader extends StatelessWidget {
  const PageHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: context.text.headlineSmall),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Hairline-bordered block.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: context.palette.hairline),
      borderRadius: context.palette.radius,
    ),
    child: Padding(padding: padding, child: child),
  );
}

class LoadingView extends StatelessWidget {
  const LoadingView(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Semantics(
        label: label,
        child: const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    ),
  );
}

/// Empty and error states: one line of what, one of why, one action.
class MessageView extends StatelessWidget {
  const MessageView({
    super.key,
    required this.title,
    this.detail,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? detail;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: context.text.titleSmall,
              textAlign: TextAlign.center,
            ),
            if (detail != null) ...[
              const SizedBox(height: 4),
              Text(
                detail!,
                style: context.text.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
            if (actionLabel != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Inline error above content that is still usable.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner(this.message, {super.key, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Panel(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: context.palette.danger),
          const SizedBox(width: 8),
          Expanded(child: Text(message)),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

/// Asks before doing something that cannot be undone.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Text(message),
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              action,
              style: TextStyle(color: context.palette.danger),
            ),
          ),
        ],
      ),
    ) ??
    false;

/// Keyboard and pointer target with a visible focus ring.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onPressed,
    required this.child,
    this.label,
    this.selected = false,
    this.borderRadius,
  });

  final VoidCallback? onPressed;
  final Widget child;

  /// Replaces the child's own semantics when given.
  final String? label;
  final bool selected;

  /// Defaults to the theme's corners.
  final BorderRadius? borderRadius;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: widget.onPressed != null,
    selected: widget.selected,
    label: widget.label,
    excludeSemantics: widget.label != null,
    onTap: widget.label == null ? null : widget.onPressed,
    child: Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius ?? context.palette.radius,
          border: _focused
              ? Border.all(color: context.palette.ink, width: 2)
              : null,
        ),
        child: InkWell(
          borderRadius: widget.borderRadius ?? context.palette.radius,
          onTap: widget.onPressed,
          onFocusChange: (value) => setState(
            () => _focused =
                value &&
                FocusManager.instance.highlightMode ==
                    FocusHighlightMode.traditional,
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

/// A horizontal proportion bar.
class Bar extends StatelessWidget {
  const Bar({
    super.key,
    required this.fraction,
    required this.color,
    this.height = 6,
  });

  final double fraction;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height / 2),
    child: Container(
      height: height,
      color: context.palette.faint,
      alignment: Alignment.centerLeft,
      child: AnimatedFractionallySizedBox(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        widthFactor: fraction.clamp(0, 1),
        heightFactor: 1,
        child: ColoredBox(color: color),
      ),
    ),
  );
}

/// Material's switch at a size that suits a dense desktop layout.
class CompactSwitch extends StatelessWidget {
  const CompactSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 42,
    height: 26,
    child: FittedBox(
      child: Switch(
        value: value,
        onChanged: onChanged,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
  );
}
