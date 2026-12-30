import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

const String _checkTrade = 'Check the trade before it goes to the chain.';

/// A label and its value, where either may wrap.
class _ConfirmRow extends StatelessWidget {
  final String label;
  final String value;

  const _ConfirmRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: SailText.secondary13(label)),
        const SizedBox(width: SailStyleValues.padding12),
        Flexible(child: SailText.primary13(value, textAlign: TextAlign.end)),
      ],
    );
  }
}

/// Asks before a trade leaves the wallet. Answers true on confirm.
Future<bool> confirmTrade(
  BuildContext context, {
  required String title,
  required String action,
  required List<(String, String)> rows,
  String note = _checkTrade,
}) async {
  if (!context.sailTheme.isClassic) {
    return confirmStepInPanel(context, title: title, action: action, rows: rows, note: note);
  }
  final confirmed = await showThemedDialog<bool>(
    context: context,
    builder: (dialogContext) => SailDialog(
      title: title,
      subtitle: note,
      maxWidth: 440,
      actions: [
        SailButton(
          plainLabel: true,
          label: 'Back',
          variant: ButtonVariant.secondary,
          onPressed: () async => Navigator.of(dialogContext).pop(false),
        ),
        SailButton(
          plainLabel: true,
          label: 'Confirm ${action.toLowerCase()}',
          onPressed: () async => Navigator.of(dialogContext).pop(true),
        ),
      ],
      child: SailDetailGroup(
        children: [for (final (label, value) in rows) _ConfirmRow(label: label, value: value)],
      ),
    ),
  );
  return confirmed ?? false;
}

/// Asks in a panel before a step that moves money: over the open panel, else beside the page. Answers true on confirm.
Future<bool> confirmStepInPanel(
  BuildContext context, {
  required String title,
  required String action,
  required List<(String, String)> rows,
  String? note = _checkTrade,
  String? warning,
}) async =>
    await askInPanel<bool>(
      context,
      (context, done) => ModernPanel(
        key: const ValueKey('confirm_panel'),
        title: title,
        close: done,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (warning != null) ModernFormError(warning),
            if (note != null) ...[ModernNote(note), const SizedBox(height: 8)],
            ModernButton('Confirm $action', onPressed: () => done(true)),
          ],
        ),
        children: [for (final (label, value) in rows) ModernValueRow(label, value)],
      ),
    ) ??
    false;
