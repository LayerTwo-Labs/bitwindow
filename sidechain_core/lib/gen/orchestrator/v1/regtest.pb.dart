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

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

class ResetRegtestRequest extends $pb.GeneratedMessage {
  factory ResetRegtestRequest() => ResetRegtestRequest._();

  ResetRegtestRequest._();

  factory ResetRegtestRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ResetRegtestRequest()..mergeFromBuffer(data, registry);
  factory ResetRegtestRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ResetRegtestRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ResetRegtestRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'orchestrator.v1'),
      createEmptyInstance: ResetRegtestRequest.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResetRegtestRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResetRegtestRequest copyWith(void Function(ResetRegtestRequest) updates) =>
      super.copyWith((message) => updates(message as ResetRegtestRequest)) as ResetRegtestRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ResetRegtestRequest() / ResetRegtestRequest.new instead')
  static ResetRegtestRequest create() => ResetRegtestRequest._();
  static $pb.GeneratedMessage $_createMessage() => ResetRegtestRequest._();
  @$core.override
  ResetRegtestRequest createEmptyInstance() => ResetRegtestRequest._();
  @$core.pragma('dart2js:noInline')
  static ResetRegtestRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ResetRegtestRequest>(ResetRegtestRequest.$_createMessage);
  static ResetRegtestRequest? _defaultInstance;
}

class ResetRegtestResponse extends $pb.GeneratedMessage {
  factory ResetRegtestResponse({
    $core.String? message,
    $core.String? error,
  }) {
    final result = ResetRegtestResponse._();
    if (message != null) result.message = message;
    if (error != null) result.error = error;
    return result;
  }

  ResetRegtestResponse._();

  factory ResetRegtestResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ResetRegtestResponse()..mergeFromBuffer(data, registry);
  factory ResetRegtestResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ResetRegtestResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ResetRegtestResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'orchestrator.v1'),
      createEmptyInstance: ResetRegtestResponse.$_createMessage)
    ..aOS(1, _omitFieldNames ? '' : 'message')
    ..aOS(2, _omitFieldNames ? '' : 'error')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResetRegtestResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ResetRegtestResponse copyWith(void Function(ResetRegtestResponse) updates) =>
      super.copyWith((message) => updates(message as ResetRegtestResponse)) as ResetRegtestResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ResetRegtestResponse() / ResetRegtestResponse.new instead')
  static ResetRegtestResponse create() => ResetRegtestResponse._();
  static $pb.GeneratedMessage $_createMessage() => ResetRegtestResponse._();
  @$core.override
  ResetRegtestResponse createEmptyInstance() => ResetRegtestResponse._();
  @$core.pragma('dart2js:noInline')
  static ResetRegtestResponse getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ResetRegtestResponse>(ResetRegtestResponse.$_createMessage);
  static ResetRegtestResponse? _defaultInstance;

  /// One step of the reset.
  @$pb.TagNumber(1)
  $core.String get message => $_getSZ(0);
  @$pb.TagNumber(1)
  set message($core.String value) => $_setString(0, value);
  @$pb.TagNumber(1)
  $core.bool hasMessage() => $_has(0);
  @$pb.TagNumber(1)
  void clearMessage() => $_clearField(1);

  /// Why the step failed. Empty on success.
  @$pb.TagNumber(2)
  $core.String get error => $_getSZ(1);
  @$pb.TagNumber(2)
  set error($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasError() => $_has(1);
  @$pb.TagNumber(2)
  void clearError() => $_clearField(2);
}

class BtcGuestRequest extends $pb.GeneratedMessage {
  factory BtcGuestRequest({
    $core.int? blocks,
    $core.int? depth,
  }) {
    final result = BtcGuestRequest._();
    if (blocks != null) result.blocks = blocks;
    if (depth != null) result.depth = depth;
    return result;
  }

  BtcGuestRequest._();

