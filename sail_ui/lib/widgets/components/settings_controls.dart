import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

const _modernPadding = EdgeInsets.symmetric(vertical: 8);

Widget _withError(Widget child, String? error) => error == null
    ? child
    : SailColumn(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.min,
        children: [child, SailInlineError(error)],
      );

/// A setting that takes one of [options].
class SailSettingsSelect<T> extends StatelessWidget {
  final String label;
  final String? description;
  final Map<T, String> options;
  final T? value;

  /// The color of the dot before an option. Null shows no dots.
  final Color? Function(T option)? dot;
  final bool enabled;
  final String? error;
  final ValueChanged<T> onChanged;

  const SailSettingsSelect({
    super.key,
    required this.label,
    this.description,
    required this.options,
    required this.value,
    this.dot,
    this.enabled = true,
    this.error,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return Padding(
        padding: _modernPadding,
        child: ModernSelect<T>(
          label: label,
          detail: description,
          error: error,
          options: options,
          selected: value,
          dot: dot,
          onChanged: enabled ? onChanged : null,
        ),
      );
    }
    return SailSettingsRow(
      label: label,
      description: description,
      trailing: SailDropdownButton<T>(
        value: value,
        enabled: enabled,
        items: [
          for (final MapEntry(:key, value: text) in options.entries)
            dot == null
                ? SailDropdownItem<T>(value: key, label: text)
                : SailDropdownItem<T>(
                    value: key,
                    child: NetworkOptionLabel(name: text, color: dot!(key)),
                  ),
        ],
        onChanged: (T? next) async {
          if (next != null) {
            onChanged(next);
          }
        },
      ),
      child: error == null ? null : SailInlineError(error!),
    );
  }
}

/// A setting that is on or off.
class SailSettingsSwitch extends StatelessWidget {
  final String label;
  final String? description;
  final bool value;

  /// False dims the switch.
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const SailSettingsSwitch({
    super.key,
    required this.label,
    this.description,
    required this.value,
    this.enabled = true,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => context.sailTheme.isClassic
      ? SailSettingsRow(
          label: label,
          description: description,
          trailing: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: IgnorePointer(
              ignoring: !enabled,
              child: SailToggle(value: value, onChanged: onChanged),
            ),
          ),
        )
      : ModernSwitchRow(
          title: label,
          subtitle: description,
          subtitleLines: 6,
          value: value,
          onChanged: enabled ? onChanged : null,
        );
}

/// One of the options that the user can select together.
class SailSettingsCheck extends StatelessWidget {
  final String label;
  final String description;
  final bool value;
  final bool destructive;
  final ValueChanged<bool> onChanged;

  const SailSettingsCheck({
    super.key,
    required this.label,
    required this.description,
    required this.value,
    this.destructive = false,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => context.sailTheme.isClassic
      ? SailSettingsRow(
          leading: SailCheckbox(value: value, onChanged: onChanged),
          label: label,
          description: description,
          destructive: destructive,
          onTap: () => onChanged(!value),
        )
      : ModernSwitchRow(
          title: label,
          titleColor: destructive ? context.sailTheme.colors.error : null,
          subtitle: description,
          subtitleLines: 6,
          value: value,
          onChanged: onChanged,
        );
}

/// A value that the user cannot change.
class SailSettingsFact extends StatelessWidget {
  final String label;
  final String value;

  const SailSettingsFact({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) => context.sailTheme.isClassic
      ? SailSettingsRow(label: label, trailing: SailText.secondary13(value))
      : ModernValueRow(label, value);
}

/// A setting that opens a page of its own.
class SailSettingsLink extends StatelessWidget {
  final String label;
  final String? description;

  /// The button text in Classic.
  final String action;
  final Future<void> Function() onTap;

  const SailSettingsLink({
    super.key,
    required this.label,
    this.description,
    required this.action,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => context.sailTheme.isClassic
      ? SailSettingsRow(
          label: label,
          description: description,
          trailing: SailButton(label: action, small: true, variant: ButtonVariant.secondary, onPressed: onTap),
        )
      : ModernRow(title: label, subtitle: description, subtitleLines: 2, onTap: onTap);
}

/// A button of a [SailSettingsField].
class SailSettingsAction {
  final String label;

  /// The look of the button in Classic. Modern fills only the primary button.
  final ButtonVariant variant;
  final bool loading;
  final Future<void> Function() onPressed;

  const SailSettingsAction(
    this.label, {
    this.variant = ButtonVariant.primary,
    this.loading = false,
    required this.onPressed,
  });
}

/// A setting that the user types, with its buttons.
class SailSettingsField extends StatelessWidget {
  final String label;
  final String? description;
  final TextEditingController controller;
  final String hint;
  final bool enabled;
  final String? error;

  /// Turns the setting on and off. Null shows no switch.
  final ({bool value, ValueChanged<bool> onChanged})? toggle;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final List<SailSettingsAction> actions;

  const SailSettingsField({
    super.key,
    required this.label,
    this.description,
    required this.controller,
    required this.hint,
    this.enabled = true,
    this.error,
    this.toggle,
    this.onChanged,
    this.onSubmitted,
    required this.actions,
  });

  Widget _modern() => Padding(
    padding: _modernPadding,
    child: ModernFields(
      children: [
        if (toggle case final toggle?)
          ModernSwitchRow(
            title: label,
            subtitle: description,
            subtitleLines: 6,
            value: toggle.value,
            onChanged: toggle.onChanged,
          ),
        ModernField(
          controller: controller,
          label: toggle == null ? label : null,
          detail: toggle == null ? description : null,
          hint: hint,
          error: error,
          enabled: enabled,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
        ModernFieldPair(
          children: [
            for (final action in actions)
              ModernButton(
                action.label,
                secondary: action.variant != ButtonVariant.primary,
                loading: action.loading,
                onPressed: action.onPressed,
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return _modern();
    }
    return SailSettingsRow(
      label: label,
      description: description,
      trailing: switch (toggle) {
        null => null,
        final toggle => SailToggle(value: toggle.value, onChanged: toggle.onChanged),
      },
      child: _withError(
        SailRow(
          spacing: SailStyleValues.padding08,
          children: [
            Expanded(
              child: SailTextField(
                controller: controller,
                hintText: hint,
                enabled: enabled,
                maxLines: 1,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
              ),
            ),
            for (final action in actions)
              SailButton(
                label: action.label,
                small: true,
                variant: action.variant,
                loading: action.loading,
                onPressed: action.onPressed,
              ),
          ],
        ),
        error,
      ),
    );
  }
}
