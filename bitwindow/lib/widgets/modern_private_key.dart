import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Stands in for a private key until the user shows it.
const hiddenKey = '••••••••••';

/// A private key as a code and as text, with [note] about who can use it.
class PrivateKeyPanel extends StatelessWidget {
  final String wif;
  final String note;
  final Future<void> Function() close;

  const PrivateKeyPanel({super.key, required this.wif, required this.note, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    key: const ValueKey('private_key_panel'),
    title: 'Private Key',
    close: close,
    footer: ModernButton('Copy', onPressed: () => copyValue(context, 'Private key', wif, secret: true)),
    children: [
      ModernQr(data: wif, address: wif, label: 'Private Key', secret: true),
      ModernNote(note),
    ],
  );
}
