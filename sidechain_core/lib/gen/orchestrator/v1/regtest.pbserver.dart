// This is a generated file - do not edit.
//
// Generated from orchestrator/v1/regtest.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

import 'regtest.pb.dart' as $0;
import 'regtest.pbjson.dart';

export 'regtest.pb.dart';

abstract class RegtestServiceBase extends $pb.GeneratedService {
  $async.Future<$0.ResetRegtestResponse> resetRegtest($pb.ServerContext ctx, $0.ResetRegtestRequest request);
  $async.Future<$0.BtcGuestStatus> getBtcGuest($pb.ServerContext ctx, $0.BtcGuestRequest request);
  $async.Future<$0.BtcGuestStatus> startBtcGuest($pb.ServerContext ctx, $0.BtcGuestRequest request);
  $async.Future<$0.BtcGuestStatus> mineBtcGuest($pb.ServerContext ctx, $0.BtcGuestRequest request);
  $async.Future<$0.BtcGuestStatus> reorgBtcGuest($pb.ServerContext ctx, $0.BtcGuestRequest request);

  $pb.GeneratedMessage createRequest($core.String methodName) {
    switch (methodName) {
      case 'ResetRegtest':
        return $0.ResetRegtestRequest();
      case 'GetBtcGuest':
        return $0.BtcGuestRequest();
      case 'StartBtcGuest':
        return $0.BtcGuestRequest();
      case 'MineBtcGuest':
        return $0.BtcGuestRequest();
      case 'ReorgBtcGuest':
        return $0.BtcGuestRequest();
      default:
        throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $async.Future<$pb.GeneratedMessage> handleCall(
      $pb.ServerContext ctx, $core.String methodName, $pb.GeneratedMessage request) {
    switch (methodName) {
      case 'ResetRegtest':
        return resetRegtest(ctx, request as $0.ResetRegtestRequest);
      case 'GetBtcGuest':
        return getBtcGuest(ctx, request as $0.BtcGuestRequest);
      case 'StartBtcGuest':
        return startBtcGuest(ctx, request as $0.BtcGuestRequest);
      case 'MineBtcGuest':
        return mineBtcGuest(ctx, request as $0.BtcGuestRequest);
      case 'ReorgBtcGuest':
        return reorgBtcGuest(ctx, request as $0.BtcGuestRequest);
      default:
        throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $core.Map<$core.String, $core.dynamic> get $json => RegtestServiceBase$json;
  $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> get $messageJson => RegtestServiceBase$messageJson;
}
