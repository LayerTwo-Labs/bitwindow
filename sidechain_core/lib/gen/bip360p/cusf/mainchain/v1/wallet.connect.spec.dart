//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/wallet.proto
//

import "package:connectrpc/connect.dart" as connect;
import "wallet.pb.dart" as cusfmainchainv1wallet;

abstract final class WalletService {
  /// Fully-qualified name of the WalletService service.
  static const name = 'cusf.mainchain.v1.WalletService';

  static const createNewAddress = connect.Spec(
    '/$name/CreateNewAddress',
    connect.StreamType.unary,
    cusfmainchainv1wallet.CreateNewAddressRequest.new,
    cusfmainchainv1wallet.CreateNewAddressResponse.new,
  );

  static const createWallet = connect.Spec(
    '/$name/CreateWallet',
    connect.StreamType.unary,
    cusfmainchainv1wallet.CreateWalletRequest.new,
    cusfmainchainv1wallet.CreateWalletResponse.new,
  );

  /// Rescan the whole chain for wallet transactions, from index 0 of every
  /// keychain. Blocks until the scan completes, which can take a long time.
  /// A scan holds the wallet for its whole duration, which also stalls block
  /// processing, so only one runs at a time: calling this while a scan is
  /// already in progress fails with ABORTED rather than queueing.
  static const fullScan = connect.Spec(
    '/$name/FullScan',
    connect.StreamType.unary,
    cusfmainchainv1wallet.FullScanRequest.new,
    cusfmainchainv1wallet.FullScanResponse.new,
  );

  static const getBalance = connect.Spec(
    '/$name/GetBalance',
    connect.StreamType.unary,
    cusfmainchainv1wallet.GetBalanceRequest.new,
    cusfmainchainv1wallet.GetBalanceResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  static const listTransactions = connect.Spec(
    '/$name/ListTransactions',
    connect.StreamType.unary,
    cusfmainchainv1wallet.ListTransactionsRequest.new,
    cusfmainchainv1wallet.ListTransactionsResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  static const listUnspentOutputs = connect.Spec(
    '/$name/ListUnspentOutputs',
    connect.StreamType.unary,
    cusfmainchainv1wallet.ListUnspentOutputsRequest.new,
    cusfmainchainv1wallet.ListUnspentOutputsResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  static const getInfo = connect.Spec(
    '/$name/GetInfo',
    connect.StreamType.unary,
    cusfmainchainv1wallet.GetInfoRequest.new,
    cusfmainchainv1wallet.GetInfoResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  static const sendTransaction = connect.Spec(
    '/$name/SendTransaction',
    connect.StreamType.unary,
    cusfmainchainv1wallet.SendTransactionRequest.new,
    cusfmainchainv1wallet.SendTransactionResponse.new,
  );

  static const unlockWallet = connect.Spec(
    '/$name/UnlockWallet',
    connect.StreamType.unary,
    cusfmainchainv1wallet.UnlockWalletRequest.new,
    cusfmainchainv1wallet.UnlockWalletResponse.new,
    idempotency: connect.Idempotency.idempotent,
  );
}
