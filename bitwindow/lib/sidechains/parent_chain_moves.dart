import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_move.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/shell/parent_chain_moves.dart';

/// The L1 moves of the BitWindow wallet, for a sidechain page.
class BitwindowParentChainMoves implements ParentChainMoves {
  AccountsProvider get _accounts => GetIt.I.get<AccountsProvider>();

  @override
  void addListener(VoidCallback listener) => _accounts.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _accounts.removeListener(listener);

  @override
  List<WaitingPeg> waitingPegs(int slot, int maturity) => [
    for (final move in _accounts.activity)
      if (move.kind == ActivityKind.deposit && move.slot == slot && !move.dropped && move.confirmations <= maturity)
        if (move.address case final address?)
          (txid: move.txid, address: address, sats: move.amountSats, confirmations: move.confirmations),
  ];

  @override
  Future<void> peg(BuildContext context, int slot) =>
      showMove(context, chain: moveChainOf(slot, chainName(slot)), deposit: true);

  @override
  Future<void> payNickname(BuildContext context, {required String name, required String ownerAddress}) =>
      showNicknamePay(context, (name: name, ownerAddress: ownerAddress));
}
