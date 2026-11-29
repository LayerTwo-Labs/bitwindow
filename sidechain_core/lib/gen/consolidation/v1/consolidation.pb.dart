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

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;
import 'package:protobuf/well_known_types/google/protobuf/empty.pb.dart' as $0;

import 'consolidation.pbenum.dart';

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'consolidation.pbenum.dart';

class Run extends $pb.GeneratedMessage {
  factory Run({
    $core.String? id,
    $core.Iterable<$core.String>? outpoints,
    RunStatus? status,
    $fixnum.Int64? vbytes,
    $fixnum.Int64? outputSats,
    $core.String? txid,
    $core.String? error,
    $core.bool? coinsFrozen,
    $core.String? address,
  }) {
    final result = Run._();
    if (id != null) result.id = id;
    if (outpoints != null) result.outpoints.addAll(outpoints);
    if (status != null) result.status = status;
    if (vbytes != null) result.vbytes = vbytes;
    if (outputSats != null) result.outputSats = outputSats;
    if (txid != null) result.txid = txid;
    if (error != null) result.error = error;
    if (coinsFrozen != null) result.coinsFrozen = coinsFrozen;
    if (address != null) result.address = address;
    return result;
  }

  Run._();

  factory Run.fromBuffer($core.List<$core.int> data, [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Run()..mergeFromBuffer(data, registry);
  factory Run.fromJson($core.String json, [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      Run()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'Run',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'consolidation.v1'),
      createEmptyInstance: Run.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'id')
    ..pPS(2, _omitFieldNames ? '' : 'outpoints')
    ..aE<RunStatus>(3, _omitFieldNames ? '' : 'status', enumValues: RunStatus.values)
    ..aInt64(4, _omitFieldNames ? '' : 'vbytes')
    ..aInt64(5, _omitFieldNames ? '' : 'outputSats')
    ..aOS(6, _omitFieldNames ? '' : 'txid')
    ..aOS(7, _omitFieldNames ? '' : 'error')
    ..aOB(8, _omitFieldNames ? '' : 'coinsFrozen')
    ..aOS(9, _omitFieldNames ? '' : 'address')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Run clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  Run copyWith(void Function(Run) updates) => super.copyWith((message) => updates(message as Run)) as Run;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use Run() / Run.new instead')
  static Run create() => Run._();
  static $pb.GeneratedMessage $_createMessage() => Run._();
  @$core.override
  Run createEmptyInstance() => Run._();
  @$core.pragma('dart2js:noInline')
  static Run getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Run>(Run.$_createMessage);
  static Run? _defaultInstance;

  /// Server-generated.
  @$pb.TagNumber(1)
  $core.String get id => $_getSZ(0);
  @$pb.TagNumber(1)
  set id($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasId() => $_has(0);
  @$pb.TagNumber(1)
  void clearId() => $_clearField(1);

  /// The coins the run spends, as txid:vout. SaveRun ignores them.
  @$pb.TagNumber(2)
  $pb.PbList<$core.String> get outpoints => $_getList(1);

  @$pb.TagNumber(3)
  RunStatus get status => $_getN(2);
  @$pb.TagNumber(3)
  set status(RunStatus value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasStatus() => $_has(2);
  @$pb.TagNumber(3)
  void clearStatus() => $_clearField(3);

  @$pb.TagNumber(4)
  $fixnum.Int64 get vbytes => $_getI64(3);
  @$pb.TagNumber(4)
  set vbytes($fixnum.Int64 value) => $_setInt64(3, value);
  @$pb.TagNumber(4)
  $core.bool hasVbytes() => $_has(3);
  @$pb.TagNumber(4)
  void clearVbytes() => $_clearField(4);

  @$pb.TagNumber(5)
  $fixnum.Int64 get outputSats => $_getI64(4);
  @$pb.TagNumber(5)
  set outputSats($fixnum.Int64 value) => $_setInt64(4, value);
  @$pb.TagNumber(5)
  $core.bool hasOutputSats() => $_has(4);
  @$pb.TagNumber(5)
  void clearOutputSats() => $_clearField(5);

  /// Set once broadcast.
  @$pb.TagNumber(6)
  $core.String get txid => $_getSZ(5);
  @$pb.TagNumber(6)
  set txid($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasTxid() => $_has(5);
  @$pb.TagNumber(6)
  void clearTxid() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get error => $_getSZ(6);
  @$pb.TagNumber(7)
  set error($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasError() => $_has(6);
  @$pb.TagNumber(7)
  void clearError() => $_clearField(7);

  /// True while the coins of the run carry a freeze mark.
  @$pb.TagNumber(8)
  $core.bool get coinsFrozen => $_getBF(7);
  @$pb.TagNumber(8)
  set coinsFrozen($core.bool value) => $_setBool(7, value);
  @$pb.TagNumber(8)
  $core.bool hasCoinsFrozen() => $_has(7);
  @$pb.TagNumber(8)
  void clearCoinsFrozen() => $_clearField(8);

  /// The wallet address the run pays to. Empty before its send.
  @$pb.TagNumber(9)
  $core.String get address => $_getSZ(8);
  @$pb.TagNumber(9)
  set address($core.String value) => $_setString(8, value);
  @$pb.TagNumber(9)
  $core.bool hasAddress() => $_has(8);
  @$pb.TagNumber(9)
  void clearAddress() => $_clearField(9);
}

class ListRunsRequest extends $pb.GeneratedMessage {
  factory ListRunsRequest({
    $core.String? walletId,
  }) {
    final result = ListRunsRequest._();
    if (walletId != null) result.walletId = walletId;
    return result;
  }

  ListRunsRequest._();

  factory ListRunsRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListRunsRequest()..mergeFromBuffer(data, registry);
  factory ListRunsRequest.fromJson($core.String json, [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListRunsRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ListRunsRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'consolidation.v1'),
      createEmptyInstance: ListRunsRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'walletId')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListRunsRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListRunsRequest copyWith(void Function(ListRunsRequest) updates) =>
      super.copyWith((message) => updates(message as ListRunsRequest)) as ListRunsRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ListRunsRequest() / ListRunsRequest.new instead')
  static ListRunsRequest create() => ListRunsRequest._();
  static $pb.GeneratedMessage $_createMessage() => ListRunsRequest._();
  @$core.override
  ListRunsRequest createEmptyInstance() => ListRunsRequest._();
  @$core.pragma('dart2js:noInline')
  static ListRunsRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ListRunsRequest>(ListRunsRequest.$_createMessage);
  static ListRunsRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get walletId => $_getSZ(0);
  @$pb.TagNumber(1)
  set walletId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasWalletId() => $_has(0);
  @$pb.TagNumber(1)
  void clearWalletId() => $_clearField(1);
}

class ListRunsResponse extends $pb.GeneratedMessage {
  factory ListRunsResponse({
    $core.Iterable<Run>? runs,
  }) {
    final result = ListRunsResponse._();
    if (runs != null) result.runs.addAll(runs);
    return result;
  }

  ListRunsResponse._();

  factory ListRunsResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListRunsResponse()..mergeFromBuffer(data, registry);
  factory ListRunsResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ListRunsResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ListRunsResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'consolidation.v1'),
      createEmptyInstance: ListRunsResponse.$_createMessage)
    ..pPM<Run>(1, _omitFieldNames ? '' : 'runs', subBuilder: Run.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListRunsResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ListRunsResponse copyWith(void Function(ListRunsResponse) updates) =>
      super.copyWith((message) => updates(message as ListRunsResponse)) as ListRunsResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ListRunsResponse() / ListRunsResponse.new instead')
  static ListRunsResponse create() => ListRunsResponse._();
  static $pb.GeneratedMessage $_createMessage() => ListRunsResponse._();
  @$core.override
  ListRunsResponse createEmptyInstance() => ListRunsResponse._();
  @$core.pragma('dart2js:noInline')
  static ListRunsResponse getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ListRunsResponse>(ListRunsResponse.$_createMessage);
  static ListRunsResponse? _defaultInstance;

  /// In plan order.
  @$pb.TagNumber(1)
  $pb.PbList<Run> get runs => $_getList(0);
}

class ReplaceRunsRequest extends $pb.GeneratedMessage {
  factory ReplaceRunsRequest({
    $core.String? walletId,
    $core.Iterable<Run>? runs,
  }) {
    final result = ReplaceRunsRequest._();
    if (walletId != null) result.walletId = walletId;
    if (runs != null) result.runs.addAll(runs);
    return result;
  }

  ReplaceRunsRequest._();

  factory ReplaceRunsRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReplaceRunsRequest()..mergeFromBuffer(data, registry);
  factory ReplaceRunsRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReplaceRunsRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ReplaceRunsRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'consolidation.v1'),
      createEmptyInstance: ReplaceRunsRequest.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'walletId')
    ..pPM<Run>(2, _omitFieldNames ? '' : 'runs', subBuilder: Run.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReplaceRunsRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReplaceRunsRequest copyWith(void Function(ReplaceRunsRequest) updates) =>
      super.copyWith((message) => updates(message as ReplaceRunsRequest)) as ReplaceRunsRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ReplaceRunsRequest() / ReplaceRunsRequest.new instead')
  static ReplaceRunsRequest create() => ReplaceRunsRequest._();
  static $pb.GeneratedMessage $_createMessage() => ReplaceRunsRequest._();
  @$core.override
  ReplaceRunsRequest createEmptyInstance() => ReplaceRunsRequest._();
  @$core.pragma('dart2js:noInline')
  static ReplaceRunsRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ReplaceRunsRequest>(ReplaceRunsRequest.$_createMessage);
  static ReplaceRunsRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get walletId => $_getSZ(0);
  @$pb.TagNumber(1)
  set walletId($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasWalletId() => $_has(0);
  @$pb.TagNumber(1)
  void clearWalletId() => $_clearField(1);

  /// In plan order. Empty drops the runs.
  @$pb.TagNumber(2)
  $pb.PbList<Run> get runs => $_getList(1);
}

class ReplaceRunsResponse extends $pb.GeneratedMessage {
  factory ReplaceRunsResponse({
    $core.Iterable<$core.String>? ids,
  }) {
    final result = ReplaceRunsResponse._();
    if (ids != null) result.ids.addAll(ids);
    return result;
  }

  ReplaceRunsResponse._();

  factory ReplaceRunsResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReplaceRunsResponse()..mergeFromBuffer(data, registry);
  factory ReplaceRunsResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ReplaceRunsResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ReplaceRunsResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'consolidation.v1'),
      createEmptyInstance: ReplaceRunsResponse.$_createMessage)
    ..pPS(1, _omitFieldNames ? '' : 'ids')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReplaceRunsResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ReplaceRunsResponse copyWith(void Function(ReplaceRunsResponse) updates) =>
      super.copyWith((message) => updates(message as ReplaceRunsResponse)) as ReplaceRunsResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ReplaceRunsResponse() / ReplaceRunsResponse.new instead')
  static ReplaceRunsResponse create() => ReplaceRunsResponse._();
  static $pb.GeneratedMessage $_createMessage() => ReplaceRunsResponse._();
  @$core.override
  ReplaceRunsResponse createEmptyInstance() => ReplaceRunsResponse._();
  @$core.pragma('dart2js:noInline')
  static ReplaceRunsResponse getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ReplaceRunsResponse>(ReplaceRunsResponse.$_createMessage);
  static ReplaceRunsResponse? _defaultInstance;

  /// The ids, in the order of the request.
  @$pb.TagNumber(1)
  $pb.PbList<$core.String> get ids => $_getList(0);
}

class SaveRunRequest extends $pb.GeneratedMessage {
  factory SaveRunRequest({
    Run? run,
  }) {
    final result = SaveRunRequest._();
    if (run != null) result.run = run;
    return result;
  }

  SaveRunRequest._();

  factory SaveRunRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SaveRunRequest()..mergeFromBuffer(data, registry);
  factory SaveRunRequest.fromJson($core.String json, [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SaveRunRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SaveRunRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'consolidation.v1'),
      createEmptyInstance: SaveRunRequest.$_createMessage)
    ..aOM<Run>(1, _omitFieldNames ? '' : 'run', subBuilder: Run.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SaveRunRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SaveRunRequest copyWith(void Function(SaveRunRequest) updates) =>
      super.copyWith((message) => updates(message as SaveRunRequest)) as SaveRunRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SaveRunRequest() / SaveRunRequest.new instead')
  static SaveRunRequest create() => SaveRunRequest._();
  static $pb.GeneratedMessage $_createMessage() => SaveRunRequest._();
  @$core.override
  SaveRunRequest createEmptyInstance() => SaveRunRequest._();
  @$core.pragma('dart2js:noInline')
  static SaveRunRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SaveRunRequest>(SaveRunRequest.$_createMessage);
  static SaveRunRequest? _defaultInstance;

  @$pb.TagNumber(1)
  Run get run => $_getN(0);
  @$pb.TagNumber(1)
  set run(Run value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasRun() => $_has(0);
  @$pb.TagNumber(1)
  void clearRun() => $_clearField(1);
  @$pb.TagNumber(1)
  Run ensureRun() => $_ensure(0);
}

/// Keeps the runs of a consolidation, so an app restart loses no run and no
/// frozen coin. A run and the freeze marks of its coins change together.
class ConsolidationServiceApi {
  final $pb.RpcClient _client;

  ConsolidationServiceApi(this._client);

  $async.Future<ListRunsResponse> listRuns($pb.ClientContext? ctx, ListRunsRequest request) =>
      _client.invoke<ListRunsResponse>(ctx, 'ConsolidationService', 'ListRuns', request, ListRunsResponse());

  /// Drops the runs of the wallet and starts new ones. Fails while a run of the
  /// wallet holds frozen coins.
  $async.Future<ReplaceRunsResponse> replaceRuns($pb.ClientContext? ctx, ReplaceRunsRequest request) =>
      _client.invoke<ReplaceRunsResponse>(ctx, 'ConsolidationService', 'ReplaceRuns', request, ReplaceRunsResponse());

  /// Fails with NotFound when this network holds no run with that id.
  $async.Future<$0.Empty> saveRun($pb.ClientContext? ctx, SaveRunRequest request) =>
      _client.invoke<$0.Empty>(ctx, 'ConsolidationService', 'SaveRun', request, $0.Empty());
}

const $core.bool _omitFieldNames = $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames = $core.bool.fromEnvironment('protobuf.omit_message_names');
