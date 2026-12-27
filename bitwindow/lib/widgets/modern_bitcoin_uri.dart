import 'package:bitwindow/pages/wallet/bitcoin_uri_dialog.dart';
import 'package:bitwindow/utils/bitcoin_uri.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// Opens the panel that reads a bitcoin: link. [onUse] gets the link when the user takes it.
Future<void> showBitcoinUri(BuildContext context, {required void Function(BitcoinURI uri) onUse}) => ModernColumns.show(
  context,
  id: 'bitcoin_uri',
  (context, close) => BitcoinUriPanel(close: close, onUse: onUse),
);

/// Reads a bitcoin: link and shows what it asks for.
class BitcoinUriPanel extends StatelessWidget {
  final Future<void> Function() close;
  final void Function(BitcoinURI uri) onUse;

  const BitcoinUriPanel({super.key, required this.close, required this.onUse});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<BitcoinUriModel>.reactive(
    viewModelBuilder: () => BitcoinUriModel(GetIt.I.get<BitcoinConfProvider>().network),
    builder: (context, model, _) {
      final uri = model.uri;
      return ModernPanel(
        key: const ValueKey('bitcoin_uri_panel'),
        title: 'Open URI Link',
        close: close,
        footer: ModernButton(
          'Use',
          onPressed: uri == null
              ? null
              : () async {
                  await close();
                  onUse(uri);
                },
        ),
        children: [
          ModernField(
            key: const ValueKey('bitcoin_uri_text'),
            controller: model.text,
            label: 'Bitcoin URI',
            hint: 'bitcoin:<address>?amount=1.23',
            error: model.failure,
          ),
          if (uri != null) ...[
            const SizedBox(height: 8),
            ModernValueRow('Address', displayAddress(uri.address)),
            if (uri.amount case final amount?)
              ModernValueRow('Amount', GetIt.I.get<FormatterProvider>().formatBTC(amount)),
            if (uri.label case final label?) ModernValueRow('Label', label),
            if (uri.message case final message?) ModernValueRow('Message', message),
          ],
        ],
      );
    },
  );
}
