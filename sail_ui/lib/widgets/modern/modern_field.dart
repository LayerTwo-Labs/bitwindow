import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sail_ui/sail_ui.dart';

const double _fieldRadius = 14;

/// The grey label over a control of a form.
class ModernLabelled extends StatelessWidget {
  final String? label;

  /// Shows under the control.
  final String? detail;

  /// Shows under the control in red, in place of [detail].
  final String? error;
  final Widget child;

  const ModernLabelled({super.key, this.label, this.detail, this.error, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final under = error == null ? detail : plainError(error!);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        if (label case final label?) ModernText(label, size: 14, color: colors.textSecondary),
        child,
        if (under != null && under.isNotEmpty)
          ModernText(under, size: 14, maxLines: 6, color: error == null ? colors.textSecondary : colors.error),
      ],
    );
  }
}

/// The filled box of a control. [trailing] stands at its end.
class _FieldBox extends StatelessWidget {
  /// The box stands on a card. False is for a box on the page.
  final bool onCard;
  final CrossAxisAlignment align;
  final Widget? trailing;

  /// A low box with round ends.
  final bool round;
  final Widget child;

  const _FieldBox({
    this.onCard = true,
    this.align = CrossAxisAlignment.center,
    this.trailing,
    this.round = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final vertical = round ? 11.0 : 14.0;
    return Container(
      constraints: BoxConstraints(minHeight: round ? 44 : 52),
      padding: EdgeInsets.fromLTRB(16, vertical, trailing == null ? 16 : 10, vertical),
      decoration: BoxDecoration(
        color: onCard ? colors.background : colors.backgroundSecondary,
        borderRadius: BorderRadius.circular(round ? 24 : _fieldRadius),
      ),
      child: Row(
        crossAxisAlignment: align,
        spacing: 8,
        children: [
          Expanded(child: child),
          ?trailing,
        ],
      ),
    );
  }
}

/// A text field in a filled box, with its label above.
class ModernField extends StatelessWidget {
  final TextEditingController controller;
  final String? label;
  final String hint;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;
  final bool readOnly;
  final bool obscure;

  /// Shows the text in the small mono font, for a config file.
  final bool mono;

  /// More than one line gives a box of that height, which scrolls.
  final int lines;

  /// The field stands on a card. False is for a field on the page.
  final bool onCard;

  /// A low box with round ends, for a message field beside a send button.
  final bool round;
  final String? detail;
  final String? error;

  /// Shows at the end of the box, such as a [ModernLink] or an icon button.
  final Widget? trailing;
  final TextInputType? keyboardType;
  final List<TextInputFormatter> inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  const ModernField({
    super.key,
    required this.controller,
    this.label,
    this.hint = '',
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.readOnly = false,
    this.obscure = false,
    this.mono = false,
    this.lines = 1,
    this.onCard = true,
    this.round = false,
    this.detail,
    this.error,
    this.trailing,
    this.keyboardType,
    this.inputFormatters = const [],
    this.onChanged,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    TextStyle style(Color color) => TextStyle(
      fontSize: mono ? 12 : 16,
      height: mono ? 1.5 : 1.35,
      color: color,
      fontFamily: mono ? SailFonts.mono : theme.chrome.textFamily(),
    );
    return ModernLabelled(
      label: label,
      detail: detail,
      error: error,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: _FieldBox(
          onCard: onCard,
          align: lines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          trailing: trailing,
          round: round,
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            autofocus: autofocus,
            enabled: enabled,
            readOnly: readOnly,
            obscureText: obscure,
            minLines: obscure ? 1 : lines,
            maxLines: obscure ? 1 : lines,
            keyboardType: keyboardType ?? (lines > 1 ? TextInputType.multiline : null),
            inputFormatters: inputFormatters,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            cursorColor: theme.colors.text,
            style: style(theme.colors.text),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              hintText: hint,
              hintMaxLines: lines,
              hintStyle: style(theme.colors.textSecondary),
            ),
          ),
        ),
      ),
    );
  }
}

/// A path in a filled box, with buttons that select another path and clear it.
class ModernPathField extends StatelessWidget {
  final String label;
  final String path;
  final String? detail;
  final String? error;

  /// Null shows no buttons.
  final Future<void> Function()? onBrowse;

  /// Null hides the clear button.
  final Future<void> Function()? onClear;

  const ModernPathField({
    super.key,
    required this.label,
    required this.path,
    this.detail,
    this.error,
    required this.onBrowse,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) => ModernLabelled(
    label: label,
    detail: detail,
    error: error,
    child: _FieldBox(
      trailing: onBrowse == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                ModernFieldButton(icon: SailSVGAsset.folderOpen, tooltip: 'Browse', onTap: onBrowse),
                if (onClear != null) ModernFieldButton(icon: SailSVGAsset.x, tooltip: 'Clear', onTap: onClear),
              ],
            ),
      child: ModernText(path, maxLines: 4),
    ),
  );
}

/// A small icon button at the end of a [ModernField].
class ModernFieldButton extends StatelessWidget {
  final SailSVGAsset icon;
  final String tooltip;
  final Future<void> Function()? onTap;

  const ModernFieldButton({super.key, required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    child: SailTooltip(
      message: tooltip,
      child: SailTappable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: SailSVG.fromAsset(icon, width: 16, height: 16, color: SailTheme.of(context).colors.text),
        ),
      ),
    ),
  );
}

