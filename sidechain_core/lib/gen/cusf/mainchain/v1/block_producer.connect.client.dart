//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/block_producer.proto
//

import "package:connectrpc/connect.dart" as connect;

import "block_producer.pb.dart" as cusfmainchainv1block_producer;
import "block_producer.connect.spec.dart" as specs;

/// Manages drivechain policies for voting on sidechain proposals and withdrawal
/// bundles.
extension type BlockProducerServiceClient(connect.Transport _transport) {
  /// Create a new sidechain proposal (M1 in BIP300) and persist to the local
  /// database for further processing.
  /// Sidechain proposals must be included in the coinbase transaction of a
  /// newly mined block, so this proposal is not active until a new block has
  /// been generated.
  /// Returns a stream of (non-)confirmation events for the sidechain proposal.
  Stream<cusfmainchainv1block_producer.CreateSidechainProposalResponse> createSidechainProposal(
    cusfmainchainv1block_producer.CreateSidechainProposalRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).server(
      specs.BlockProducerService.createSidechainProposal,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Unary variant of `CreateSidechainProposal`. Creates a new sidechain
  /// proposal (M1 in BIP300) and persists it to the local database for further
  /// processing, returning immediately once the proposal has been created.
  Future<cusfmainchainv1block_producer.SubmitSidechainProposalResponse> submitSidechainProposal(
    cusfmainchainv1block_producer.SubmitSidechainProposalRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.BlockProducerService.submitSidechainProposal,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Toggle ACK or NACK policy for a specific sidechain proposal. Redundant for
  /// proposals `SetAckAllProposals` already covers.
  Future<cusfmainchainv1block_producer.SetSidechainAckResponse> setSidechainAck(
    cusfmainchainv1block_producer.SetSidechainAckRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.BlockProducerService.setSidechainAck,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Set which sidechain proposals are ACKed without an explicit
  /// `SetSidechainAck`.
  Future<cusfmainchainv1block_producer.SetAckAllProposalsResponse> setAckAllProposals(
    cusfmainchainv1block_producer.SetAckAllProposalsRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.BlockProducerService.setAckAllProposals,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Toggle ACK or NACK for a specific pending withdrawal bundle. An ACKed
  /// bundle is upvoted whatever `SetWithdrawalBundlePolicy` says, and is the
  /// only way to back a bundle under `WITHDRAWAL_BUNDLE_POLICY_NONE`. The ACK
  /// is kept until NACKed, and votes only while the bundle is pending: a reorg
  /// can make a settled bundle pending again.
  Future<cusfmainchainv1block_producer.SetWithdrawalBundleAckResponse> setWithdrawalBundleAck(
    cusfmainchainv1block_producer.SetWithdrawalBundleAckRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.BlockProducerService.setWithdrawalBundleAck,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Set which pending withdrawal bundles are upvoted without an explicit
  /// `SetWithdrawalBundleAck`.
  Future<cusfmainchainv1block_producer.SetWithdrawalBundlePolicyResponse> setWithdrawalBundlePolicy(
    cusfmainchainv1block_producer.SetWithdrawalBundlePolicyRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.BlockProducerService.setWithdrawalBundlePolicy,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Store a withdrawal bundle so the block producer proposes it (M3). A bundle
  /// reaches only the block producer database, so a sidechain with no mainchain
  /// wallet still proposes one.
  Future<cusfmainchainv1block_producer.ProposeWithdrawalBundleResponse> proposeWithdrawalBundle(
    cusfmainchainv1block_producer.ProposeWithdrawalBundleRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.BlockProducerService.proposeWithdrawalBundle,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Block-producer / operator state that is not (yet) reflected on-chain:
  /// sidechain proposals authored here but not yet mined into a coinbase, plus
  /// the ACK policy. Complements ValidatorService.GetSidechainProposals, which
  /// only reports proposals already on the chain.
  Future<cusfmainchainv1block_producer.GetBlockProducerStateResponse> getBlockProducerState(
    cusfmainchainv1block_producer.GetBlockProducerStateRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.BlockProducerService.getBlockProducerState,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }
}
