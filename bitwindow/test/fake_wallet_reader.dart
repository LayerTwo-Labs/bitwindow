import 'package:flutter/foundation.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/multisiglounge/v1/multisiglounge.pb.dart' as mlpb;

/// The wallet list of a test, with one active wallet.
class FakeWalletReader extends ChangeNotifier implements WalletReaderProvider {
  FakeWalletReader([this.id = 'w1']);

  String? id;

  @override
  String? get activeWalletId => id;

  void switchTo(String? walletId) {
    id = walletId;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The keys of [group] that the test marks as wallet keys.
mlpb.FindWalletKeysResponse markedWalletKeys(mlpb.GroupData group) => mlpb.FindWalletKeysResponse(
  walletKeyIndices: [
    for (final (i, key) in group.keys.indexed)
      if (key.isWallet) i,
  ],
);
