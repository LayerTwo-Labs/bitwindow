import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// The switch that puts one key of the wallet in the record, and that key.
class PublishKeyPanel extends StatelessWidget {
  final String title;
  final SailSVGAsset icon;
  final String? help;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String keyLabel;

  /// Null until the node gives a new key.
  final String? pubkey;
  final Future<void> Function() close;

  const PublishKeyPanel({
    super.key,
    required this.title,
    required this.icon,
    this.help,
    required this.value,
    required this.onChanged,
    required this.keyLabel,
    required this.pubkey,
    required this.close,
  });

  @override
  Widget build(BuildContext context) {
    final pubkey = this.pubkey;
    return ModernPanel(
      title: title,
      close: close,
      children: [
        ModernSwitchRow(icon: icon, title: 'Publish the Key', value: value, onChanged: onChanged),
        ModernValueRow(
          keyLabel,
          pubkey ?? '—',
          onTap: pubkey == null ? null : () => copyValue(context, keyLabel, pubkey),
        ),
        if (help case final help?) ModernNote(help),
      ],
    );
  }
}
