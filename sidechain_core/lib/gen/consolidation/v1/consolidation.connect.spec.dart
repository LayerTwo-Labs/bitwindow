//
//  Generated code. Do not modify.
//  source: consolidation/v1/consolidation.proto
//

import "package:connectrpc/connect.dart" as connect;

import "consolidation.pb.dart" as consolidationv1consolidation;

import "package:protobuf/well_known_types/google/protobuf/empty.pb.dart" as googleprotobufempty;

/// Keeps the runs of a consolidation, so an app restart loses no run and no
/// frozen coin. A run and the freeze marks of its coins change together.
abstract final class ConsolidationService {
  /// Fully-qualified name of the ConsolidationService service.
  static const name = 'consolidation.v1.ConsolidationService';

  static const listRuns = connect.Spec(
    '/$name/ListRuns',
    connect.StreamType.unary,
    consolidationv1consolidation.ListRunsRequest.new,
    consolidationv1consolidation.ListRunsResponse.new,
  );

  /// Drops the runs of the wallet and starts new ones. Fails while a run of the
  /// wallet holds frozen coins.
  static const replaceRuns = connect.Spec(
    '/$name/ReplaceRuns',
    connect.StreamType.unary,
    consolidationv1consolidation.ReplaceRunsRequest.new,
    consolidationv1consolidation.ReplaceRunsResponse.new,
  );

  /// Fails with NotFound when this network holds no run with that id.
  static const saveRun = connect.Spec(
    '/$name/SaveRun',
    connect.StreamType.unary,
    consolidationv1consolidation.SaveRunRequest.new,
    googleprotobufempty.Empty.new,
  );
}
