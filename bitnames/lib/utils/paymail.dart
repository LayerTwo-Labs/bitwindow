import 'dart:convert';

import 'package:bitnames/utils/bitnames_letter.dart';
import 'package:sail_ui/sail_ui.dart';

/// The network fee of a paymail, on top of the recipient's fee.
const paymailNetworkFeeSats = 100;

/// Pays [recipient] its paymail fee with [text] as the memo, signed by [from] and encrypted when it can be.
Future<String> sendPaymail({
  required BitnamesRPC rpc,
  required BitnameEntry recipient,
  required String recipientName,
  required String text,
  BitNameKey? from,
}) async {
  final fee = recipient.details.paymailFeeSats;
  if (fee == null) {
    throw const FormatException('This name takes no paymail.');
  }
  if (rpc case final NodePaymail node) {
    return node.sendPaymail(
      id: recipient.details.seqId,
      text: await sealLetter(rpc: rpc, text: text, signer: from),
      sats: fee,
      feeSats: paymailNetworkFeeSats,
    );
  }
  final key = recipient.details.xpubkey;
  final letter = await sealLetter(
    rpc: rpc,
    text: text,
    signer: from,
    recipients: [if (key != null) (name: recipientName, xpubkey: key)],
  );
  final owner = await rpc.getBitNameOwner(recipient.hash);
  return payWithMemo(rpc: rpc, address: owner, sats: fee, memoHex: hexEncode(utf8.encode(letter)));
}

/// Pays [sats] to [address] in an output that carries [memoHex], as the node's paymail reads it.
///
/// The node's create_transfer puts its memo on the transaction, where no inbox looks.
Future<String> payWithMemo({
  required BitnamesRPC rpc,
  required String address,
  required int sats,
  required String memoHex,
}) async {
  final coins = [
    for (final u in (await rpc.callRAW('get_wallet_utxos') as List<dynamic>).cast<Map<String, dynamic>>())
      if ((u['output'] as Map<String, dynamic>)['content'] case {'BitcoinSats': final num value})
        (u['outpoint'], value.toInt()),
  ];
  // A coinbase may be immature, so it goes last.
  coins.sort((a, b) {
    final coinbase = (a.$1 as Map).containsKey('Coinbase') ? 1 : 0;
    final other = (b.$1 as Map).containsKey('Coinbase') ? 1 : 0;
    return coinbase != other ? coinbase - other : b.$2.compareTo(a.$2);
  });
  final need = sats + paymailNetworkFeeSats;
  // The wallet lists coins the mempool spends; a refused coin is dropped and the next tried.
  for (;;) {
    final inputs = <dynamic>[];
    var total = 0;
    for (final (outpoint, value) in coins) {
      if (total >= need) break;
      inputs.add(outpoint);
      total += value;
    }
    if (total < need) {
      throw FormatException('This wallet can spend $total sats, and the PayMail costs $need.');
    }
    try {
      return await _pay(rpc, inputs, total, address, sats, memoHex);
    } catch (e) {
      final text = e.toString();
      if (!text.contains('double spent') && !text.contains('immature')) rethrow;
      coins.removeAt(0);
    }
  }
}

Future<String> _pay(BitnamesRPC rpc, List<dynamic> inputs, int total, String address, int sats, String memoHex) async {
  final change = total - sats - paymailNetworkFeeSats;
  final tx = {
    'inputs': inputs,
    'outputs': [
      {
        'address': address,
        'content': {'BitcoinSats': sats},
        'memo': memoHex,
      },
      if (change > 0)
        {
          'address': await rpc.getNewAddress(),
          'content': {'BitcoinSats': change},
          'memo': '',
        },
    ],
    'memo': '',
    'data': null,
  };
  await rpc.callRAW('sign_transaction', [tx, true]);
  return '$sats sats to $address';
}

/// Reads a hex memo; a memo that is no letter reads as its text.
Future<OpenedLetter> readPaymail({
  required BitnamesRPC rpc,
  required String memoHex,
  required List<BitNameKey> mine,
  required Future<String?> Function(String name) keyOf,
}) async {
  final String text;
  try {
    text = utf8.decode(hexDecode(memoHex), allowMalformed: true);
  } catch (_) {
    return OpenedLetter(text: memoHex);
  }
  return readLetter(rpc: rpc, text: text, mine: mine, keyOf: keyOf);
}

/// Opens [text], or gives it back with the reason when it does not open.
Future<OpenedLetter> readLetter({
  required BitnamesRPC rpc,
  required String text,
  required List<BitNameKey> mine,
  required Future<String?> Function(String name) keyOf,
}) async {
  try {
    return await openLetter(rpc: rpc, letter: text, mine: mine, keyOf: keyOf);
  } catch (e) {
    return OpenedLetter(text: '$text\n\n(${e.toString().replaceFirst('FormatException: ', '')})');
  }
}

/// A date as M/D/YYYY.
String shortDate(DateTime? time) => time == null ? '-' : '${time.month}/${time.day}/${time.year}';
