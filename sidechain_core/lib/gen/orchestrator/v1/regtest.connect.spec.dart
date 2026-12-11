//
//  Generated code. Do not modify.
//  source: orchestrator/v1/regtest.proto
//

import "package:connectrpc/connect.dart" as connect;
import "regtest.pb.dart" as orchestratorv1regtest;

abstract final class RegtestService {
  /// Fully-qualified name of the RegtestService service.
  static const name = 'orchestrator.v1.RegtestService';

  /// Delete the regtest chain and start again at block 0. Stops the sidechains,
  /// the enforcer and Bitcoin Core, deletes their regtest data, then starts Core
  /// and the enforcer. Fails on any network but regtest. Streams one message
  /// per step.
  static const resetRegtest = connect.Spec(
    '/$name/ResetRegtest',
    connect.StreamType.server,
    orchestratorv1regtest.ResetRegtestRequest.new,
    orchestratorv1regtest.ResetRegtestResponse.new,
  );

  /// The BTC guest: a stock Bitcoin Core regtest node CoinShift tracks by headers.
  /// GetBtcGuest always answers (configured=false when off). The others need a configured
  /// guest on regtest; otherwise FAILED_PRECONDITION.
  static const getBtcGuest = connect.Spec(
    '/$name/GetBtcGuest',
    connect.StreamType.unary,
    orchestratorv1regtest.BtcGuestRequest.new,
    orchestratorv1regtest.BtcGuestStatus.new,
  );

  static const startBtcGuest = connect.Spec(
    '/$name/StartBtcGuest',
    connect.StreamType.unary,
    orchestratorv1regtest.BtcGuestRequest.new,
    orchestratorv1regtest.BtcGuestStatus.new,
  );

  /// Mines `blocks` blocks on the guest.
  static const mineBtcGuest = connect.Spec(
    '/$name/MineBtcGuest',
    connect.StreamType.unary,
    orchestratorv1regtest.BtcGuestRequest.new,
    orchestratorv1regtest.BtcGuestStatus.new,
  );

  /// Invalidates the last `depth` blocks and mines `blocks` (> depth), so the new branch has more work.
  static const reorgBtcGuest = connect.Spec(
    '/$name/ReorgBtcGuest',
    connect.StreamType.unary,
    orchestratorv1regtest.BtcGuestRequest.new,
    orchestratorv1regtest.BtcGuestStatus.new,
  );
}
