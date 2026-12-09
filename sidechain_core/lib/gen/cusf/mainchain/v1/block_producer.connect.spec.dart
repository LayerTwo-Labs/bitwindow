//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/block_producer.proto
//

import "package:connectrpc/connect.dart" as connect;

import "block_producer.pb.dart" as cusfmainchainv1block_producer;

/// Manages drivechain policies for voting on sidechain proposals and withdrawal
/// bundles.
abstract final class BlockProducerService {
  /// Fully-qualified name of the BlockProducerService service.
  static const name = 'cusf.mainchain.v1.BlockProducerService';

  /// Create a new sidechain proposal (M1 in BIP300) and persist to the local
  /// database for further processing.
  /// Sidechain proposals must be included in the coinbase transaction of a
  /// newly mined block, so this proposal is not active until a new block has
  /// been generated.
  /// Returns a stream of (non-)confirmation events for the sidechain proposal.
  static const createSidechainProposal = connect.Spec(
    '/$name/CreateSidechainProposal',
    connect.StreamType.server,
    cusfmainchainv1block_producer.CreateSidechainProposalRequest.new,
    cusfmainchainv1block_producer.CreateSidechainProposalResponse.new,
  );

  /// Unary variant of `CreateSidechainProposal`. Creates a new sidechain
  /// proposal (M1 in BIP300) and persists it to the local database for further
  /// processing, returning immediately once the proposal has been created.
  static const submitSidechainProposal = connect.Spec(
    '/$name/SubmitSidechainProposal',
    connect.StreamType.unary,
    cusfmainchainv1block_producer.SubmitSidechainProposalRequest.new,
    cusfmainchainv1block_producer.SubmitSidechainProposalResponse.new,
  );

  /// Toggle ACK or NACK policy for a specific sidechain proposal. Redundant for
  /// proposals `SetAckAllProposals` already covers.
  static const setSidechainAck = connect.Spec(
    '/$name/SetSidechainAck',
    connect.StreamType.unary,
    cusfmainchainv1block_producer.SetSidechainAckRequest.new,
    cusfmainchainv1block_producer.SetSidechainAckResponse.new,
  );

  /// Set which sidechain proposals are ACKed without an explicit
  /// `SetSidechainAck`.
  static const setAckAllProposals = connect.Spec(
    '/$name/SetAckAllProposals',
    connect.StreamType.unary,
    cusfmainchainv1block_producer.SetAckAllProposalsRequest.new,
    cusfmainchainv1block_producer.SetAckAllProposalsResponse.new,
  );

  /// Toggle ACK or NACK for a specific pending withdrawal bundle. An ACKed
  /// bundle is upvoted whatever `SetWithdrawalBundlePolicy` says, and is the
  /// only way to back a bundle under `WITHDRAWAL_BUNDLE_POLICY_NONE`. The ACK
  /// is kept until NACKed, and votes only while the bundle is pending: a reorg
  /// can make a settled bundle pending again.
  static const setWithdrawalBundleAck = connect.Spec(
    '/$name/SetWithdrawalBundleAck',
    connect.StreamType.unary,
    cusfmainchainv1block_producer.SetWithdrawalBundleAckRequest.new,
    cusfmainchainv1block_producer.SetWithdrawalBundleAckResponse.new,
  );

  /// Set which pending withdrawal bundles are upvoted without an explicit
  /// `SetWithdrawalBundleAck`.
  static const setWithdrawalBundlePolicy = connect.Spec(
    '/$name/SetWithdrawalBundlePolicy',
    connect.StreamType.unary,
    cusfmainchainv1block_producer.SetWithdrawalBundlePolicyRequest.new,
    cusfmainchainv1block_producer.SetWithdrawalBundlePolicyResponse.new,
  );

  /// Store a withdrawal bundle so the block producer proposes it (M3). A bundle
  /// reaches only the block producer database, so a sidechain with no mainchain
  /// wallet still proposes one.
  static const proposeWithdrawalBundle = connect.Spec(
    '/$name/ProposeWithdrawalBundle',
    connect.StreamType.unary,
    cusfmainchainv1block_producer.ProposeWithdrawalBundleRequest.new,
    cusfmainchainv1block_producer.ProposeWithdrawalBundleResponse.new,
    idempotency: connect.Idempotency.idempotent,
  );

  /// Block-producer / operator state that is not (yet) reflected on-chain:
  /// sidechain proposals authored here but not yet mined into a coinbase, plus
  /// the ACK policy. Complements ValidatorService.GetSidechainProposals, which
  /// only reports proposals already on the chain.
  static const getBlockProducerState = connect.Spec(
    '/$name/GetBlockProducerState',
    connect.StreamType.unary,
    cusfmainchainv1block_producer.GetBlockProducerStateRequest.new,
    cusfmainchainv1block_producer.GetBlockProducerStateResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );
}
