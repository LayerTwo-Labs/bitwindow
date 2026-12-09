// This is a generated file - do not edit.
//
// Generated from cusf/mainchain/v1/block_producer.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

import 'block_producer.pb.dart' as $3;
import 'block_producer.pbjson.dart';

export 'block_producer.pb.dart';

abstract class BlockProducerServiceBase extends $pb.GeneratedService {
  $async.Future<$3.CreateSidechainProposalResponse> createSidechainProposal(
      $pb.ServerContext ctx, $3.CreateSidechainProposalRequest request);
  $async.Future<$3.SubmitSidechainProposalResponse> submitSidechainProposal(
      $pb.ServerContext ctx, $3.SubmitSidechainProposalRequest request);
  $async.Future<$3.SetSidechainAckResponse> setSidechainAck($pb.ServerContext ctx, $3.SetSidechainAckRequest request);
  $async.Future<$3.SetAckAllProposalsResponse> setAckAllProposals(
      $pb.ServerContext ctx, $3.SetAckAllProposalsRequest request);
  $async.Future<$3.SetWithdrawalBundleAckResponse> setWithdrawalBundleAck(
      $pb.ServerContext ctx, $3.SetWithdrawalBundleAckRequest request);
  $async.Future<$3.SetWithdrawalBundlePolicyResponse> setWithdrawalBundlePolicy(
      $pb.ServerContext ctx, $3.SetWithdrawalBundlePolicyRequest request);
  $async.Future<$3.ProposeWithdrawalBundleResponse> proposeWithdrawalBundle(
      $pb.ServerContext ctx, $3.ProposeWithdrawalBundleRequest request);
  $async.Future<$3.GetBlockProducerStateResponse> getBlockProducerState(
      $pb.ServerContext ctx, $3.GetBlockProducerStateRequest request);

  $pb.GeneratedMessage createRequest($core.String methodName) {
    switch (methodName) {
      case 'CreateSidechainProposal':
        return $3.CreateSidechainProposalRequest();
      case 'SubmitSidechainProposal':
        return $3.SubmitSidechainProposalRequest();
      case 'SetSidechainAck':
        return $3.SetSidechainAckRequest();
      case 'SetAckAllProposals':
        return $3.SetAckAllProposalsRequest();
      case 'SetWithdrawalBundleAck':
        return $3.SetWithdrawalBundleAckRequest();
      case 'SetWithdrawalBundlePolicy':
        return $3.SetWithdrawalBundlePolicyRequest();
      case 'ProposeWithdrawalBundle':
        return $3.ProposeWithdrawalBundleRequest();
      case 'GetBlockProducerState':
        return $3.GetBlockProducerStateRequest();
      default:
        throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $async.Future<$pb.GeneratedMessage> handleCall(
      $pb.ServerContext ctx, $core.String methodName, $pb.GeneratedMessage request) {
    switch (methodName) {
      case 'CreateSidechainProposal':
        return createSidechainProposal(ctx, request as $3.CreateSidechainProposalRequest);
      case 'SubmitSidechainProposal':
        return submitSidechainProposal(ctx, request as $3.SubmitSidechainProposalRequest);
      case 'SetSidechainAck':
        return setSidechainAck(ctx, request as $3.SetSidechainAckRequest);
      case 'SetAckAllProposals':
        return setAckAllProposals(ctx, request as $3.SetAckAllProposalsRequest);
      case 'SetWithdrawalBundleAck':
        return setWithdrawalBundleAck(ctx, request as $3.SetWithdrawalBundleAckRequest);
      case 'SetWithdrawalBundlePolicy':
        return setWithdrawalBundlePolicy(ctx, request as $3.SetWithdrawalBundlePolicyRequest);
      case 'ProposeWithdrawalBundle':
        return proposeWithdrawalBundle(ctx, request as $3.ProposeWithdrawalBundleRequest);
      case 'GetBlockProducerState':
        return getBlockProducerState(ctx, request as $3.GetBlockProducerStateRequest);
      default:
        throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $core.Map<$core.String, $core.dynamic> get $json => BlockProducerServiceBase$json;
  $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> get $messageJson =>
      BlockProducerServiceBase$messageJson;
}
