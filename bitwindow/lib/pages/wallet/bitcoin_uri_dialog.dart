import 'package:bitwindow/utils/bitcoin_uri.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// Reads a typed bitcoin: link.
class BitcoinUriModel extends BaseViewModel {
  /// The network the address of the URI must be of.
  final BitcoinNetwork network;
  final TextEditingController text = TextEditingController();
  String? failure;
  BitcoinURI? uri;

  BitcoinUriModel(this.network) {
    text.addListener(_parse);
  }

  void _parse() {
    failure = null;
    uri = null;
    if (text.text.trim().isNotEmpty) {
      try {
        uri = BitcoinURI.parseFor(text.text, network);
      } on FormatException catch (e) {
        failure = e.message;
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }
}

class BitcoinURIDialog extends StatelessWidget {
  /// The network the address of the URI must be of.
  final BitcoinNetwork network;

  const BitcoinURIDialog({super.key, required this.network});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<BitcoinUriModel>.reactive(
    viewModelBuilder: () => BitcoinUriModel(network),
    builder: (context, model, _) => _dialog(context, model),
  );

  Widget _dialog(BuildContext context, BitcoinUriModel model) => SailDialog(
    title: 'Open Bitcoin URI',
    withCloseButton: true,
    subtitle: 'Enter a Bitcoin URI to parse',
    error: model.failure,
    maxWidth: 520,
    maxHeight: 600,
    child: ListenableBuilder(
      listenable: GetIt.I<FormatterProvider>(),
      builder: (context, child) => SailColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: SailStyleValues.padding16,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailTextField(
            label: 'Bitcoin URI',
            controller: model.text,
            hintText: 'bitcoin:<address>?amount=1.23',
          ),
          if (model.uri != null)
            Container(
              key: const Key('bitcoin-uri-parsed'),
              width: double.infinity,
              padding: const EdgeInsets.all(SailStyleValues.padding12),
              decoration: BoxDecoration(
                color: context.sailTheme.colors.background,
                borderRadius: context.sailTheme.chrome.radius,
              ),
              child: SailColumn(
                spacing: SailStyleValues.padding04,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SailText.primary13(
                    'Address: ${displayAddress(model.uri!.address)}',
                    overflow: TextOverflow.visible,
                  ),
                  if (model.uri!.amount != null)
                    SailText.primary13('Amount: ${GetIt.I<FormatterProvider>().formatBTC(model.uri!.amount!)}'),
                  if (model.uri!.label != null) SailText.primary13('Label: ${model.uri!.label}'),
                  if (model.uri!.message != null) SailText.primary13('Message: ${model.uri!.message}'),
                ],
              ),
            ),
          SizedBox(
            width: double.infinity,
            child: SailButton(
              label: 'Use',
              onPressed: () async {
                if (model.uri != null) {
                  Navigator.of(context).pop(model.uri);
                }
              },
              disabled: model.uri == null,
            ),
          ),
        ],
      ),
    ),
  );
}
