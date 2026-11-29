//
//  Generated code. Do not modify.
//  source: consolidation/v1/consolidation.proto
//

import "package:connectrpc/connect.dart" as connect;

import "consolidation.pb.dart" as consolidationv1consolidation;
import "consolidation.connect.spec.dart" as specs;

import "package:protobuf/well_known_types/google/protobuf/empty.pb.dart" as googleprotobufempty;

/// Keeps the runs of a consolidation, so an app restart loses no run and no
/// frozen coin. A run and the freeze marks of its coins change together.
extension type ConsolidationServiceClient(connect.Transport _transport) {
  Future<consolidationv1consolidation.ListRunsResponse> listRuns(
    consolidationv1consolidation.ListRunsRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.ConsolidationService.listRuns,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Drops the runs of the wallet and starts new ones. Fails while a run of the
  /// wallet holds frozen coins.
  Future<consolidationv1consolidation.ReplaceRunsResponse> replaceRuns(
    consolidationv1consolidation.ReplaceRunsRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.ConsolidationService.replaceRuns,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Fails with NotFound when this network holds no run with that id.
  Future<googleprotobufempty.Empty> saveRun(
    consolidationv1consolidation.SaveRunRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.ConsolidationService.saveRun,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }
}
