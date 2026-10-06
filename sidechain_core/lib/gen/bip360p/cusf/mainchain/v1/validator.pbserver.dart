//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/validator.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

import 'validator.pb.dart' as $5;
import 'validator.pbjson.dart';

export 'validator.pb.dart';

abstract class ValidatorServiceBase extends $pb.GeneratedService {
  $async.Future<$5.GetBlockHeaderInfoResponse> getBlockHeaderInfo($pb.ServerContext ctx, $5.GetBlockHeaderInfoRequest request);
  $async.Future<$5.GetBlockInfoResponse> getBlockInfo($pb.ServerContext ctx, $5.GetBlockInfoRequest request);
  $async.Future<$5.GetChainInfoResponse> getChainInfo($pb.ServerContext ctx, $5.GetChainInfoRequest request);
  $async.Future<$5.GetChainTipResponse> getChainTip($pb.ServerContext ctx, $5.GetChainTipRequest request);
  $async.Future<$5.SubscribeEventsResponse> subscribeEvents($pb.ServerContext ctx, $5.SubscribeEventsRequest request);
  $async.Future<$5.SubscribeHeaderSyncProgressResponse> subscribeHeaderSyncProgress($pb.ServerContext ctx, $5.SubscribeHeaderSyncProgressRequest request);
  $async.Future<$5.StopResponse> stop($pb.ServerContext ctx, $5.StopRequest request);

  $pb.GeneratedMessage createRequest($core.String methodName) {
    switch (methodName) {
      case 'GetBlockHeaderInfo': return $5.GetBlockHeaderInfoRequest();
      case 'GetBlockInfo': return $5.GetBlockInfoRequest();
      case 'GetChainInfo': return $5.GetChainInfoRequest();
      case 'GetChainTip': return $5.GetChainTipRequest();
      case 'SubscribeEvents': return $5.SubscribeEventsRequest();
      case 'SubscribeHeaderSyncProgress': return $5.SubscribeHeaderSyncProgressRequest();
      case 'Stop': return $5.StopRequest();
      default: throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $async.Future<$pb.GeneratedMessage> handleCall($pb.ServerContext ctx, $core.String methodName, $pb.GeneratedMessage request) {
    switch (methodName) {
      case 'GetBlockHeaderInfo': return this.getBlockHeaderInfo(ctx, request as $5.GetBlockHeaderInfoRequest);
      case 'GetBlockInfo': return this.getBlockInfo(ctx, request as $5.GetBlockInfoRequest);
      case 'GetChainInfo': return this.getChainInfo(ctx, request as $5.GetChainInfoRequest);
      case 'GetChainTip': return this.getChainTip(ctx, request as $5.GetChainTipRequest);
      case 'SubscribeEvents': return this.subscribeEvents(ctx, request as $5.SubscribeEventsRequest);
      case 'SubscribeHeaderSyncProgress': return this.subscribeHeaderSyncProgress(ctx, request as $5.SubscribeHeaderSyncProgressRequest);
      case 'Stop': return this.stop(ctx, request as $5.StopRequest);
      default: throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $core.Map<$core.String, $core.dynamic> get $json => ValidatorServiceBase$json;
  $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> get $messageJson => ValidatorServiceBase$messageJson;
}