/// A [ModernField] for a password, with an eye that shows the text.
class ModernPasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool readOnly;
  final String? error;
  final ValueChanged<String>? onSubmitted;

  const ModernPasswordField({
    super.key,
    required this.controller,
    this.label = 'Password',
    this.hint = '',
    this.focusNode,
    this.autofocus = false,
    this.readOnly = false,
    this.error,
    this.onSubmitted,
  });

  @override
  State<ModernPasswordField> createState() => _ModernPasswordFieldState();
}

class _ModernPasswordFieldState extends State<ModernPasswordField> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) => ModernField(
    controller: widget.controller,
    label: widget.label,
    hint: widget.hint,
    focusNode: widget.focusNode,
    autofocus: widget.autofocus,
    readOnly: widget.readOnly,
    obscure: _obscured,
    error: widget.error,
    onSubmitted: widget.onSubmitted,
    trailing: ModernFieldButton(
      icon: _obscured ? SailSVGAsset.eye : SailSVGAsset.eyeOff,
      tooltip: _obscured ? 'Show the password' : 'Hide the password',
      onTap: () async => setState(() => _obscured = !_obscured),
    ),
  );
}

/// A box that shows the selected one of [options]. A tap opens them as a menu.
class ModernSelect<T> extends StatelessWidget {
  final String? label;
  final Map<T, String> options;
  final T? selected;

  /// Shows while nothing is selected.
  final String hint;
  final String? detail;
  final String? error;

  /// The color of the dot before an option. Null shows no dots.
  final Color? Function(T option)? dot;
  final ValueChanged<T>? onChanged;

  const ModernSelect({
    super.key,
    this.label,
    required this.options,
    required this.selected,
    this.hint = 'Select',
    this.detail,
    this.error,
    this.dot,
    required this.onChanged,
  });

  Widget _option(T option, Widget text) => switch (dot?.call(option)) {
    null => text,
    final color => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        SizedBox.square(
          dimension: 8,
          child: DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
        Flexible(child: text),
      ],
    ),
  };

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final value = options[selected];
    final onChanged = this.onChanged;
    return ModernLabelled(
      label: label,
      detail: detail,
      error: error,
      child: SelectionContainer.disabled(
        child: Builder(
          builder: (context) => Semantics(
            button: true,
            child: Opacity(
              opacity: onChanged == null ? 0.45 : 1,
              child: SailTappable(
                onTap: onChanged == null
                    ? null
                    : () => openRowMenu(context, [
                        for (final MapEntry(:key, value: text) in options.entries)
                          SailMenuItem(
                            onSelected: () => onChanged(key),
                            child: _option(key, SailText.primary13(text, bold: key == selected)),
                          ),
                      ]),
                borderRadius: BorderRadius.circular(_fieldRadius),
                child: _FieldBox(
                  trailing: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: SailSVG.fromAsset(SailSVGAsset.chevronDown, width: 14, height: 14, color: colors.text),
                  ),
                  child: value == null
                      ? ModernText(hint, color: colors.textSecondary)
                      : _option(selected as T, ModernText(value)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Controls of a form beside each other, or under each other where there is no room.
class ModernFieldPair extends StatelessWidget {
  static const double _pairWidth = 280;

  final List<Widget> children;

  const ModernFieldPair({super.key, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth < _pairWidth
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: children)
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [for (final child in children) Expanded(child: child)],
          ),
  );
}

/// The controls of a form, with the space between them.
class ModernFields extends StatelessWidget {
  final List<Widget> children;

  const ModernFields({super.key, required this.children});

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: children);
}

/// A row with a switch.
class ModernSwitchRow extends StatelessWidget {
  /// Null starts the row with its title.
  final SailSVGAsset? icon;
  final String title;
  final Color? titleColor;

  /// The most lines of the title.
  final int titleLines;
  final String? subtitle;

  /// The most lines of the subtitle.
  final int subtitleLines;
  final bool value;

  /// Null dims the row.
  final ValueChanged<bool>? onChanged;

  const ModernSwitchRow({
    super.key,
    this.icon,
    required this.title,
    this.titleColor,
    this.titleLines = 2,
    this.subtitle,
    this.subtitleLines = 2,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return Semantics(
      toggled: value,
      child: ModernRow(
        icon: icon,
        title: title,
        titleColor: titleColor,
        titleLines: titleLines,
        subtitle: subtitle,
        subtitleLines: subtitleLines,
        trailing: IgnorePointer(
          child: ExcludeFocus(
            child: SailToggle(value: value, onChanged: (_) {}),
          ),
        ),
        onTap: onChanged == null ? null : () async => onChanged(!value),
      ),
    );
  }
}

/// A line of text in the middle of a panel, above its button.
class ModernNote extends StatelessWidget {
  final String text;

  const ModernNote(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: ModernText(text, size: 14, maxLines: 6, align: TextAlign.center),
  );
}

/// The large value at the top of a panel, with a grey line under it.
class ModernBigValue extends StatelessWidget {
  final String value;
  final String? detail;

  const ModernBigValue(this.value, {super.key, this.detail});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      spacing: 6,
      children: [
        FittedBox(fit: BoxFit.scaleDown, child: ModernText(value, size: 34, bold: true)),
        if (detail case final detail?)
          ModernText(detail, maxLines: 2, align: TextAlign.center, color: SailTheme.of(context).colors.textSecondary),
      ],
    ),
  );
}
