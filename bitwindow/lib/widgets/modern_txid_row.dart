import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/explorer_url.dart';

/// A row with the short TXID. A tap opens an L1 transaction in the block explorer, and copies a sidechain TXID.
class ModernTxidRow extends StatelessWidget {
  final String txid;
  final String label;

  /// True for a sidechain transaction, which the block explorer does not know.
  final bool sidechain;

  const ModernTxidRow(this.txid, {super.key, this.label = 'TXID', this.sidechain = false});

  @override
  Widget build(BuildContext context) => ModernValueRow(
    label,
    shortId(txid),
    onTap: sidechain
        ? () => copyValue(context, 'TXID', txid)
        : () => openUrl(Uri.parse(mempoolTxUrl(txid, GetIt.I.get<BitcoinConfProvider>().network))),
  );
}
