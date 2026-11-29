// This is a generated file - do not edit.
//
// Generated from consolidation/v1/consolidation.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;
import 'package:protobuf/well_known_types/google/protobuf/empty.pb.dart' as $0;

import 'consolidation.pb.dart' as $1;
import 'consolidation.pbjson.dart';

export 'consolidation.pb.dart';

abstract class ConsolidationServiceBase extends $pb.GeneratedService {
  $async.Future<$1.ListRunsResponse> listRuns($pb.ServerContext ctx, $1.ListRunsRequest request);
  $async.Future<$1.ReplaceRunsResponse> replaceRuns($pb.ServerContext ctx, $1.ReplaceRunsRequest request);
  $async.Future<$0.Empty> saveRun($pb.ServerContext ctx, $1.SaveRunRequest request);

  $pb.GeneratedMessage createRequest($core.String methodName) {
    switch (methodName) {
      case 'ListRuns':
        return $1.ListRunsRequest();
      case 'ReplaceRuns':
        return $1.ReplaceRunsRequest();
      case 'SaveRun':
        return $1.SaveRunRequest();
      default:
        throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $async.Future<$pb.GeneratedMessage> handleCall(
      $pb.ServerContext ctx, $core.String methodName, $pb.GeneratedMessage request) {
    switch (methodName) {
      case 'ListRuns':
        return listRuns(ctx, request as $1.ListRunsRequest);
      case 'ReplaceRuns':
        return replaceRuns(ctx, request as $1.ReplaceRunsRequest);
      case 'SaveRun':
        return saveRun(ctx, request as $1.SaveRunRequest);
      default:
        throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $core.Map<$core.String, $core.dynamic> get $json => ConsolidationServiceBase$json;
  $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> get $messageJson =>
      ConsolidationServiceBase$messageJson;
}