  factory BtcGuestRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      BtcGuestRequest()..mergeFromBuffer(data, registry);
  factory BtcGuestRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      BtcGuestRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'BtcGuestRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'orchestrator.v1'),
      createEmptyInstance: BtcGuestRequest.$_createMessage)
    ..aI(1, _omitFieldNames ? '' : 'blocks')
    ..aI(2, _omitFieldNames ? '' : 'depth')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  BtcGuestRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  BtcGuestRequest copyWith(void Function(BtcGuestRequest) updates) =>
      super.copyWith((message) => updates(message as BtcGuestRequest)) as BtcGuestRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use BtcGuestRequest() / BtcGuestRequest.new instead')
  static BtcGuestRequest create() => BtcGuestRequest._();
  static $pb.GeneratedMessage $_createMessage() => BtcGuestRequest._();
  @$core.override
  BtcGuestRequest createEmptyInstance() => BtcGuestRequest._();
  @$core.pragma('dart2js:noInline')
  static BtcGuestRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<BtcGuestRequest>(BtcGuestRequest.$_createMessage);
  static BtcGuestRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get blocks => $_getIZ(0);
  @$pb.TagNumber(1)
  set blocks($core.int value) => $_setSignedInt32(0, value);
  @$pb.TagNumber(1)
  $core.bool hasBlocks() => $_has(0);
  @$pb.TagNumber(1)
  void clearBlocks() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.int get depth => $_getIZ(1);
  @$pb.TagNumber(2)
  set depth($core.int value) => $_setSignedInt32(1, value);
  @$pb.TagNumber(2)
  $core.bool hasDepth() => $_has(1);
  @$pb.TagNumber(2)
  void clearDepth() => $_clearField(2);
}

class BtcGuestStatus extends $pb.GeneratedMessage {
  factory BtcGuestStatus({
    $core.bool? configured,
    $core.bool? running,
    $fixnum.Int64? height,
    $core.String? tipHash,
    $core.String? rpcUrl,
    $core.String? datadir,
    $core.String? error,
    $core.String? oldTipHash,
  }) {
    final result = BtcGuestStatus._();
    if (configured != null) result.configured = configured;
    if (running != null) result.running = running;
    if (height != null) result.height = height;
    if (tipHash != null) result.tipHash = tipHash;
    if (rpcUrl != null) result.rpcUrl = rpcUrl;
    if (datadir != null) result.datadir = datadir;
    if (error != null) result.error = error;
    if (oldTipHash != null) result.oldTipHash = oldTipHash;
    return result;
  }

  BtcGuestStatus._();

  factory BtcGuestStatus.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      BtcGuestStatus()..mergeFromBuffer(data, registry);
  factory BtcGuestStatus.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      BtcGuestStatus()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'BtcGuestStatus',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'orchestrator.v1'),
      createEmptyInstance: BtcGuestStatus.$_createMessage)
    ..aOB(1, _omitFieldNames ? '' : 'configured')
    ..aOB(2, _omitFieldNames ? '' : 'running')
    ..aInt64(3, _omitFieldNames ? '' : 'height')
    ..aOS(4, _omitFieldNames ? '' : 'tipHash')
    ..aOS(5, _omitFieldNames ? '' : 'rpcUrl')
    ..aOS(6, _omitFieldNames ? '' : 'datadir')
    ..aOS(7, _omitFieldNames ? '' : 'error')
    ..aOS(8, _omitFieldNames ? '' : 'oldTipHash')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  BtcGuestStatus clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  BtcGuestStatus copyWith(void Function(BtcGuestStatus) updates) =>
      super.copyWith((message) => updates(message as BtcGuestStatus)) as BtcGuestStatus;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use BtcGuestStatus() / BtcGuestStatus.new instead')
  static BtcGuestStatus create() => BtcGuestStatus._();
  static $pb.GeneratedMessage $_createMessage() => BtcGuestStatus._();
  @$core.override
  BtcGuestStatus createEmptyInstance() => BtcGuestStatus._();
  @$core.pragma('dart2js:noInline')
  static BtcGuestStatus getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<BtcGuestStatus>(BtcGuestStatus.$_createMessage);
  static BtcGuestStatus? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get configured => $_getBF(0);
  @$pb.TagNumber(1)
  set configured($core.bool value) => $_setBool(0, value);
  @$pb.TagNumber(1)
  $core.bool hasConfigured() => $_has(0);
  @$pb.TagNumber(1)
  void clearConfigured() => $_clearField(1);

  @$pb.TagNumber(2)
  $core.bool get running => $_getBF(1);
  @$pb.TagNumber(2)
  set running($core.bool value) => $_setBool(1, value);
  @$pb.TagNumber(2)
  $core.bool hasRunning() => $_has(1);
  @$pb.TagNumber(2)
  void clearRunning() => $_clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get height => $_getI64(2);
  @$pb.TagNumber(3)
  set height($fixnum.Int64 value) => $_setInt64(2, value);
  @$pb.TagNumber(3)
  $core.bool hasHeight() => $_has(2);
  @$pb.TagNumber(3)
  void clearHeight() => $_clearField(3);

  @$pb.TagNumber(4)
  $core.String get tipHash => $_getSZ(3);
  @$pb.TagNumber(4)
  set tipHash($core.String value) => $_setString(3, value);
  @$pb.TagNumber(4)
  $core.bool hasTipHash() => $_has(3);
  @$pb.TagNumber(4)
  void clearTipHash() => $_clearField(4);

  @$pb.TagNumber(5)
  $core.String get rpcUrl => $_getSZ(4);
  @$pb.TagNumber(5)
  set rpcUrl($core.String value) => $_setString(4, value);
  @$pb.TagNumber(5)
  $core.bool hasRpcUrl() => $_has(4);
  @$pb.TagNumber(5)
  void clearRpcUrl() => $_clearField(5);

  @$pb.TagNumber(6)
  $core.String get datadir => $_getSZ(5);
  @$pb.TagNumber(6)
  set datadir($core.String value) => $_setString(5, value);
  @$pb.TagNumber(6)
  $core.bool hasDatadir() => $_has(5);
  @$pb.TagNumber(6)
  void clearDatadir() => $_clearField(6);

  @$pb.TagNumber(7)
  $core.String get error => $_getSZ(6);
  @$pb.TagNumber(7)
  set error($core.String value) => $_setString(6, value);
  @$pb.TagNumber(7)
  $core.bool hasError() => $_has(6);
  @$pb.TagNumber(7)
  void clearError() => $_clearField(7);

  /// The tip a reorg replaced.
  @$pb.TagNumber(8)
  $core.String get oldTipHash => $_getSZ(7);
  @$pb.TagNumber(8)
  set oldTipHash($core.String value) => $_setString(7, value);
  @$pb.TagNumber(8)
  $core.bool hasOldTipHash() => $_has(7);
  @$pb.TagNumber(8)
  void clearOldTipHash() => $_clearField(8);
}

