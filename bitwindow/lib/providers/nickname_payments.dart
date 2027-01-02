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

/// The L1 deposits to the owner addresses of the BitNames of the wallet, newest first.
class NicknamePayments extends ChangeNotifier {
  final ChatProvider chat;
  final L1TxRead readL1Tx;

  List<NicknamePayment> payments = [];
  String? error;
  bool _reading = false;
  bool _disposed = false;
  String _identities = '';
  late final SidechainTipWatch _tipWatch;

  NicknamePayments({ChatProvider? chat, this.readL1Tx = _readL1Tx}) : chat = chat ?? GetIt.I.get<ChatProvider>() {
    this.chat.addListener(_onChat);
    _tipWatch = SidechainTipWatch(SidechainType.SIDECHAIN_TYPE_BITNAMES, () => unawaited(read()));
    _onChat();
  }

  void _onChat() {
    final identities = chat.myIdentities.map((i) => i.hash).join(',');
    if (identities != _identities) {
      _identities = identities;
      unawaited(read());
    }
  }

  Future<void> read() async {
    final rpc = GetIt.I.get<BitnamesRPC>();
    if (_reading || !rpc.connected) {
      return;
    }
    _reading = true;
    try {
      final names = <String, String>{
        for (final identity in chat.myIdentities)
          await rpc.getBitNameOwner(identity.hash): identity.plaintextName ?? shortId(identity.hash),
      };
      final deposits = (await rpc.listUTXOs()).where(
        (u) => u.type == OutpointType.deposit && names.containsKey(u.address),
      );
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
      payments = read..sort((a, b) => b.time.compareTo(a.time));
      error = null;
    } catch (e) {
      error = 'Could not read the payments: $e';
    } finally {
      _reading = false;
    }
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    chat.removeListener(_onChat);
    _tipWatch.dispose();
    super.dispose();
  }
}
