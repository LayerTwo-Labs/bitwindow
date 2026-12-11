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
}