class RegtestServiceApi {
  final $pb.RpcClient _client;

  RegtestServiceApi(this._client);

  /// Delete the regtest chain and start again at block 0. Stops the sidechains,
  /// the enforcer and Bitcoin Core, deletes their regtest data, then starts Core
  /// and the enforcer. Fails on any network but regtest. Streams one message
  /// per step.
  $async.Future<ResetRegtestResponse> resetRegtest($pb.ClientContext? ctx, ResetRegtestRequest request) =>
      _client.invoke<ResetRegtestResponse>(ctx, 'RegtestService', 'ResetRegtest', request, ResetRegtestResponse());

  /// The BTC guest: a stock Bitcoin Core regtest node CoinShift tracks by headers.
  /// GetBtcGuest always answers (configured=false when off). The others need a configured
  /// guest on regtest; otherwise FAILED_PRECONDITION.
  $async.Future<BtcGuestStatus> getBtcGuest($pb.ClientContext? ctx, BtcGuestRequest request) =>
      _client.invoke<BtcGuestStatus>(ctx, 'RegtestService', 'GetBtcGuest', request, BtcGuestStatus());

  $async.Future<BtcGuestStatus> startBtcGuest($pb.ClientContext? ctx, BtcGuestRequest request) =>
      _client.invoke<BtcGuestStatus>(ctx, 'RegtestService', 'StartBtcGuest', request, BtcGuestStatus());

  /// Mines `blocks` blocks on the guest.
  $async.Future<BtcGuestStatus> mineBtcGuest($pb.ClientContext? ctx, BtcGuestRequest request) =>
      _client.invoke<BtcGuestStatus>(ctx, 'RegtestService', 'MineBtcGuest', request, BtcGuestStatus());

  /// Invalidates the last `depth` blocks and mines `blocks` (> depth), so the new branch has more work.
  $async.Future<BtcGuestStatus> reorgBtcGuest($pb.ClientContext? ctx, BtcGuestRequest request) =>
      _client.invoke<BtcGuestStatus>(ctx, 'RegtestService', 'ReorgBtcGuest', request, BtcGuestStatus());
}

const $core.bool _omitFieldNames = $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames = $core.bool.fromEnvironment('protobuf.omit_message_names');
