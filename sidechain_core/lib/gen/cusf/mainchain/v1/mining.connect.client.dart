//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/mining.proto
//

import "package:connectrpc/connect.dart" as connect;

import "mining.pb.dart" as cusfmainchainv1mining;
import "mining.connect.spec.dart" as specs;

extension type MiningServiceClient(connect.Transport _transport) {
  /// Mine blocks immediately to a specified address, returning the hashes of
  /// the mined blocks. Analogous to Bitcoin Core's `generatetoaddress` RPC.
  /// The ACK policy for sidechain proposals is the persisted block producer
  /// policy (see BlockProducerService.SetSidechainAck / SetAckAllProposals).
  /// Requires the enforcer's own block template server
  /// (`--enable-mempool --enable-block-template-server`).
  /// On signet, the Bitcoin Core node's wallet signs each block, so it must be
  /// able to solve the signet challenge.
  Future<cusfmainchainv1mining.GenerateToAddressResponse> generateToAddress(
    cusfmainchainv1mining.GenerateToAddressRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.MiningService.generateToAddress,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }
}
