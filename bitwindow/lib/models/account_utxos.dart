import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:collection/collection.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

/// The coins of one sidechain wallet, and its transactions to read their age from.
class SidechainCoins {
  final String key;
  final List<SidechainUTXO> utxos;
  final List<CoreTransaction> transactions;

  const SidechainCoins({required this.key, required this.utxos, this.transactions = const []});
}

/// One unspent output of an account.
class AccountUtxo {
  final String account;

  /// "txid:vout".
  final String output;

  /// How the coin came to the wallet, such as "Received" or "Change".
  final String origin;
  final bool confirmed;

  /// Null when the chain does not tell.
  final int? confirmations;
  final DateTime? time;
  final String address;
  final int valueSats;

  const AccountUtxo({
    required this.account,
    required this.output,
    required this.origin,
    required this.confirmed,
    this.confirmations,
    this.time,
    this.address = '',
    required this.valueSats,
  });

  String get id => '$account:$output';

  String get status => confirmed ? 'Confirmed' : 'Unconfirmed';

  String get statusDetail {
    final count = confirmations;
    if (count == null) {
      return '';
    }
    return confirmed ? blocksText(count) : confirmationsText(count);
  }

  SailStatusTone get tone => confirmed ? SailStatusTone.success : SailStatusTone.warning;
}

/// "Deposit from Bitcoin" for a deposit coin, and the plain kind for the rest.
String sidechainOrigin(OutpointType type) => switch (type) {
  OutpointType.deposit => 'Deposit from Bitcoin',
  OutpointType.coinbase => 'Mining reward',
  OutpointType.unsuccessfulWithdrawal => 'Failed withdrawal',
  OutpointType.payout => 'Payout',
  _ => 'Received',
};

/// The coins of every account, newest first.
List<AccountUtxo> mergeUtxos({required List<UnspentOutput> bitcoin, required List<SidechainCoins> sidechains}) {
  final out = <AccountUtxo>[
    for (final utxo in bitcoin)
      AccountUtxo(
        account: bitcoinAccountKey,
        output: utxo.output,
        origin: utxo.isChange ? 'Change' : 'Received',
        confirmed: utxo.confirmations > 0,
        confirmations: utxo.confirmations,
        time: utxo.hasReceivedAt() ? utxo.receivedAt.toDateTime(toLocal: true) : null,
        address: utxo.address,
        valueSats: utxo.valueSats.toInt(),
      ),
  ];
  for (final chain in sidechains) {
    final byTxid = {for (final tx in chain.transactions) tx.txid: tx};
    for (final utxo in chain.utxos) {
      final tx = byTxid[utxo.outpoint.split(':').first];
      out.add(
        AccountUtxo(
          account: chain.key,
          output: utxo.outpoint,
          origin: sidechainOrigin(utxo.type),
          confirmed: utxo.confirmed,
          confirmations: tx?.confirmations,
          time: tx?.time,
          address: utxo.address,
          valueSats: utxo.valueSats,
        ),
      );
    }
  }
  return out.sorted((a, b) {
    final at = a.time;
    final bt = b.time;
    if (at == null || bt == null) {
      return at == bt ? a.id.compareTo(b.id) : (at == null ? 1 : -1);
    }
    final byTime = bt.compareTo(at);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  });
}
