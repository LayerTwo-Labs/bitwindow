//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/mining.proto
//

import "package:connectrpc/connect.dart" as connect;

import "mining.pb.dart" as cusfmainchainv1mining;

abstract final class MiningService {
  /// Fully-qualified name of the MiningService service.
  static const name = 'cusf.mainchain.v1.MiningService';

  /// Mine blocks immediately to a specified address, returning the hashes of
  /// the mined blocks. Analogous to Bitcoin Core's `generatetoaddress` RPC.
  /// The ACK policy for sidechain proposals is the persisted block producer
  /// policy (see BlockProducerService.SetSidechainAck / SetAckAllProposals).
  /// Requires the enforcer's own block template server
  /// (`--enable-mempool --enable-block-template-server`).
  /// On signet, the Bitcoin Core node's wallet signs each block, so it must be
  /// able to solve the signet challenge.
  static const generateToAddress = connect.Spec(
    '/$name/GenerateToAddress',
    connect.StreamType.unary,
    cusfmainchainv1mining.GenerateToAddressRequest.new,
    cusfmainchainv1mining.GenerateToAddressResponse.new,
  );
}
