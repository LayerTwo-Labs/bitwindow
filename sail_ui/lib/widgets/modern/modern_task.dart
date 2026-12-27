import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sail_ui/sail_ui.dart';

/// Runs one action at a time, and builds again when it starts and ends.
mixin _OneTask<T extends StatefulWidget> on State<T> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }
}

/// A [ModernButton] that loads while its action runs, so that a second tap does nothing.
class ModernTaskButton extends StatefulWidget {
  final String label;
  final bool secondary;
  final bool destructive;

  /// Null dims the button.
  final Future<void> Function()? onPressed;

  const ModernTaskButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.secondary = false,
    this.destructive = false,
  });

  @override
  State<ModernTaskButton> createState() => _ModernTaskButtonState();
}

class _ModernTaskButtonState extends State<ModernTaskButton> with _OneTask {
  @override
  Widget build(BuildContext context) => ModernButton(
    widget.label,
    secondary: widget.secondary,
    destructive: widget.destructive,
    loading: _busy,
    onPressed: widget.onPressed == null ? null : () => _run(widget.onPressed!),
  );
}

/// A [ModernRow] that shows a spinner while its action runs, so that a second tap does nothing.
class ModernTaskRow extends StatefulWidget {
  final SailSVGAsset icon;
  final String title;
  final String? subtitle;

  /// Shows in place of the chevron.
  final Widget? trailing;

  /// Null dims the row.
  final Future<void> Function()? onTap;

  const ModernTaskRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.onTap,
  });

  @override
  State<ModernTaskRow> createState() => _ModernTaskRowState();
}

class _ModernTaskRowState extends State<ModernTaskRow> with _OneTask {
  @override
  Widget build(BuildContext context) => ModernRow(
    icon: widget.icon,
    title: widget.title,
    subtitle: widget.subtitle,
    trailing: _busy
        ? SizedBox.square(dimension: 16, child: LoadingIndicator.insideButton(SailTheme.of(context).colors.text))
        : widget.trailing,
    onTap: widget.onTap == null ? null : () => _run(widget.onTap!),
  );
}

/// A grey label and a value on one line. A tap on the value opens its field.
class ModernEditRow extends StatefulWidget {
  final String label;
  final TextEditingController controller;

  /// The value of the row while nobody edits it. Null keeps the field open.
  final String? Function(String text) shown;
  final String hint;

  /// Says what the label means.
  final String? tooltip;
  final List<TextInputFormatter> inputFormatters;

  const ModernEditRow(
    this.label, {
    super.key,
    required this.controller,
    required this.shown,
    this.hint = '0',
    this.tooltip,
    this.inputFormatters = const [],
  });

  @override
  State<ModernEditRow> createState() => _ModernEditRowState();
}

class _ModernEditRowState extends State<ModernEditRow> {
  final FocusNode _focus = FocusNode();
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() => _editing = _focus.hasFocus));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Widget _label(BuildContext context) {
    final label = ModernText(widget.label, color: SailTheme.of(context).colors.textSecondary);
    final tooltip = widget.tooltip;
    return tooltip == null ? label : SailTooltip(message: tooltip, child: label);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    TextStyle style(Color color) =>
        TextStyle(fontSize: 16, height: 1.25, color: color, fontFamily: theme.chrome.textFamily());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          _label(context),
          const SizedBox(width: 16),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final shown = _editing ? null : widget.shown(widget.controller.text);
                if (shown != null) {
                  return SailTappable(
                    onTap: () async {
                      setState(() => _editing = true);
                      _focus.requestFocus();
                    },
                    child: ModernText(shown, align: TextAlign.end),
                  );
                }
                return TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  textAlign: TextAlign.end,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: widget.inputFormatters,
                  cursorColor: theme.colors.text,
                  style: style(theme.colors.text),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: widget.hint,
                    hintStyle: style(theme.colors.textTertiary),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
