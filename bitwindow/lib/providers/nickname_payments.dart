import 'dart:async';
import 'dart:math';

import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/providers/chat_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// An L1 deposit to a BitName of the wallet. It has no sender.
typedef NicknamePayment = ({String outpoint, String to, int sats, DateTime time, int blocks});

/// The L1 blocks a deposit with [confirmations] has toward its maturity, 0 to [nicknameDepositMaturity].
int depositBlocks(int confirmations) => min(nicknameDepositMaturity, max(0, confirmations - 1));

/// "Waiting (12 of 50 blocks)".
String depositWaitText(int blocks) => 'Waiting ($blocks of $nicknameDepositMaturity blocks)';

/// The confirmations and the block time of the L1 transaction [txid].
typedef L1TxRead = Future<({int confirmations, DateTime? time})> Function(String txid);

Future<({int confirmations, DateTime? time})> _readL1Tx(String txid) async {
  final tx = await bitcoindRpcCall('getrawtransaction', params: [txid, true]) as Map<String, dynamic>;
  final blocktime = tx['blocktime'] as int?;
  return (
    confirmations: tx['confirmations'] as int? ?? 0,
    time: blocktime == null ? null : DateTime.fromMillisecondsSinceEpoch(blocktime * 1000),
  );
}

/// The deposit outputs in a node's get_stxos JSON.
List<SidechainUTXO> spentDeposits(Object? stxosJson) {
  if (stxosJson is! List) {
    throw const FormatException('the spent outputs are not a list');
  }
  return [
    for (final item in stxosJson.cast<Map<String, dynamic>>())
      if (BitnamesUTXO.fromJson({
            'outpoint': item['outpoint'],
            'output': (item['output'] as Map<String, dynamic>)['output'],
          })
          case final u when u.type == OutpointType.deposit)
        u,
  ];
}

/// The L1 deposits to the owner addresses of the BitNames of the wallet, spent or not, newest first.
class NicknamePayments extends ChangeNotifier {
  final ChatProvider chat;
  final L1TxRead readL1Tx;

  List<NicknamePayment> payments = [];
  String? error;
  int _run = 0;
  bool _disposed = false;
  String _identities = '';
  late final SidechainTipWatch _tipWatch;

  NicknamePayments({ChatProvider? chat, this.readL1Tx = _readL1Tx}) : chat = chat ?? GetIt.I.get<ChatProvider>() {
    this.chat.addListener(_onChat);
    _tipWatch = SidechainTipWatch(GetIt.I.get<BitnamesRPC>().syncType, () => unawaited(read()));
    _onChat();
  }

  void _onChat() {
    final identities = '${chat.walletChange}:${chat.myIdentities.map((i) => i.hash).join(',')}';
    if (identities != _identities) {
      _identities = identities;
      payments = [];
      unawaited(read());
    }
  }

  Future<void> read() async {
    final rpc = GetIt.I.get<BitnamesRPC>();
    final run = ++_run;
    if (!rpc.connected) {
      return;
    }
    try {
      final names = <String, String>{
        for (final identity in chat.myIdentities)
          await rpc.getBitNameOwner(identity.hash): identity.plaintextName ?? shortId(identity.hash),
      };
      final deposits = {
        for (final u in [
          ...await rpc.listUTXOs(),
          if (names.isNotEmpty) ...spentDeposits(await rpc.callRAW('get_stxos', [names.keys.toList()])),
        ])
          if (u.type == OutpointType.deposit && names.containsKey(u.address)) u.outpoint: u,
      }.values;
      final read = <NicknamePayment>[];
      for (final u in deposits) {
        final tx = await readL1Tx(u.outpoint.split(':').first);
        read.add((
          outpoint: u.outpoint,
          to: names[u.address]!,
          sats: u.valueSats,
          time: tx.time ?? DateTime.now(),
          blocks: depositBlocks(tx.confirmations),
        ));
      }
      if (_disposed || run != _run) {
        return;
      }
      payments = read..sort((a, b) => b.time.compareTo(a.time));
      error = null;
    } catch (e) {
      if (_disposed || run != _run) {
        return;
      }
      error = 'Could not read the payments: $e';
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    chat.removeListener(_onChat);
    _tipWatch.dispose();
    super.dispose();
  }
}
