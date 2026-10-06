//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/validator.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import '../../../google/protobuf/wrappers.pb.dart' as $0;
import '../../common/v1/common.pb.dart' as $1;
import 'validator.pbenum.dart';

export 'validator.pbenum.dart';

class BlockHeaderInfo extends $pb.GeneratedMessage {
  factory BlockHeaderInfo({
    $1.ReverseHex? blockHash,
    $1.ReverseHex? prevBlockHash,
    $core.int? height,
    $1.ConsensusHex? work,
    $fixnum.Int64? timestamp,
  }) {
    final $result = create();
    if (blockHash != null) {
      $result.blockHash = blockHash;
    }
    if (prevBlockHash != null) {
      $result.prevBlockHash = prevBlockHash;
    }
    if (height != null) {
      $result.height = height;
    }
    if (work != null) {
      $result.work = work;
    }
    if (timestamp != null) {
      $result.timestamp = timestamp;
    }
    return $result;
  }
  BlockHeaderInfo._() : super();
  factory BlockHeaderInfo.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory BlockHeaderInfo.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'BlockHeaderInfo', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'blockHash', subBuilder: $1.ReverseHex.create)
    ..aOM<$1.ReverseHex>(2, _omitFieldNames ? '' : 'prevBlockHash', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'height', $pb.PbFieldType.OU3)
    ..aOM<$1.ConsensusHex>(4, _omitFieldNames ? '' : 'work', subBuilder: $1.ConsensusHex.create)
    ..a<$fixnum.Int64>(5, _omitFieldNames ? '' : 'timestamp', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  BlockHeaderInfo clone() => BlockHeaderInfo()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  BlockHeaderInfo copyWith(void Function(BlockHeaderInfo) updates) => super.copyWith((message) => updates(message as BlockHeaderInfo)) as BlockHeaderInfo;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static BlockHeaderInfo create() => BlockHeaderInfo._();
  BlockHeaderInfo createEmptyInstance() => create();
  static $pb.PbList<BlockHeaderInfo> createRepeated() => $pb.PbList<BlockHeaderInfo>();
  @$core.pragma('dart2js:noInline')
  static BlockHeaderInfo getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<BlockHeaderInfo>(create);
  static BlockHeaderInfo? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get blockHash => $_getN(0);
  @$pb.TagNumber(1)
  set blockHash($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasBlockHash() => $_has(0);
  @$pb.TagNumber(1)
  void clearBlockHash() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureBlockHash() => $_ensure(0);

  @$pb.TagNumber(2)
  $1.ReverseHex get prevBlockHash => $_getN(1);
  @$pb.TagNumber(2)
  set prevBlockHash($1.ReverseHex v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasPrevBlockHash() => $_has(1);
  @$pb.TagNumber(2)
  void clearPrevBlockHash() => clearField(2);
  @$pb.TagNumber(2)
  $1.ReverseHex ensurePrevBlockHash() => $_ensure(1);

  @$pb.TagNumber(3)
  $core.int get height => $_getIZ(2);
  @$pb.TagNumber(3)
  set height($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasHeight() => $_has(2);
  @$pb.TagNumber(3)
  void clearHeight() => clearField(3);

  /// Total work as a uint256, little-endian
  @$pb.TagNumber(4)
  $1.ConsensusHex get work => $_getN(3);
  @$pb.TagNumber(4)
  set work($1.ConsensusHex v) { setField(4, v); }
  @$pb.TagNumber(4)
  $core.bool hasWork() => $_has(3);
  @$pb.TagNumber(4)
  void clearWork() => clearField(4);
  @$pb.TagNumber(4)
  $1.ConsensusHex ensureWork() => $_ensure(3);

  /// Unix timestamp (seconds since epoch)
  @$pb.TagNumber(5)
  $fixnum.Int64 get timestamp => $_getI64(4);
  @$pb.TagNumber(5)
  set timestamp($fixnum.Int64 v) { $_setInt64(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasTimestamp() => $_has(4);
  @$pb.TagNumber(5)
  void clearTimestamp() => clearField(5);
}

/// Per-block information tracked by the enforcer beyond the raw header.
/// Field numbers 1-2 were used by a previous rule set and are reserved.
class BlockInfo extends $pb.GeneratedMessage {
  factory BlockInfo() => create();
  BlockInfo._() : super();
  factory BlockInfo.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory BlockInfo.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'BlockInfo', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  BlockInfo clone() => BlockInfo()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  BlockInfo copyWith(void Function(BlockInfo) updates) => super.copyWith((message) => updates(message as BlockInfo)) as BlockInfo;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static BlockInfo create() => BlockInfo._();
  BlockInfo createEmptyInstance() => create();
  static $pb.PbList<BlockInfo> createRepeated() => $pb.PbList<BlockInfo>();
  @$core.pragma('dart2js:noInline')
  static BlockInfo getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<BlockInfo>(create);
  static BlockInfo? _defaultInstance;
}

class GetBlockHeaderInfoRequest extends $pb.GeneratedMessage {
  factory GetBlockHeaderInfoRequest({
    $1.ReverseHex? blockHash,
    $core.int? maxAncestors,
  }) {
    final $result = create();
    if (blockHash != null) {
      $result.blockHash = blockHash;
    }
    if (maxAncestors != null) {
      $result.maxAncestors = maxAncestors;
    }
    return $result;
  }
  GetBlockHeaderInfoRequest._() : super();
  factory GetBlockHeaderInfoRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetBlockHeaderInfoRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetBlockHeaderInfoRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'blockHash', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'maxAncestors', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetBlockHeaderInfoRequest clone() => GetBlockHeaderInfoRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetBlockHeaderInfoRequest copyWith(void Function(GetBlockHeaderInfoRequest) updates) => super.copyWith((message) => updates(message as GetBlockHeaderInfoRequest)) as GetBlockHeaderInfoRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetBlockHeaderInfoRequest create() => GetBlockHeaderInfoRequest._();
  GetBlockHeaderInfoRequest createEmptyInstance() => create();
  static $pb.PbList<GetBlockHeaderInfoRequest> createRepeated() => $pb.PbList<GetBlockHeaderInfoRequest>();
  @$core.pragma('dart2js:noInline')
  static GetBlockHeaderInfoRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetBlockHeaderInfoRequest>(create);
  static GetBlockHeaderInfoRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get blockHash => $_getN(0);
  @$pb.TagNumber(1)
  set blockHash($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasBlockHash() => $_has(0);
  @$pb.TagNumber(1)
  void clearBlockHash() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureBlockHash() => $_ensure(0);

  /// Request block header info for up to `max_ancestors` ancestors.
  /// Fewer ancestors MAY be returned.
  @$pb.TagNumber(2)
  $core.int get maxAncestors => $_getIZ(1);
  @$pb.TagNumber(2)
  set maxAncestors($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasMaxAncestors() => $_has(1);
  @$pb.TagNumber(2)
  void clearMaxAncestors() => clearField(2);
}

class GetBlockHeaderInfoResponse extends $pb.GeneratedMessage {
  factory GetBlockHeaderInfoResponse({
    $core.Iterable<BlockHeaderInfo>? headerInfos,
  }) {
    final $result = create();
    if (headerInfos != null) {
      $result.headerInfos.addAll(headerInfos);
    }
    return $result;
  }
  GetBlockHeaderInfoResponse._() : super();
  factory GetBlockHeaderInfoResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetBlockHeaderInfoResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetBlockHeaderInfoResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..pc<BlockHeaderInfo>(1, _omitFieldNames ? '' : 'headerInfos', $pb.PbFieldType.PM, subBuilder: BlockHeaderInfo.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetBlockHeaderInfoResponse clone() => GetBlockHeaderInfoResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetBlockHeaderInfoResponse copyWith(void Function(GetBlockHeaderInfoResponse) updates) => super.copyWith((message) => updates(message as GetBlockHeaderInfoResponse)) as GetBlockHeaderInfoResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetBlockHeaderInfoResponse create() => GetBlockHeaderInfoResponse._();
  GetBlockHeaderInfoResponse createEmptyInstance() => create();
  static $pb.PbList<GetBlockHeaderInfoResponse> createRepeated() => $pb.PbList<GetBlockHeaderInfoResponse>();
  @$core.pragma('dart2js:noInline')
  static GetBlockHeaderInfoResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetBlockHeaderInfoResponse>(create);
  static GetBlockHeaderInfoResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<BlockHeaderInfo> get headerInfos => $_getList(0);
}

class GetBlockInfoRequest extends $pb.GeneratedMessage {
  factory GetBlockInfoRequest({
    $1.ReverseHex? blockHash,
    $core.int? maxAncestors,
  }) {
    final $result = create();
    if (blockHash != null) {
      $result.blockHash = blockHash;
    }
    if (maxAncestors != null) {
      $result.maxAncestors = maxAncestors;
    }
    return $result;
  }
  GetBlockInfoRequest._() : super();
  factory GetBlockInfoRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetBlockInfoRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetBlockInfoRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'blockHash', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'maxAncestors', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetBlockInfoRequest clone() => GetBlockInfoRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetBlockInfoRequest copyWith(void Function(GetBlockInfoRequest) updates) => super.copyWith((message) => updates(message as GetBlockInfoRequest)) as GetBlockInfoRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetBlockInfoRequest create() => GetBlockInfoRequest._();
  GetBlockInfoRequest createEmptyInstance() => create();
  static $pb.PbList<GetBlockInfoRequest> createRepeated() => $pb.PbList<GetBlockInfoRequest>();
  @$core.pragma('dart2js:noInline')
  static GetBlockInfoRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetBlockInfoRequest>(create);
  static GetBlockInfoRequest? _defaultInstance;

  /// The block to fetch information about.
  @$pb.TagNumber(1)
  $1.ReverseHex get blockHash => $_getN(0);
  @$pb.TagNumber(1)
  set blockHash($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasBlockHash() => $_has(0);
  @$pb.TagNumber(1)
  void clearBlockHash() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureBlockHash() => $_ensure(0);

  /// Request block info for up to `max_ancestors` ancestors.
  /// Fewer ancestors MAY be returned.
  @$pb.TagNumber(3)
  $core.int get maxAncestors => $_getIZ(1);
  @$pb.TagNumber(3)
  set maxAncestors($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(3)
  $core.bool hasMaxAncestors() => $_has(1);
  @$pb.TagNumber(3)
  void clearMaxAncestors() => clearField(3);
}

class GetBlockInfoResponse_Info extends $pb.GeneratedMessage {
  factory GetBlockInfoResponse_Info({
    BlockHeaderInfo? headerInfo,
    BlockInfo? blockInfo,
  }) {
    final $result = create();
    if (headerInfo != null) {
      $result.headerInfo = headerInfo;
    }
    if (blockInfo != null) {
      $result.blockInfo = blockInfo;
    }
    return $result;
  }
  GetBlockInfoResponse_Info._() : super();
  factory GetBlockInfoResponse_Info.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetBlockInfoResponse_Info.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetBlockInfoResponse.Info', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<BlockHeaderInfo>(1, _omitFieldNames ? '' : 'headerInfo', subBuilder: BlockHeaderInfo.create)
    ..aOM<BlockInfo>(2, _omitFieldNames ? '' : 'blockInfo', subBuilder: BlockInfo.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetBlockInfoResponse_Info clone() => GetBlockInfoResponse_Info()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetBlockInfoResponse_Info copyWith(void Function(GetBlockInfoResponse_Info) updates) => super.copyWith((message) => updates(message as GetBlockInfoResponse_Info)) as GetBlockInfoResponse_Info;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetBlockInfoResponse_Info create() => GetBlockInfoResponse_Info._();
  GetBlockInfoResponse_Info createEmptyInstance() => create();
  static $pb.PbList<GetBlockInfoResponse_Info> createRepeated() => $pb.PbList<GetBlockInfoResponse_Info>();
  @$core.pragma('dart2js:noInline')
  static GetBlockInfoResponse_Info getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetBlockInfoResponse_Info>(create);
  static GetBlockInfoResponse_Info? _defaultInstance;

  /// Information about the block itself.
  @$pb.TagNumber(1)
  BlockHeaderInfo get headerInfo => $_getN(0);
  @$pb.TagNumber(1)
  set headerInfo(BlockHeaderInfo v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasHeaderInfo() => $_has(0);
  @$pb.TagNumber(1)
  void clearHeaderInfo() => clearField(1);
  @$pb.TagNumber(1)
  BlockHeaderInfo ensureHeaderInfo() => $_ensure(0);

  /// Additional per-block information tracked by the enforcer.
  @$pb.TagNumber(2)
  BlockInfo get blockInfo => $_getN(1);
  @$pb.TagNumber(2)
  set blockInfo(BlockInfo v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasBlockInfo() => $_has(1);
  @$pb.TagNumber(2)
  void clearBlockInfo() => clearField(2);
  @$pb.TagNumber(2)
  BlockInfo ensureBlockInfo() => $_ensure(1);
}

class GetBlockInfoResponse extends $pb.GeneratedMessage {
  factory GetBlockInfoResponse({
    $core.Iterable<GetBlockInfoResponse_Info>? infos,
  }) {
    final $result = create();
    if (infos != null) {
      $result.infos.addAll(infos);
    }
    return $result;
  }
  GetBlockInfoResponse._() : super();
  factory GetBlockInfoResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetBlockInfoResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetBlockInfoResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..pc<GetBlockInfoResponse_Info>(1, _omitFieldNames ? '' : 'infos', $pb.PbFieldType.PM, subBuilder: GetBlockInfoResponse_Info.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetBlockInfoResponse clone() => GetBlockInfoResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetBlockInfoResponse copyWith(void Function(GetBlockInfoResponse) updates) => super.copyWith((message) => updates(message as GetBlockInfoResponse)) as GetBlockInfoResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetBlockInfoResponse create() => GetBlockInfoResponse._();
  GetBlockInfoResponse createEmptyInstance() => create();
  static $pb.PbList<GetBlockInfoResponse> createRepeated() => $pb.PbList<GetBlockInfoResponse>();
  @$core.pragma('dart2js:noInline')
  static GetBlockInfoResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetBlockInfoResponse>(create);
  static GetBlockInfoResponse? _defaultInstance;

  /// Empty if the requested block was not found.
  /// Ancestors MUST be sorted newest-first.
  @$pb.TagNumber(1)
  $core.List<GetBlockInfoResponse_Info> get infos => $_getList(0);
}

class GetChainInfoRequest extends $pb.GeneratedMessage {
  factory GetChainInfoRequest() => create();
  GetChainInfoRequest._() : super();
  factory GetChainInfoRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetChainInfoRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetChainInfoRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetChainInfoRequest clone() => GetChainInfoRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetChainInfoRequest copyWith(void Function(GetChainInfoRequest) updates) => super.copyWith((message) => updates(message as GetChainInfoRequest)) as GetChainInfoRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetChainInfoRequest create() => GetChainInfoRequest._();
  GetChainInfoRequest createEmptyInstance() => create();
  static $pb.PbList<GetChainInfoRequest> createRepeated() => $pb.PbList<GetChainInfoRequest>();
  @$core.pragma('dart2js:noInline')
  static GetChainInfoRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetChainInfoRequest>(create);
  static GetChainInfoRequest? _defaultInstance;
}

class GetChainInfoResponse extends $pb.GeneratedMessage {
  factory GetChainInfoResponse({
    Network? network,
    $core.int? activationHeight,
  }) {
    final $result = create();
    if (network != null) {
      $result.network = network;
    }
    if (activationHeight != null) {
      $result.activationHeight = activationHeight;
    }
    return $result;
  }
  GetChainInfoResponse._() : super();
  factory GetChainInfoResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetChainInfoResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetChainInfoResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..e<Network>(1, _omitFieldNames ? '' : 'network', $pb.PbFieldType.OE, defaultOrMaker: Network.NETWORK_UNSPECIFIED, valueOf: Network.valueOf, enumValues: Network.values)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'activationHeight', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetChainInfoResponse clone() => GetChainInfoResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetChainInfoResponse copyWith(void Function(GetChainInfoResponse) updates) => super.copyWith((message) => updates(message as GetChainInfoResponse)) as GetChainInfoResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetChainInfoResponse create() => GetChainInfoResponse._();
  GetChainInfoResponse createEmptyInstance() => create();
  static $pb.PbList<GetChainInfoResponse> createRepeated() => $pb.PbList<GetChainInfoResponse>();
  @$core.pragma('dart2js:noInline')
  static GetChainInfoResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetChainInfoResponse>(create);
  static GetChainInfoResponse? _defaultInstance;

  @$pb.TagNumber(1)
  Network get network => $_getN(0);
  @$pb.TagNumber(1)
  set network(Network v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasNetwork() => $_has(0);
  @$pb.TagNumber(1)
  void clearNetwork() => clearField(1);

  /// Height at which enforcement activates. Blocks below this height are
  /// plain Bitcoin history. 0 means enforced from genesis.
  @$pb.TagNumber(3)
  $core.int get activationHeight => $_getIZ(1);
  @$pb.TagNumber(3)
  set activationHeight($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(3)
  $core.bool hasActivationHeight() => $_has(1);
  @$pb.TagNumber(3)
  void clearActivationHeight() => clearField(3);
}

class GetChainTipRequest extends $pb.GeneratedMessage {
  factory GetChainTipRequest() => create();
  GetChainTipRequest._() : super();
  factory GetChainTipRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetChainTipRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetChainTipRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetChainTipRequest clone() => GetChainTipRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetChainTipRequest copyWith(void Function(GetChainTipRequest) updates) => super.copyWith((message) => updates(message as GetChainTipRequest)) as GetChainTipRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetChainTipRequest create() => GetChainTipRequest._();
  GetChainTipRequest createEmptyInstance() => create();
  static $pb.PbList<GetChainTipRequest> createRepeated() => $pb.PbList<GetChainTipRequest>();
  @$core.pragma('dart2js:noInline')
  static GetChainTipRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetChainTipRequest>(create);
  static GetChainTipRequest? _defaultInstance;
}

class GetChainTipResponse extends $pb.GeneratedMessage {
  factory GetChainTipResponse({
    BlockHeaderInfo? blockHeaderInfo,
  }) {
    final $result = create();
    if (blockHeaderInfo != null) {
      $result.blockHeaderInfo = blockHeaderInfo;
    }
    return $result;
  }
  GetChainTipResponse._() : super();
  factory GetChainTipResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetChainTipResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetChainTipResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<BlockHeaderInfo>(1, _omitFieldNames ? '' : 'blockHeaderInfo', subBuilder: BlockHeaderInfo.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetChainTipResponse clone() => GetChainTipResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetChainTipResponse copyWith(void Function(GetChainTipResponse) updates) => super.copyWith((message) => updates(message as GetChainTipResponse)) as GetChainTipResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetChainTipResponse create() => GetChainTipResponse._();
  GetChainTipResponse createEmptyInstance() => create();
  static $pb.PbList<GetChainTipResponse> createRepeated() => $pb.PbList<GetChainTipResponse>();
  @$core.pragma('dart2js:noInline')
  static GetChainTipResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetChainTipResponse>(create);
  static GetChainTipResponse? _defaultInstance;

  @$pb.TagNumber(1)
  BlockHeaderInfo get blockHeaderInfo => $_getN(0);
  @$pb.TagNumber(1)
  set blockHeaderInfo(BlockHeaderInfo v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasBlockHeaderInfo() => $_has(0);
  @$pb.TagNumber(1)
  void clearBlockHeaderInfo() => clearField(1);
  @$pb.TagNumber(1)
  BlockHeaderInfo ensureBlockHeaderInfo() => $_ensure(0);
}

class SubscribeEventsRequest extends $pb.GeneratedMessage {
  factory SubscribeEventsRequest() => create();
  SubscribeEventsRequest._() : super();
  factory SubscribeEventsRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SubscribeEventsRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SubscribeEventsRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SubscribeEventsRequest clone() => SubscribeEventsRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SubscribeEventsRequest copyWith(void Function(SubscribeEventsRequest) updates) => super.copyWith((message) => updates(message as SubscribeEventsRequest)) as SubscribeEventsRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SubscribeEventsRequest create() => SubscribeEventsRequest._();
  SubscribeEventsRequest createEmptyInstance() => create();
  static $pb.PbList<SubscribeEventsRequest> createRepeated() => $pb.PbList<SubscribeEventsRequest>();
  @$core.pragma('dart2js:noInline')
  static SubscribeEventsRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SubscribeEventsRequest>(create);
  static SubscribeEventsRequest? _defaultInstance;
}

class SubscribeEventsResponse_Event_ConnectBlock extends $pb.GeneratedMessage {
  factory SubscribeEventsResponse_Event_ConnectBlock({
    BlockHeaderInfo? headerInfo,
    BlockInfo? blockInfo,
  }) {
    final $result = create();
    if (headerInfo != null) {
      $result.headerInfo = headerInfo;
    }
    if (blockInfo != null) {
      $result.blockInfo = blockInfo;
    }
    return $result;
  }
  SubscribeEventsResponse_Event_ConnectBlock._() : super();
  factory SubscribeEventsResponse_Event_ConnectBlock.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SubscribeEventsResponse_Event_ConnectBlock.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SubscribeEventsResponse.Event.ConnectBlock', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<BlockHeaderInfo>(1, _omitFieldNames ? '' : 'headerInfo', subBuilder: BlockHeaderInfo.create)
    ..aOM<BlockInfo>(2, _omitFieldNames ? '' : 'blockInfo', subBuilder: BlockInfo.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SubscribeEventsResponse_Event_ConnectBlock clone() => SubscribeEventsResponse_Event_ConnectBlock()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SubscribeEventsResponse_Event_ConnectBlock copyWith(void Function(SubscribeEventsResponse_Event_ConnectBlock) updates) => super.copyWith((message) => updates(message as SubscribeEventsResponse_Event_ConnectBlock)) as SubscribeEventsResponse_Event_ConnectBlock;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SubscribeEventsResponse_Event_ConnectBlock create() => SubscribeEventsResponse_Event_ConnectBlock._();
  SubscribeEventsResponse_Event_ConnectBlock createEmptyInstance() => create();
  static $pb.PbList<SubscribeEventsResponse_Event_ConnectBlock> createRepeated() => $pb.PbList<SubscribeEventsResponse_Event_ConnectBlock>();
  @$core.pragma('dart2js:noInline')
  static SubscribeEventsResponse_Event_ConnectBlock getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SubscribeEventsResponse_Event_ConnectBlock>(create);
  static SubscribeEventsResponse_Event_ConnectBlock? _defaultInstance;

  @$pb.TagNumber(1)
  BlockHeaderInfo get headerInfo => $_getN(0);
  @$pb.TagNumber(1)
  set headerInfo(BlockHeaderInfo v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasHeaderInfo() => $_has(0);
  @$pb.TagNumber(1)
  void clearHeaderInfo() => clearField(1);
  @$pb.TagNumber(1)
  BlockHeaderInfo ensureHeaderInfo() => $_ensure(0);

  @$pb.TagNumber(2)
  BlockInfo get blockInfo => $_getN(1);
  @$pb.TagNumber(2)
  set blockInfo(BlockInfo v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasBlockInfo() => $_has(1);
  @$pb.TagNumber(2)
  void clearBlockInfo() => clearField(2);
  @$pb.TagNumber(2)
  BlockInfo ensureBlockInfo() => $_ensure(1);
}

class SubscribeEventsResponse_Event_DisconnectBlock extends $pb.GeneratedMessage {
  factory SubscribeEventsResponse_Event_DisconnectBlock({
    $1.ReverseHex? blockHash,
  }) {
    final $result = create();
    if (blockHash != null) {
      $result.blockHash = blockHash;
    }
    return $result;
  }
  SubscribeEventsResponse_Event_DisconnectBlock._() : super();
  factory SubscribeEventsResponse_Event_DisconnectBlock.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SubscribeEventsResponse_Event_DisconnectBlock.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SubscribeEventsResponse.Event.DisconnectBlock', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'blockHash', subBuilder: $1.ReverseHex.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SubscribeEventsResponse_Event_DisconnectBlock clone() => SubscribeEventsResponse_Event_DisconnectBlock()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SubscribeEventsResponse_Event_DisconnectBlock copyWith(void Function(SubscribeEventsResponse_Event_DisconnectBlock) updates) => super.copyWith((message) => updates(message as SubscribeEventsResponse_Event_DisconnectBlock)) as SubscribeEventsResponse_Event_DisconnectBlock;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SubscribeEventsResponse_Event_DisconnectBlock create() => SubscribeEventsResponse_Event_DisconnectBlock._();
  SubscribeEventsResponse_Event_DisconnectBlock createEmptyInstance() => create();
  static $pb.PbList<SubscribeEventsResponse_Event_DisconnectBlock> createRepeated() => $pb.PbList<SubscribeEventsResponse_Event_DisconnectBlock>();
  @$core.pragma('dart2js:noInline')
  static SubscribeEventsResponse_Event_DisconnectBlock getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SubscribeEventsResponse_Event_DisconnectBlock>(create);
  static SubscribeEventsResponse_Event_DisconnectBlock? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get blockHash => $_getN(0);
  @$pb.TagNumber(1)
  set blockHash($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasBlockHash() => $_has(0);
  @$pb.TagNumber(1)
  void clearBlockHash() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureBlockHash() => $_ensure(0);
}

enum SubscribeEventsResponse_Event_Event {
  connectBlock, 
  disconnectBlock, 
  notSet
}

class SubscribeEventsResponse_Event extends $pb.GeneratedMessage {
  factory SubscribeEventsResponse_Event({
    SubscribeEventsResponse_Event_ConnectBlock? connectBlock,
    SubscribeEventsResponse_Event_DisconnectBlock? disconnectBlock,
  }) {
    final $result = create();
    if (connectBlock != null) {
      $result.connectBlock = connectBlock;
    }
    if (disconnectBlock != null) {
      $result.disconnectBlock = disconnectBlock;
    }
    return $result;
  }
  SubscribeEventsResponse_Event._() : super();
  factory SubscribeEventsResponse_Event.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SubscribeEventsResponse_Event.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static const $core.Map<$core.int, SubscribeEventsResponse_Event_Event> _SubscribeEventsResponse_Event_EventByTag = {
    1 : SubscribeEventsResponse_Event_Event.connectBlock,
    2 : SubscribeEventsResponse_Event_Event.disconnectBlock,
    0 : SubscribeEventsResponse_Event_Event.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SubscribeEventsResponse.Event', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..oo(0, [1, 2])
    ..aOM<SubscribeEventsResponse_Event_ConnectBlock>(1, _omitFieldNames ? '' : 'connectBlock', subBuilder: SubscribeEventsResponse_Event_ConnectBlock.create)
    ..aOM<SubscribeEventsResponse_Event_DisconnectBlock>(2, _omitFieldNames ? '' : 'disconnectBlock', subBuilder: SubscribeEventsResponse_Event_DisconnectBlock.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SubscribeEventsResponse_Event clone() => SubscribeEventsResponse_Event()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SubscribeEventsResponse_Event copyWith(void Function(SubscribeEventsResponse_Event) updates) => super.copyWith((message) => updates(message as SubscribeEventsResponse_Event)) as SubscribeEventsResponse_Event;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SubscribeEventsResponse_Event create() => SubscribeEventsResponse_Event._();
  SubscribeEventsResponse_Event createEmptyInstance() => create();
  static $pb.PbList<SubscribeEventsResponse_Event> createRepeated() => $pb.PbList<SubscribeEventsResponse_Event>();
  @$core.pragma('dart2js:noInline')
  static SubscribeEventsResponse_Event getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SubscribeEventsResponse_Event>(create);
  static SubscribeEventsResponse_Event? _defaultInstance;

  SubscribeEventsResponse_Event_Event whichEvent() => _SubscribeEventsResponse_Event_EventByTag[$_whichOneof(0)]!;
  void clearEvent() => clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  SubscribeEventsResponse_Event_ConnectBlock get connectBlock => $_getN(0);
  @$pb.TagNumber(1)
  set connectBlock(SubscribeEventsResponse_Event_ConnectBlock v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasConnectBlock() => $_has(0);
  @$pb.TagNumber(1)
  void clearConnectBlock() => clearField(1);
  @$pb.TagNumber(1)
  SubscribeEventsResponse_Event_ConnectBlock ensureConnectBlock() => $_ensure(0);

  @$pb.TagNumber(2)
  SubscribeEventsResponse_Event_DisconnectBlock get disconnectBlock => $_getN(1);
  @$pb.TagNumber(2)
  set disconnectBlock(SubscribeEventsResponse_Event_DisconnectBlock v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasDisconnectBlock() => $_has(1);
  @$pb.TagNumber(2)
  void clearDisconnectBlock() => clearField(2);
  @$pb.TagNumber(2)
  SubscribeEventsResponse_Event_DisconnectBlock ensureDisconnectBlock() => $_ensure(1);
}

class SubscribeEventsResponse extends $pb.GeneratedMessage {
  factory SubscribeEventsResponse({
    SubscribeEventsResponse_Event? event,
  }) {
    final $result = create();
    if (event != null) {
      $result.event = event;
    }
    return $result;
  }
  SubscribeEventsResponse._() : super();
  factory SubscribeEventsResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SubscribeEventsResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SubscribeEventsResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<SubscribeEventsResponse_Event>(1, _omitFieldNames ? '' : 'event', subBuilder: SubscribeEventsResponse_Event.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SubscribeEventsResponse clone() => SubscribeEventsResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SubscribeEventsResponse copyWith(void Function(SubscribeEventsResponse) updates) => super.copyWith((message) => updates(message as SubscribeEventsResponse)) as SubscribeEventsResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SubscribeEventsResponse create() => SubscribeEventsResponse._();
  SubscribeEventsResponse createEmptyInstance() => create();
  static $pb.PbList<SubscribeEventsResponse> createRepeated() => $pb.PbList<SubscribeEventsResponse>();
  @$core.pragma('dart2js:noInline')
  static SubscribeEventsResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SubscribeEventsResponse>(create);
  static SubscribeEventsResponse? _defaultInstance;

  @$pb.TagNumber(1)
  SubscribeEventsResponse_Event get event => $_getN(0);
  @$pb.TagNumber(1)
  set event(SubscribeEventsResponse_Event v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasEvent() => $_has(0);
  @$pb.TagNumber(1)
  void clearEvent() => clearField(1);
  @$pb.TagNumber(1)
  SubscribeEventsResponse_Event ensureEvent() => $_ensure(0);
}

class SubscribeHeaderSyncProgressRequest extends $pb.GeneratedMessage {
  factory SubscribeHeaderSyncProgressRequest() => create();
  SubscribeHeaderSyncProgressRequest._() : super();
  factory SubscribeHeaderSyncProgressRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SubscribeHeaderSyncProgressRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SubscribeHeaderSyncProgressRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SubscribeHeaderSyncProgressRequest clone() => SubscribeHeaderSyncProgressRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SubscribeHeaderSyncProgressRequest copyWith(void Function(SubscribeHeaderSyncProgressRequest) updates) => super.copyWith((message) => updates(message as SubscribeHeaderSyncProgressRequest)) as SubscribeHeaderSyncProgressRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SubscribeHeaderSyncProgressRequest create() => SubscribeHeaderSyncProgressRequest._();
  SubscribeHeaderSyncProgressRequest createEmptyInstance() => create();
  static $pb.PbList<SubscribeHeaderSyncProgressRequest> createRepeated() => $pb.PbList<SubscribeHeaderSyncProgressRequest>();
  @$core.pragma('dart2js:noInline')
  static SubscribeHeaderSyncProgressRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SubscribeHeaderSyncProgressRequest>(create);
  static SubscribeHeaderSyncProgressRequest? _defaultInstance;
}

class SubscribeHeaderSyncProgressResponse extends $pb.GeneratedMessage {
  factory SubscribeHeaderSyncProgressResponse({
    $0.UInt32Value? currentHeight,
  }) {
    final $result = create();
    if (currentHeight != null) {
      $result.currentHeight = currentHeight;
    }
    return $result;
  }
  SubscribeHeaderSyncProgressResponse._() : super();
  factory SubscribeHeaderSyncProgressResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SubscribeHeaderSyncProgressResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SubscribeHeaderSyncProgressResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'currentHeight', subBuilder: $0.UInt32Value.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SubscribeHeaderSyncProgressResponse clone() => SubscribeHeaderSyncProgressResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SubscribeHeaderSyncProgressResponse copyWith(void Function(SubscribeHeaderSyncProgressResponse) updates) => super.copyWith((message) => updates(message as SubscribeHeaderSyncProgressResponse)) as SubscribeHeaderSyncProgressResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SubscribeHeaderSyncProgressResponse create() => SubscribeHeaderSyncProgressResponse._();
  SubscribeHeaderSyncProgressResponse createEmptyInstance() => create();
  static $pb.PbList<SubscribeHeaderSyncProgressResponse> createRepeated() => $pb.PbList<SubscribeHeaderSyncProgressResponse>();
  @$core.pragma('dart2js:noInline')
  static SubscribeHeaderSyncProgressResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SubscribeHeaderSyncProgressResponse>(create);
  static SubscribeHeaderSyncProgressResponse? _defaultInstance;

  /// Current sync height may be unknown at the start of a sync
  @$pb.TagNumber(1)
  $0.UInt32Value get currentHeight => $_getN(0);
  @$pb.TagNumber(1)
  set currentHeight($0.UInt32Value v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasCurrentHeight() => $_has(0);
  @$pb.TagNumber(1)
  void clearCurrentHeight() => clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureCurrentHeight() => $_ensure(0);
}

class StopRequest extends $pb.GeneratedMessage {
  factory StopRequest() => create();
  StopRequest._() : super();
  factory StopRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory StopRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'StopRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  StopRequest clone() => StopRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  StopRequest copyWith(void Function(StopRequest) updates) => super.copyWith((message) => updates(message as StopRequest)) as StopRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static StopRequest create() => StopRequest._();
  StopRequest createEmptyInstance() => create();
  static $pb.PbList<StopRequest> createRepeated() => $pb.PbList<StopRequest>();
  @$core.pragma('dart2js:noInline')
  static StopRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<StopRequest>(create);
  static StopRequest? _defaultInstance;
}

class StopResponse extends $pb.GeneratedMessage {
  factory StopResponse() => create();
  StopResponse._() : super();
  factory StopResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory StopResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'StopResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  StopResponse clone() => StopResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  StopResponse copyWith(void Function(StopResponse) updates) => super.copyWith((message) => updates(message as StopResponse)) as StopResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static StopResponse create() => StopResponse._();
  StopResponse createEmptyInstance() => create();
  static $pb.PbList<StopResponse> createRepeated() => $pb.PbList<StopResponse>();
  @$core.pragma('dart2js:noInline')
  static StopResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<StopResponse>(create);
  static StopResponse? _defaultInstance;
}

class ValidatorServiceApi {
  $pb.RpcClient _client;
  ValidatorServiceApi(this._client);

  $async.Future<GetBlockHeaderInfoResponse> getBlockHeaderInfo($pb.ClientContext? ctx, GetBlockHeaderInfoRequest request) =>
    _client.invoke<GetBlockHeaderInfoResponse>(ctx, 'ValidatorService', 'GetBlockHeaderInfo', request, GetBlockHeaderInfoResponse())
  ;
  $async.Future<GetBlockInfoResponse> getBlockInfo($pb.ClientContext? ctx, GetBlockInfoRequest request) =>
    _client.invoke<GetBlockInfoResponse>(ctx, 'ValidatorService', 'GetBlockInfo', request, GetBlockInfoResponse())
  ;
  $async.Future<GetChainInfoResponse> getChainInfo($pb.ClientContext? ctx, GetChainInfoRequest request) =>
    _client.invoke<GetChainInfoResponse>(ctx, 'ValidatorService', 'GetChainInfo', request, GetChainInfoResponse())
  ;
  $async.Future<GetChainTipResponse> getChainTip($pb.ClientContext? ctx, GetChainTipRequest request) =>
    _client.invoke<GetChainTipResponse>(ctx, 'ValidatorService', 'GetChainTip', request, GetChainTipResponse())
  ;
  $async.Future<SubscribeEventsResponse> subscribeEvents($pb.ClientContext? ctx, SubscribeEventsRequest request) =>
    _client.invoke<SubscribeEventsResponse>(ctx, 'ValidatorService', 'SubscribeEvents', request, SubscribeEventsResponse())
  ;
  $async.Future<SubscribeHeaderSyncProgressResponse> subscribeHeaderSyncProgress($pb.ClientContext? ctx, SubscribeHeaderSyncProgressRequest request) =>
    _client.invoke<SubscribeHeaderSyncProgressResponse>(ctx, 'ValidatorService', 'SubscribeHeaderSyncProgress', request, SubscribeHeaderSyncProgressResponse())
  ;
  $async.Future<StopResponse> stop($pb.ClientContext? ctx, StopRequest request) =>
    _client.invoke<StopResponse>(ctx, 'ValidatorService', 'Stop', request, StopResponse())
  ;
}


const _omitFieldNames = $core.bool.fromEnvironment('protobuf.omit_field_names');
const _omitMessageNames = $core.bool.fromEnvironment('protobuf.omit_message_names');
