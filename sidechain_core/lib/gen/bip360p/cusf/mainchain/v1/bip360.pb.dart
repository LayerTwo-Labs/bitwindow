//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/bip360.proto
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
import 'bip360.pbenum.dart';

export 'bip360.pbenum.dart';

class SetP2qhRootRequest extends $pb.GeneratedMessage {
  factory SetP2qhRootRequest({
    $1.Hex? rootSecret,
  }) {
    final $result = create();
    if (rootSecret != null) {
      $result.rootSecret = rootSecret;
    }
    return $result;
  }
  SetP2qhRootRequest._() : super();
  factory SetP2qhRootRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SetP2qhRootRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SetP2qhRootRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.Hex>(1, _omitFieldNames ? '' : 'rootSecret', subBuilder: $1.Hex.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SetP2qhRootRequest clone() => SetP2qhRootRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SetP2qhRootRequest copyWith(void Function(SetP2qhRootRequest) updates) => super.copyWith((message) => updates(message as SetP2qhRootRequest)) as SetP2qhRootRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SetP2qhRootRequest create() => SetP2qhRootRequest._();
  SetP2qhRootRequest createEmptyInstance() => create();
  static $pb.PbList<SetP2qhRootRequest> createRepeated() => $pb.PbList<SetP2qhRootRequest>();
  @$core.pragma('dart2js:noInline')
  static SetP2qhRootRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SetP2qhRootRequest>(create);
  static SetP2qhRootRequest? _defaultInstance;

  /// 32 bytes. Never logged.
  @$pb.TagNumber(1)
  $1.Hex get rootSecret => $_getN(0);
  @$pb.TagNumber(1)
  set rootSecret($1.Hex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasRootSecret() => $_has(0);
  @$pb.TagNumber(1)
  void clearRootSecret() => clearField(1);
  @$pb.TagNumber(1)
  $1.Hex ensureRootSecret() => $_ensure(0);
}

class SetP2qhRootResponse extends $pb.GeneratedMessage {
  factory SetP2qhRootResponse({
    $core.int? recoveredOutputs,
  }) {
    final $result = create();
    if (recoveredOutputs != null) {
      $result.recoveredOutputs = recoveredOutputs;
    }
    return $result;
  }
  SetP2qhRootResponse._() : super();
  factory SetP2qhRootResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SetP2qhRootResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SetP2qhRootResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'recoveredOutputs', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SetP2qhRootResponse clone() => SetP2qhRootResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SetP2qhRootResponse copyWith(void Function(SetP2qhRootResponse) updates) => super.copyWith((message) => updates(message as SetP2qhRootResponse)) as SetP2qhRootResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SetP2qhRootResponse create() => SetP2qhRootResponse._();
  SetP2qhRootResponse createEmptyInstance() => create();
  static $pb.PbList<SetP2qhRootResponse> createRepeated() => $pb.PbList<SetP2qhRootResponse>();
  @$core.pragma('dart2js:noInline')
  static SetP2qhRootResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SetP2qhRootResponse>(create);
  static SetP2qhRootResponse? _defaultInstance;

  /// Derived keys found holding coins by the last completed recovery scan; 0
  /// while one is still running.
  @$pb.TagNumber(1)
  $core.int get recoveredOutputs => $_getIZ(0);
  @$pb.TagNumber(1)
  set recoveredOutputs($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasRecoveredOutputs() => $_has(0);
  @$pb.TagNumber(1)
  void clearRecoveredOutputs() => clearField(1);
}

class RescanP2qhRequest extends $pb.GeneratedMessage {
  factory RescanP2qhRequest({
    $core.int? gap,
  }) {
    final $result = create();
    if (gap != null) {
      $result.gap = gap;
    }
    return $result;
  }
  RescanP2qhRequest._() : super();
  factory RescanP2qhRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory RescanP2qhRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'RescanP2qhRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'gap', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  RescanP2qhRequest clone() => RescanP2qhRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  RescanP2qhRequest copyWith(void Function(RescanP2qhRequest) updates) => super.copyWith((message) => updates(message as RescanP2qhRequest)) as RescanP2qhRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static RescanP2qhRequest create() => RescanP2qhRequest._();
  RescanP2qhRequest createEmptyInstance() => create();
  static $pb.PbList<RescanP2qhRequest> createRepeated() => $pb.PbList<RescanP2qhRequest>();
  @$core.pragma('dart2js:noInline')
  static RescanP2qhRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<RescanP2qhRequest>(create);
  static RescanP2qhRequest? _defaultInstance;

  /// Consecutive never-seen indices to try past the last seen one. 0 uses the
  /// default.
  @$pb.TagNumber(1)
  $core.int get gap => $_getIZ(0);
  @$pb.TagNumber(1)
  set gap($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasGap() => $_has(0);
  @$pb.TagNumber(1)
  void clearGap() => clearField(1);
}

class RescanP2qhResponse extends $pb.GeneratedMessage {
  factory RescanP2qhResponse({
    $core.int? recoveredOutputs,
  }) {
    final $result = create();
    if (recoveredOutputs != null) {
      $result.recoveredOutputs = recoveredOutputs;
    }
    return $result;
  }
  RescanP2qhResponse._() : super();
  factory RescanP2qhResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory RescanP2qhResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'RescanP2qhResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'recoveredOutputs', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  RescanP2qhResponse clone() => RescanP2qhResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  RescanP2qhResponse copyWith(void Function(RescanP2qhResponse) updates) => super.copyWith((message) => updates(message as RescanP2qhResponse)) as RescanP2qhResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static RescanP2qhResponse create() => RescanP2qhResponse._();
  RescanP2qhResponse createEmptyInstance() => create();
  static $pb.PbList<RescanP2qhResponse> createRepeated() => $pb.PbList<RescanP2qhResponse>();
  @$core.pragma('dart2js:noInline')
  static RescanP2qhResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<RescanP2qhResponse>(create);
  static RescanP2qhResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get recoveredOutputs => $_getIZ(0);
  @$pb.TagNumber(1)
  set recoveredOutputs($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasRecoveredOutputs() => $_has(0);
  @$pb.TagNumber(1)
  void clearRecoveredOutputs() => clearField(1);
}

class GetP2qhStatusRequest extends $pb.GeneratedMessage {
  factory GetP2qhStatusRequest() => create();
  GetP2qhStatusRequest._() : super();
  factory GetP2qhStatusRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetP2qhStatusRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetP2qhStatusRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetP2qhStatusRequest clone() => GetP2qhStatusRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetP2qhStatusRequest copyWith(void Function(GetP2qhStatusRequest) updates) => super.copyWith((message) => updates(message as GetP2qhStatusRequest)) as GetP2qhStatusRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetP2qhStatusRequest create() => GetP2qhStatusRequest._();
  GetP2qhStatusRequest createEmptyInstance() => create();
  static $pb.PbList<GetP2qhStatusRequest> createRepeated() => $pb.PbList<GetP2qhStatusRequest>();
  @$core.pragma('dart2js:noInline')
  static GetP2qhStatusRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetP2qhStatusRequest>(create);
  static GetP2qhStatusRequest? _defaultInstance;
}

class GetP2qhStatusResponse extends $pb.GeneratedMessage {
  factory GetP2qhStatusResponse({
    $core.bool? rootInstalled,
    $core.bool? recovering,
    $core.int? recoveredOutputs,
    $core.int? pendingSpends,
  }) {
    final $result = create();
    if (rootInstalled != null) {
      $result.rootInstalled = rootInstalled;
    }
    if (recovering != null) {
      $result.recovering = recovering;
    }
    if (recoveredOutputs != null) {
      $result.recoveredOutputs = recoveredOutputs;
    }
    if (pendingSpends != null) {
      $result.pendingSpends = pendingSpends;
    }
    return $result;
  }
  GetP2qhStatusResponse._() : super();
  factory GetP2qhStatusResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetP2qhStatusResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetP2qhStatusResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOB(1, _omitFieldNames ? '' : 'rootInstalled')
    ..aOB(2, _omitFieldNames ? '' : 'recovering')
    ..a<$core.int>(3, _omitFieldNames ? '' : 'recoveredOutputs', $pb.PbFieldType.OU3)
    ..a<$core.int>(4, _omitFieldNames ? '' : 'pendingSpends', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetP2qhStatusResponse clone() => GetP2qhStatusResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetP2qhStatusResponse copyWith(void Function(GetP2qhStatusResponse) updates) => super.copyWith((message) => updates(message as GetP2qhStatusResponse)) as GetP2qhStatusResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetP2qhStatusResponse create() => GetP2qhStatusResponse._();
  GetP2qhStatusResponse createEmptyInstance() => create();
  static $pb.PbList<GetP2qhStatusResponse> createRepeated() => $pb.PbList<GetP2qhStatusResponse>();
  @$core.pragma('dart2js:noInline')
  static GetP2qhStatusResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetP2qhStatusResponse>(create);
  static GetP2qhStatusResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.bool get rootInstalled => $_getBF(0);
  @$pb.TagNumber(1)
  set rootInstalled($core.bool v) { $_setBool(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasRootInstalled() => $_has(0);
  @$pb.TagNumber(1)
  void clearRootInstalled() => clearField(1);

  /// A recovery scan is running.
  @$pb.TagNumber(2)
  $core.bool get recovering => $_getBF(1);
  @$pb.TagNumber(2)
  set recovering($core.bool v) { $_setBool(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasRecovering() => $_has(1);
  @$pb.TagNumber(2)
  void clearRecovering() => clearField(2);

  /// Derived keys the last completed scan found holding coins.
  @$pb.TagNumber(3)
  $core.int get recoveredOutputs => $_getIZ(2);
  @$pb.TagNumber(3)
  set recoveredOutputs($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasRecoveredOutputs() => $_has(2);
  @$pb.TagNumber(3)
  void clearRecoveredOutputs() => clearField(3);

  /// Spends queued for the enforcer's block template, not yet mined.
  @$pb.TagNumber(4)
  $core.int get pendingSpends => $_getIZ(3);
  @$pb.TagNumber(4)
  set pendingSpends($core.int v) { $_setUnsignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasPendingSpends() => $_has(3);
  @$pb.TagNumber(4)
  void clearPendingSpends() => clearField(4);
}

class CreateP2qhAddressRequest extends $pb.GeneratedMessage {
  factory CreateP2qhAddressRequest({
    P2qhScheme? scheme,
  }) {
    final $result = create();
    if (scheme != null) {
      $result.scheme = scheme;
    }
    return $result;
  }
  CreateP2qhAddressRequest._() : super();
  factory CreateP2qhAddressRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory CreateP2qhAddressRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'CreateP2qhAddressRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..e<P2qhScheme>(1, _omitFieldNames ? '' : 'scheme', $pb.PbFieldType.OE, defaultOrMaker: P2qhScheme.P2QH_SCHEME_UNSPECIFIED, valueOf: P2qhScheme.valueOf, enumValues: P2qhScheme.values)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  CreateP2qhAddressRequest clone() => CreateP2qhAddressRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  CreateP2qhAddressRequest copyWith(void Function(CreateP2qhAddressRequest) updates) => super.copyWith((message) => updates(message as CreateP2qhAddressRequest)) as CreateP2qhAddressRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CreateP2qhAddressRequest create() => CreateP2qhAddressRequest._();
  CreateP2qhAddressRequest createEmptyInstance() => create();
  static $pb.PbList<CreateP2qhAddressRequest> createRepeated() => $pb.PbList<CreateP2qhAddressRequest>();
  @$core.pragma('dart2js:noInline')
  static CreateP2qhAddressRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CreateP2qhAddressRequest>(create);
  static CreateP2qhAddressRequest? _defaultInstance;

  @$pb.TagNumber(1)
  P2qhScheme get scheme => $_getN(0);
  @$pb.TagNumber(1)
  set scheme(P2qhScheme v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasScheme() => $_has(0);
  @$pb.TagNumber(1)
  void clearScheme() => clearField(1);
}

class CreateP2qhAddressResponse extends $pb.GeneratedMessage {
  factory CreateP2qhAddressResponse({
    $core.String? address,
    $1.ConsensusHex? scriptPubkey,
    P2qhScheme? scheme,
    $0.UInt32Value? index,
  }) {
    final $result = create();
    if (address != null) {
      $result.address = address;
    }
    if (scriptPubkey != null) {
      $result.scriptPubkey = scriptPubkey;
    }
    if (scheme != null) {
      $result.scheme = scheme;
    }
    if (index != null) {
      $result.index = index;
    }
    return $result;
  }
  CreateP2qhAddressResponse._() : super();
  factory CreateP2qhAddressResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory CreateP2qhAddressResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'CreateP2qhAddressResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'address')
    ..aOM<$1.ConsensusHex>(2, _omitFieldNames ? '' : 'scriptPubkey', subBuilder: $1.ConsensusHex.create)
    ..e<P2qhScheme>(3, _omitFieldNames ? '' : 'scheme', $pb.PbFieldType.OE, defaultOrMaker: P2qhScheme.P2QH_SCHEME_UNSPECIFIED, valueOf: P2qhScheme.valueOf, enumValues: P2qhScheme.values)
    ..aOM<$0.UInt32Value>(4, _omitFieldNames ? '' : 'index', subBuilder: $0.UInt32Value.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  CreateP2qhAddressResponse clone() => CreateP2qhAddressResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  CreateP2qhAddressResponse copyWith(void Function(CreateP2qhAddressResponse) updates) => super.copyWith((message) => updates(message as CreateP2qhAddressResponse)) as CreateP2qhAddressResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CreateP2qhAddressResponse create() => CreateP2qhAddressResponse._();
  CreateP2qhAddressResponse createEmptyInstance() => create();
  static $pb.PbList<CreateP2qhAddressResponse> createRepeated() => $pb.PbList<CreateP2qhAddressResponse>();
  @$core.pragma('dart2js:noInline')
  static CreateP2qhAddressResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CreateP2qhAddressResponse>(create);
  static CreateP2qhAddressResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get address => $_getSZ(0);
  @$pb.TagNumber(1)
  set address($core.String v) { $_setString(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasAddress() => $_has(0);
  @$pb.TagNumber(1)
  void clearAddress() => clearField(1);

  @$pb.TagNumber(2)
  $1.ConsensusHex get scriptPubkey => $_getN(1);
  @$pb.TagNumber(2)
  set scriptPubkey($1.ConsensusHex v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasScriptPubkey() => $_has(1);
  @$pb.TagNumber(2)
  void clearScriptPubkey() => clearField(2);
  @$pb.TagNumber(2)
  $1.ConsensusHex ensureScriptPubkey() => $_ensure(1);

  @$pb.TagNumber(3)
  P2qhScheme get scheme => $_getN(2);
  @$pb.TagNumber(3)
  set scheme(P2qhScheme v) { setField(3, v); }
  @$pb.TagNumber(3)
  $core.bool hasScheme() => $_has(2);
  @$pb.TagNumber(3)
  void clearScheme() => clearField(3);

  /// Derivation index under the P2QH root.
  @$pb.TagNumber(4)
  $0.UInt32Value get index => $_getN(3);
  @$pb.TagNumber(4)
  set index($0.UInt32Value v) { setField(4, v); }
  @$pb.TagNumber(4)
  $core.bool hasIndex() => $_has(3);
  @$pb.TagNumber(4)
  void clearIndex() => clearField(4);
  @$pb.TagNumber(4)
  $0.UInt32Value ensureIndex() => $_ensure(3);
}

class ListP2qhOutputsRequest extends $pb.GeneratedMessage {
  factory ListP2qhOutputsRequest() => create();
  ListP2qhOutputsRequest._() : super();
  factory ListP2qhOutputsRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ListP2qhOutputsRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ListP2qhOutputsRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ListP2qhOutputsRequest clone() => ListP2qhOutputsRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ListP2qhOutputsRequest copyWith(void Function(ListP2qhOutputsRequest) updates) => super.copyWith((message) => updates(message as ListP2qhOutputsRequest)) as ListP2qhOutputsRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListP2qhOutputsRequest create() => ListP2qhOutputsRequest._();
  ListP2qhOutputsRequest createEmptyInstance() => create();
  static $pb.PbList<ListP2qhOutputsRequest> createRepeated() => $pb.PbList<ListP2qhOutputsRequest>();
  @$core.pragma('dart2js:noInline')
  static ListP2qhOutputsRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ListP2qhOutputsRequest>(create);
  static ListP2qhOutputsRequest? _defaultInstance;
}

class ListP2qhOutputsResponse_Output extends $pb.GeneratedMessage {
  factory ListP2qhOutputsResponse_Output({
    $1.ReverseHex? txid,
    $core.int? vout,
    $fixnum.Int64? valueSats,
    $1.ConsensusHex? scriptPubkey,
    $core.bool? isMine,
    P2qhScheme? scheme,
    $0.UInt32Value? index,
    $core.String? address,
    $1.ReverseHex? pendingSpendTxid,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (vout != null) {
      $result.vout = vout;
    }
    if (valueSats != null) {
      $result.valueSats = valueSats;
    }
    if (scriptPubkey != null) {
      $result.scriptPubkey = scriptPubkey;
    }
    if (isMine != null) {
      $result.isMine = isMine;
    }
    if (scheme != null) {
      $result.scheme = scheme;
    }
    if (index != null) {
      $result.index = index;
    }
    if (address != null) {
      $result.address = address;
    }
    if (pendingSpendTxid != null) {
      $result.pendingSpendTxid = pendingSpendTxid;
    }
    return $result;
  }
  ListP2qhOutputsResponse_Output._() : super();
  factory ListP2qhOutputsResponse_Output.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ListP2qhOutputsResponse_Output.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ListP2qhOutputsResponse.Output', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'vout', $pb.PbFieldType.OU3)
    ..a<$fixnum.Int64>(3, _omitFieldNames ? '' : 'valueSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOM<$1.ConsensusHex>(4, _omitFieldNames ? '' : 'scriptPubkey', subBuilder: $1.ConsensusHex.create)
    ..aOB(5, _omitFieldNames ? '' : 'isMine')
    ..e<P2qhScheme>(6, _omitFieldNames ? '' : 'scheme', $pb.PbFieldType.OE, defaultOrMaker: P2qhScheme.P2QH_SCHEME_UNSPECIFIED, valueOf: P2qhScheme.valueOf, enumValues: P2qhScheme.values)
    ..aOM<$0.UInt32Value>(7, _omitFieldNames ? '' : 'index', subBuilder: $0.UInt32Value.create)
    ..aOS(8, _omitFieldNames ? '' : 'address')
    ..aOM<$1.ReverseHex>(9, _omitFieldNames ? '' : 'pendingSpendTxid', subBuilder: $1.ReverseHex.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ListP2qhOutputsResponse_Output clone() => ListP2qhOutputsResponse_Output()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ListP2qhOutputsResponse_Output copyWith(void Function(ListP2qhOutputsResponse_Output) updates) => super.copyWith((message) => updates(message as ListP2qhOutputsResponse_Output)) as ListP2qhOutputsResponse_Output;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListP2qhOutputsResponse_Output create() => ListP2qhOutputsResponse_Output._();
  ListP2qhOutputsResponse_Output createEmptyInstance() => create();
  static $pb.PbList<ListP2qhOutputsResponse_Output> createRepeated() => $pb.PbList<ListP2qhOutputsResponse_Output>();
  @$core.pragma('dart2js:noInline')
  static ListP2qhOutputsResponse_Output getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ListP2qhOutputsResponse_Output>(create);
  static ListP2qhOutputsResponse_Output? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get vout => $_getIZ(1);
  @$pb.TagNumber(2)
  set vout($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasVout() => $_has(1);
  @$pb.TagNumber(2)
  void clearVout() => clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get valueSats => $_getI64(2);
  @$pb.TagNumber(3)
  set valueSats($fixnum.Int64 v) { $_setInt64(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasValueSats() => $_has(2);
  @$pb.TagNumber(3)
  void clearValueSats() => clearField(3);

  @$pb.TagNumber(4)
  $1.ConsensusHex get scriptPubkey => $_getN(3);
  @$pb.TagNumber(4)
  set scriptPubkey($1.ConsensusHex v) { setField(4, v); }
  @$pb.TagNumber(4)
  $core.bool hasScriptPubkey() => $_has(3);
  @$pb.TagNumber(4)
  void clearScriptPubkey() => clearField(4);
  @$pb.TagNumber(4)
  $1.ConsensusHex ensureScriptPubkey() => $_ensure(3);

  /// Set when the installed root holds the key to spend the output.
  @$pb.TagNumber(5)
  $core.bool get isMine => $_getBF(4);
  @$pb.TagNumber(5)
  set isMine($core.bool v) { $_setBool(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasIsMine() => $_has(4);
  @$pb.TagNumber(5)
  void clearIsMine() => clearField(5);

  /// Only set for outputs the root holds the key to.
  @$pb.TagNumber(6)
  P2qhScheme get scheme => $_getN(5);
  @$pb.TagNumber(6)
  set scheme(P2qhScheme v) { setField(6, v); }
  @$pb.TagNumber(6)
  $core.bool hasScheme() => $_has(5);
  @$pb.TagNumber(6)
  void clearScheme() => clearField(6);

  @$pb.TagNumber(7)
  $0.UInt32Value get index => $_getN(6);
  @$pb.TagNumber(7)
  set index($0.UInt32Value v) { setField(7, v); }
  @$pb.TagNumber(7)
  $core.bool hasIndex() => $_has(6);
  @$pb.TagNumber(7)
  void clearIndex() => clearField(7);
  @$pb.TagNumber(7)
  $0.UInt32Value ensureIndex() => $_ensure(6);

  @$pb.TagNumber(8)
  $core.String get address => $_getSZ(7);
  @$pb.TagNumber(8)
  set address($core.String v) { $_setString(7, v); }
  @$pb.TagNumber(8)
  $core.bool hasAddress() => $_has(7);
  @$pb.TagNumber(8)
  void clearAddress() => clearField(8);

  /// Set while a spend of this output is queued for the enforcer's block
  /// template and not yet mined.
  @$pb.TagNumber(9)
  $1.ReverseHex get pendingSpendTxid => $_getN(8);
  @$pb.TagNumber(9)
  set pendingSpendTxid($1.ReverseHex v) { setField(9, v); }
  @$pb.TagNumber(9)
  $core.bool hasPendingSpendTxid() => $_has(8);
  @$pb.TagNumber(9)
  void clearPendingSpendTxid() => clearField(9);
  @$pb.TagNumber(9)
  $1.ReverseHex ensurePendingSpendTxid() => $_ensure(8);
}

class ListP2qhOutputsResponse extends $pb.GeneratedMessage {
  factory ListP2qhOutputsResponse({
    $core.Iterable<ListP2qhOutputsResponse_Output>? outputs,
  }) {
    final $result = create();
    if (outputs != null) {
      $result.outputs.addAll(outputs);
    }
    return $result;
  }
  ListP2qhOutputsResponse._() : super();
  factory ListP2qhOutputsResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ListP2qhOutputsResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ListP2qhOutputsResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..pc<ListP2qhOutputsResponse_Output>(1, _omitFieldNames ? '' : 'outputs', $pb.PbFieldType.PM, subBuilder: ListP2qhOutputsResponse_Output.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ListP2qhOutputsResponse clone() => ListP2qhOutputsResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ListP2qhOutputsResponse copyWith(void Function(ListP2qhOutputsResponse) updates) => super.copyWith((message) => updates(message as ListP2qhOutputsResponse)) as ListP2qhOutputsResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListP2qhOutputsResponse create() => ListP2qhOutputsResponse._();
  ListP2qhOutputsResponse createEmptyInstance() => create();
  static $pb.PbList<ListP2qhOutputsResponse> createRepeated() => $pb.PbList<ListP2qhOutputsResponse>();
  @$core.pragma('dart2js:noInline')
  static ListP2qhOutputsResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ListP2qhOutputsResponse>(create);
  static ListP2qhOutputsResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<ListP2qhOutputsResponse_Output> get outputs => $_getList(0);
}

class SpendP2qhRequest extends $pb.GeneratedMessage {
  factory SpendP2qhRequest({
    $1.ReverseHex? txid,
    $core.int? vout,
    $core.String? destination,
    $fixnum.Int64? amountSats,
    $0.UInt64Value? feeSats,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (vout != null) {
      $result.vout = vout;
    }
    if (destination != null) {
      $result.destination = destination;
    }
    if (amountSats != null) {
      $result.amountSats = amountSats;
    }
    if (feeSats != null) {
      $result.feeSats = feeSats;
    }
    return $result;
  }
  SpendP2qhRequest._() : super();
  factory SpendP2qhRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SpendP2qhRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SpendP2qhRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'vout', $pb.PbFieldType.OU3)
    ..aOS(3, _omitFieldNames ? '' : 'destination')
    ..a<$fixnum.Int64>(4, _omitFieldNames ? '' : 'amountSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOM<$0.UInt64Value>(5, _omitFieldNames ? '' : 'feeSats', subBuilder: $0.UInt64Value.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SpendP2qhRequest clone() => SpendP2qhRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SpendP2qhRequest copyWith(void Function(SpendP2qhRequest) updates) => super.copyWith((message) => updates(message as SpendP2qhRequest)) as SpendP2qhRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SpendP2qhRequest create() => SpendP2qhRequest._();
  SpendP2qhRequest createEmptyInstance() => create();
  static $pb.PbList<SpendP2qhRequest> createRepeated() => $pb.PbList<SpendP2qhRequest>();
  @$core.pragma('dart2js:noInline')
  static SpendP2qhRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SpendP2qhRequest>(create);
  static SpendP2qhRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get vout => $_getIZ(1);
  @$pb.TagNumber(2)
  set vout($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasVout() => $_has(1);
  @$pb.TagNumber(2)
  void clearVout() => clearField(2);

  /// Destination address for the spend.
  @$pb.TagNumber(3)
  $core.String get destination => $_getSZ(2);
  @$pb.TagNumber(3)
  set destination($core.String v) { $_setString(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasDestination() => $_has(2);
  @$pb.TagNumber(3)
  void clearDestination() => clearField(3);

  @$pb.TagNumber(4)
  $fixnum.Int64 get amountSats => $_getI64(3);
  @$pb.TagNumber(4)
  set amountSats($fixnum.Int64 v) { $_setInt64(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasAmountSats() => $_has(3);
  @$pb.TagNumber(4)
  void clearAmountSats() => clearField(4);

  /// Absolute fee in sats. If unset, a small default fee is used. The remainder
  /// (`prevout_value - amount_sats - fee`) is returned as change to a freshly
  /// minted P2QH address of the same scheme, not burned as fee. Sub-dust change
  /// folds back into the fee.
  @$pb.TagNumber(5)
  $0.UInt64Value get feeSats => $_getN(4);
  @$pb.TagNumber(5)
  set feeSats($0.UInt64Value v) { setField(5, v); }
  @$pb.TagNumber(5)
  $core.bool hasFeeSats() => $_has(4);
  @$pb.TagNumber(5)
  void clearFeeSats() => clearField(5);
  @$pb.TagNumber(5)
  $0.UInt64Value ensureFeeSats() => $_ensure(4);
}

class SpendP2qhResponse extends $pb.GeneratedMessage {
  factory SpendP2qhResponse({
    $1.ReverseHex? txid,
    $core.String? changeAddress,
    $fixnum.Int64? changeSats,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (changeAddress != null) {
      $result.changeAddress = changeAddress;
    }
    if (changeSats != null) {
      $result.changeSats = changeSats;
    }
    return $result;
  }
  SpendP2qhResponse._() : super();
  factory SpendP2qhResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SpendP2qhResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SpendP2qhResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..aOS(2, _omitFieldNames ? '' : 'changeAddress')
    ..a<$fixnum.Int64>(3, _omitFieldNames ? '' : 'changeSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SpendP2qhResponse clone() => SpendP2qhResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SpendP2qhResponse copyWith(void Function(SpendP2qhResponse) updates) => super.copyWith((message) => updates(message as SpendP2qhResponse)) as SpendP2qhResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SpendP2qhResponse create() => SpendP2qhResponse._();
  SpendP2qhResponse createEmptyInstance() => create();
  static $pb.PbList<SpendP2qhResponse> createRepeated() => $pb.PbList<SpendP2qhResponse>();
  @$core.pragma('dart2js:noInline')
  static SpendP2qhResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SpendP2qhResponse>(create);
  static SpendP2qhResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  /// The P2QH change address the remainder was sent to, if a change output was
  /// created. Empty on a full drain or when sub-dust change folded into the fee.
  @$pb.TagNumber(2)
  $core.String get changeAddress => $_getSZ(1);
  @$pb.TagNumber(2)
  set changeAddress($core.String v) { $_setString(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasChangeAddress() => $_has(1);
  @$pb.TagNumber(2)
  void clearChangeAddress() => clearField(2);

  /// The change amount in sats (0 when there is no change output).
  @$pb.TagNumber(3)
  $fixnum.Int64 get changeSats => $_getI64(2);
  @$pb.TagNumber(3)
  set changeSats($fixnum.Int64 v) { $_setInt64(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasChangeSats() => $_has(2);
  @$pb.TagNumber(3)
  void clearChangeSats() => clearField(3);
}

class VaultConfig extends $pb.GeneratedMessage {
  factory VaultConfig({
    $1.Hex? triggerPubkey,
    $core.String? recoveryKey,
    $core.String? recoveryAddress,
    $core.int? spendDelayBlocks,
    $core.String? vaultAddress,
  }) {
    final $result = create();
    if (triggerPubkey != null) {
      $result.triggerPubkey = triggerPubkey;
    }
    if (recoveryKey != null) {
      $result.recoveryKey = recoveryKey;
    }
    if (recoveryAddress != null) {
      $result.recoveryAddress = recoveryAddress;
    }
    if (spendDelayBlocks != null) {
      $result.spendDelayBlocks = spendDelayBlocks;
    }
    if (vaultAddress != null) {
      $result.vaultAddress = vaultAddress;
    }
    return $result;
  }
  VaultConfig._() : super();
  factory VaultConfig.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory VaultConfig.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'VaultConfig', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.Hex>(1, _omitFieldNames ? '' : 'triggerPubkey', subBuilder: $1.Hex.create)
    ..aOS(2, _omitFieldNames ? '' : 'recoveryKey')
    ..aOS(3, _omitFieldNames ? '' : 'recoveryAddress')
    ..a<$core.int>(4, _omitFieldNames ? '' : 'spendDelayBlocks', $pb.PbFieldType.OU3)
    ..aOS(5, _omitFieldNames ? '' : 'vaultAddress')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  VaultConfig clone() => VaultConfig()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  VaultConfig copyWith(void Function(VaultConfig) updates) => super.copyWith((message) => updates(message as VaultConfig)) as VaultConfig;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static VaultConfig create() => VaultConfig._();
  VaultConfig createEmptyInstance() => create();
  static $pb.PbList<VaultConfig> createRepeated() => $pb.PbList<VaultConfig>();
  @$core.pragma('dart2js:noInline')
  static VaultConfig getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<VaultConfig>(create);
  static VaultConfig? _defaultInstance;

  /// Key #1: x-only pubkey that authorises a withdrawal. Derived from the
  /// P2QH root.
  @$pb.TagNumber(1)
  $1.Hex get triggerPubkey => $_getN(0);
  @$pb.TagNumber(1)
  set triggerPubkey($1.Hex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTriggerPubkey() => $_has(0);
  @$pb.TagNumber(1)
  void clearTriggerPubkey() => clearField(1);
  @$pb.TagNumber(1)
  $1.Hex ensureTriggerPubkey() => $_ensure(0);

  /// Key #2, as given to `ConfigureVault` (address, xpub or descriptor).
  @$pb.TagNumber(2)
  $core.String get recoveryKey => $_getSZ(1);
  @$pb.TagNumber(2)
  set recoveryKey($core.String v) { $_setString(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasRecoveryKey() => $_has(1);
  @$pb.TagNumber(2)
  void clearRecoveryKey() => clearField(2);

  /// Where recovered coins land.
  @$pb.TagNumber(3)
  $core.String get recoveryAddress => $_getSZ(2);
  @$pb.TagNumber(3)
  set recoveryAddress($core.String v) { $_setString(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasRecoveryAddress() => $_has(2);
  @$pb.TagNumber(3)
  void clearRecoveryAddress() => clearField(3);

  /// Blocks a withdrawal must wait after its trigger confirms.
  @$pb.TagNumber(4)
  $core.int get spendDelayBlocks => $_getIZ(3);
  @$pb.TagNumber(4)
  set spendDelayBlocks($core.int v) { $_setUnsignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasSpendDelayBlocks() => $_has(3);
  @$pb.TagNumber(4)
  void clearSpendDelayBlocks() => clearField(4);

  /// Pay here to vault coins.
  @$pb.TagNumber(5)
  $core.String get vaultAddress => $_getSZ(4);
  @$pb.TagNumber(5)
  set vaultAddress($core.String v) { $_setString(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasVaultAddress() => $_has(4);
  @$pb.TagNumber(5)
  void clearVaultAddress() => clearField(5);
}

class VaultOutput extends $pb.GeneratedMessage {
  factory VaultOutput({
    $1.ReverseHex? txid,
    $core.int? vout,
    $fixnum.Int64? valueSats,
    VaultOutput_State? state,
    $core.int? confirmedHeight,
    $core.int? unlockHeight,
    $core.String? targetAddress,
    $fixnum.Int64? targetSats,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (vout != null) {
      $result.vout = vout;
    }
    if (valueSats != null) {
      $result.valueSats = valueSats;
    }
    if (state != null) {
      $result.state = state;
    }
    if (confirmedHeight != null) {
      $result.confirmedHeight = confirmedHeight;
    }
    if (unlockHeight != null) {
      $result.unlockHeight = unlockHeight;
    }
    if (targetAddress != null) {
      $result.targetAddress = targetAddress;
    }
    if (targetSats != null) {
      $result.targetSats = targetSats;
    }
    return $result;
  }
  VaultOutput._() : super();
  factory VaultOutput.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory VaultOutput.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'VaultOutput', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'vout', $pb.PbFieldType.OU3)
    ..a<$fixnum.Int64>(3, _omitFieldNames ? '' : 'valueSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..e<VaultOutput_State>(4, _omitFieldNames ? '' : 'state', $pb.PbFieldType.OE, defaultOrMaker: VaultOutput_State.STATE_UNSPECIFIED, valueOf: VaultOutput_State.valueOf, enumValues: VaultOutput_State.values)
    ..a<$core.int>(5, _omitFieldNames ? '' : 'confirmedHeight', $pb.PbFieldType.OU3)
    ..a<$core.int>(6, _omitFieldNames ? '' : 'unlockHeight', $pb.PbFieldType.OU3)
    ..aOS(7, _omitFieldNames ? '' : 'targetAddress')
    ..a<$fixnum.Int64>(8, _omitFieldNames ? '' : 'targetSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  VaultOutput clone() => VaultOutput()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  VaultOutput copyWith(void Function(VaultOutput) updates) => super.copyWith((message) => updates(message as VaultOutput)) as VaultOutput;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static VaultOutput create() => VaultOutput._();
  VaultOutput createEmptyInstance() => create();
  static $pb.PbList<VaultOutput> createRepeated() => $pb.PbList<VaultOutput>();
  @$core.pragma('dart2js:noInline')
  static VaultOutput getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<VaultOutput>(create);
  static VaultOutput? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get vout => $_getIZ(1);
  @$pb.TagNumber(2)
  set vout($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasVout() => $_has(1);
  @$pb.TagNumber(2)
  void clearVout() => clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get valueSats => $_getI64(2);
  @$pb.TagNumber(3)
  set valueSats($fixnum.Int64 v) { $_setInt64(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasValueSats() => $_has(2);
  @$pb.TagNumber(3)
  void clearValueSats() => clearField(3);

  @$pb.TagNumber(4)
  VaultOutput_State get state => $_getN(3);
  @$pb.TagNumber(4)
  set state(VaultOutput_State v) { setField(4, v); }
  @$pb.TagNumber(4)
  $core.bool hasState() => $_has(3);
  @$pb.TagNumber(4)
  void clearState() => clearField(4);

  /// 0 while unconfirmed.
  @$pb.TagNumber(5)
  $core.int get confirmedHeight => $_getIZ(4);
  @$pb.TagNumber(5)
  set confirmedHeight($core.int v) { $_setUnsignedInt32(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasConfirmedHeight() => $_has(4);
  @$pb.TagNumber(5)
  void clearConfirmedHeight() => clearField(5);

  /// Trigger outputs only: first height the withdrawal can complete at.
  @$pb.TagNumber(6)
  $core.int get unlockHeight => $_getIZ(5);
  @$pb.TagNumber(6)
  set unlockHeight($core.int v) { $_setUnsignedInt32(5, v); }
  @$pb.TagNumber(6)
  $core.bool hasUnlockHeight() => $_has(5);
  @$pb.TagNumber(6)
  void clearUnlockHeight() => clearField(6);

  @$pb.TagNumber(7)
  $core.String get targetAddress => $_getSZ(6);
  @$pb.TagNumber(7)
  set targetAddress($core.String v) { $_setString(6, v); }
  @$pb.TagNumber(7)
  $core.bool hasTargetAddress() => $_has(6);
  @$pb.TagNumber(7)
  void clearTargetAddress() => clearField(7);

  @$pb.TagNumber(8)
  $fixnum.Int64 get targetSats => $_getI64(7);
  @$pb.TagNumber(8)
  set targetSats($fixnum.Int64 v) { $_setInt64(7, v); }
  @$pb.TagNumber(8)
  $core.bool hasTargetSats() => $_has(7);
  @$pb.TagNumber(8)
  void clearTargetSats() => clearField(8);
}

class GetVaultInfoRequest extends $pb.GeneratedMessage {
  factory GetVaultInfoRequest() => create();
  GetVaultInfoRequest._() : super();
  factory GetVaultInfoRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetVaultInfoRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetVaultInfoRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetVaultInfoRequest clone() => GetVaultInfoRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetVaultInfoRequest copyWith(void Function(GetVaultInfoRequest) updates) => super.copyWith((message) => updates(message as GetVaultInfoRequest)) as GetVaultInfoRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetVaultInfoRequest create() => GetVaultInfoRequest._();
  GetVaultInfoRequest createEmptyInstance() => create();
  static $pb.PbList<GetVaultInfoRequest> createRepeated() => $pb.PbList<GetVaultInfoRequest>();
  @$core.pragma('dart2js:noInline')
  static GetVaultInfoRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetVaultInfoRequest>(create);
  static GetVaultInfoRequest? _defaultInstance;
}

class GetVaultInfoResponse extends $pb.GeneratedMessage {
  factory GetVaultInfoResponse({
    VaultConfig? config,
    $fixnum.Int64? vaultedSats,
    $fixnum.Int64? unvaultingSats,
    $core.Iterable<VaultOutput>? outputs,
    $core.int? tipHeight,
  }) {
    final $result = create();
    if (config != null) {
      $result.config = config;
    }
    if (vaultedSats != null) {
      $result.vaultedSats = vaultedSats;
    }
    if (unvaultingSats != null) {
      $result.unvaultingSats = unvaultingSats;
    }
    if (outputs != null) {
      $result.outputs.addAll(outputs);
    }
    if (tipHeight != null) {
      $result.tipHeight = tipHeight;
    }
    return $result;
  }
  GetVaultInfoResponse._() : super();
  factory GetVaultInfoResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetVaultInfoResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetVaultInfoResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<VaultConfig>(1, _omitFieldNames ? '' : 'config', subBuilder: VaultConfig.create)
    ..a<$fixnum.Int64>(2, _omitFieldNames ? '' : 'vaultedSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(3, _omitFieldNames ? '' : 'unvaultingSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..pc<VaultOutput>(4, _omitFieldNames ? '' : 'outputs', $pb.PbFieldType.PM, subBuilder: VaultOutput.create)
    ..a<$core.int>(5, _omitFieldNames ? '' : 'tipHeight', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetVaultInfoResponse clone() => GetVaultInfoResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetVaultInfoResponse copyWith(void Function(GetVaultInfoResponse) updates) => super.copyWith((message) => updates(message as GetVaultInfoResponse)) as GetVaultInfoResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetVaultInfoResponse create() => GetVaultInfoResponse._();
  GetVaultInfoResponse createEmptyInstance() => create();
  static $pb.PbList<GetVaultInfoResponse> createRepeated() => $pb.PbList<GetVaultInfoResponse>();
  @$core.pragma('dart2js:noInline')
  static GetVaultInfoResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetVaultInfoResponse>(create);
  static GetVaultInfoResponse? _defaultInstance;

  /// Unset until `ConfigureVault` has run.
  @$pb.TagNumber(1)
  VaultConfig get config => $_getN(0);
  @$pb.TagNumber(1)
  set config(VaultConfig v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasConfig() => $_has(0);
  @$pb.TagNumber(1)
  void clearConfig() => clearField(1);
  @$pb.TagNumber(1)
  VaultConfig ensureConfig() => $_ensure(0);

  @$pb.TagNumber(2)
  $fixnum.Int64 get vaultedSats => $_getI64(1);
  @$pb.TagNumber(2)
  set vaultedSats($fixnum.Int64 v) { $_setInt64(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasVaultedSats() => $_has(1);
  @$pb.TagNumber(2)
  void clearVaultedSats() => clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get unvaultingSats => $_getI64(2);
  @$pb.TagNumber(3)
  set unvaultingSats($fixnum.Int64 v) { $_setInt64(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasUnvaultingSats() => $_has(2);
  @$pb.TagNumber(3)
  void clearUnvaultingSats() => clearField(3);

  @$pb.TagNumber(4)
  $core.List<VaultOutput> get outputs => $_getList(3);

  @$pb.TagNumber(5)
  $core.int get tipHeight => $_getIZ(4);
  @$pb.TagNumber(5)
  set tipHeight($core.int v) { $_setUnsignedInt32(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasTipHeight() => $_has(4);
  @$pb.TagNumber(5)
  void clearTipHeight() => clearField(5);
}

class ConfigureVaultRequest extends $pb.GeneratedMessage {
  factory ConfigureVaultRequest({
    $core.String? recoveryKey,
    $core.int? spendDelayBlocks,
    $core.bool? probe,
  }) {
    final $result = create();
    if (recoveryKey != null) {
      $result.recoveryKey = recoveryKey;
    }
    if (spendDelayBlocks != null) {
      $result.spendDelayBlocks = spendDelayBlocks;
    }
    if (probe != null) {
      $result.probe = probe;
    }
    return $result;
  }
  ConfigureVaultRequest._() : super();
  factory ConfigureVaultRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ConfigureVaultRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ConfigureVaultRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'recoveryKey')
    ..a<$core.int>(2, _omitFieldNames ? '' : 'spendDelayBlocks', $pb.PbFieldType.OU3)
    ..aOB(3, _omitFieldNames ? '' : 'probe')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ConfigureVaultRequest clone() => ConfigureVaultRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ConfigureVaultRequest copyWith(void Function(ConfigureVaultRequest) updates) => super.copyWith((message) => updates(message as ConfigureVaultRequest)) as ConfigureVaultRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ConfigureVaultRequest create() => ConfigureVaultRequest._();
  ConfigureVaultRequest createEmptyInstance() => create();
  static $pb.PbList<ConfigureVaultRequest> createRepeated() => $pb.PbList<ConfigureVaultRequest>();
  @$core.pragma('dart2js:noInline')
  static ConfigureVaultRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ConfigureVaultRequest>(create);
  static ConfigureVaultRequest? _defaultInstance;

  /// Address, xpub/tpub, or descriptor. An extended key derives the first
  /// receive address of `tr(<key>/0/*)`.
  @$pb.TagNumber(1)
  $core.String get recoveryKey => $_getSZ(0);
  @$pb.TagNumber(1)
  set recoveryKey($core.String v) { $_setString(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasRecoveryKey() => $_has(0);
  @$pb.TagNumber(1)
  void clearRecoveryKey() => clearField(1);

  @$pb.TagNumber(2)
  $core.int get spendDelayBlocks => $_getIZ(1);
  @$pb.TagNumber(2)
  set spendDelayBlocks($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasSpendDelayBlocks() => $_has(1);
  @$pb.TagNumber(2)
  void clearSpendDelayBlocks() => clearField(2);

  /// Scan for the vault these parameters name without persisting anything:
  /// the response reports the address and how many outputs already pay it.
  @$pb.TagNumber(3)
  $core.bool get probe => $_getBF(2);
  @$pb.TagNumber(3)
  set probe($core.bool v) { $_setBool(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasProbe() => $_has(2);
  @$pb.TagNumber(3)
  void clearProbe() => clearField(3);
}

class ConfigureVaultResponse extends $pb.GeneratedMessage {
  factory ConfigureVaultResponse({
    VaultConfig? config,
    $core.int? discoveredOutputs,
  }) {
    final $result = create();
    if (config != null) {
      $result.config = config;
    }
    if (discoveredOutputs != null) {
      $result.discoveredOutputs = discoveredOutputs;
    }
    return $result;
  }
  ConfigureVaultResponse._() : super();
  factory ConfigureVaultResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ConfigureVaultResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ConfigureVaultResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<VaultConfig>(1, _omitFieldNames ? '' : 'config', subBuilder: VaultConfig.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'discoveredOutputs', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ConfigureVaultResponse clone() => ConfigureVaultResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ConfigureVaultResponse copyWith(void Function(ConfigureVaultResponse) updates) => super.copyWith((message) => updates(message as ConfigureVaultResponse)) as ConfigureVaultResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ConfigureVaultResponse create() => ConfigureVaultResponse._();
  ConfigureVaultResponse createEmptyInstance() => create();
  static $pb.PbList<ConfigureVaultResponse> createRepeated() => $pb.PbList<ConfigureVaultResponse>();
  @$core.pragma('dart2js:noInline')
  static ConfigureVaultResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ConfigureVaultResponse>(create);
  static ConfigureVaultResponse? _defaultInstance;

  @$pb.TagNumber(1)
  VaultConfig get config => $_getN(0);
  @$pb.TagNumber(1)
  set config(VaultConfig v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasConfig() => $_has(0);
  @$pb.TagNumber(1)
  void clearConfig() => clearField(1);
  @$pb.TagNumber(1)
  VaultConfig ensureConfig() => $_ensure(0);

  /// Unspent outputs already paying the vault address that are now tracked.
  @$pb.TagNumber(2)
  $core.int get discoveredOutputs => $_getIZ(1);
  @$pb.TagNumber(2)
  set discoveredOutputs($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasDiscoveredOutputs() => $_has(1);
  @$pb.TagNumber(2)
  void clearDiscoveredOutputs() => clearField(2);
}

class TriggerUnvaultRequest extends $pb.GeneratedMessage {
  factory TriggerUnvaultRequest({
    $1.ReverseHex? txid,
    $core.int? vout,
    $core.String? destination,
    $fixnum.Int64? amountSats,
    $0.UInt64Value? withdrawalFeeSats,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (vout != null) {
      $result.vout = vout;
    }
    if (destination != null) {
      $result.destination = destination;
    }
    if (amountSats != null) {
      $result.amountSats = amountSats;
    }
    if (withdrawalFeeSats != null) {
      $result.withdrawalFeeSats = withdrawalFeeSats;
    }
    return $result;
  }
  TriggerUnvaultRequest._() : super();
  factory TriggerUnvaultRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory TriggerUnvaultRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'TriggerUnvaultRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'vout', $pb.PbFieldType.OU3)
    ..aOS(3, _omitFieldNames ? '' : 'destination')
    ..a<$fixnum.Int64>(4, _omitFieldNames ? '' : 'amountSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOM<$0.UInt64Value>(5, _omitFieldNames ? '' : 'withdrawalFeeSats', subBuilder: $0.UInt64Value.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  TriggerUnvaultRequest clone() => TriggerUnvaultRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  TriggerUnvaultRequest copyWith(void Function(TriggerUnvaultRequest) updates) => super.copyWith((message) => updates(message as TriggerUnvaultRequest)) as TriggerUnvaultRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static TriggerUnvaultRequest create() => TriggerUnvaultRequest._();
  TriggerUnvaultRequest createEmptyInstance() => create();
  static $pb.PbList<TriggerUnvaultRequest> createRepeated() => $pb.PbList<TriggerUnvaultRequest>();
  @$core.pragma('dart2js:noInline')
  static TriggerUnvaultRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<TriggerUnvaultRequest>(create);
  static TriggerUnvaultRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get vout => $_getIZ(1);
  @$pb.TagNumber(2)
  set vout($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasVout() => $_has(1);
  @$pb.TagNumber(2)
  void clearVout() => clearField(2);

  @$pb.TagNumber(3)
  $core.String get destination => $_getSZ(2);
  @$pb.TagNumber(3)
  set destination($core.String v) { $_setString(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasDestination() => $_has(2);
  @$pb.TagNumber(3)
  void clearDestination() => clearField(3);

  /// Amount to withdraw. 0 withdraws the whole output; anything less leaves
  /// the remainder in the vault.
  @$pb.TagNumber(4)
  $fixnum.Int64 get amountSats => $_getI64(3);
  @$pb.TagNumber(4)
  set amountSats($fixnum.Int64 v) { $_setInt64(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasAmountSats() => $_has(3);
  @$pb.TagNumber(4)
  void clearAmountSats() => clearField(4);

  /// Fee of the final withdrawal transaction, taken from the withdrawn amount.
  /// Defaults to a small fixed fee.
  @$pb.TagNumber(5)
  $0.UInt64Value get withdrawalFeeSats => $_getN(4);
  @$pb.TagNumber(5)
  set withdrawalFeeSats($0.UInt64Value v) { setField(5, v); }
  @$pb.TagNumber(5)
  $core.bool hasWithdrawalFeeSats() => $_has(4);
  @$pb.TagNumber(5)
  void clearWithdrawalFeeSats() => clearField(5);
  @$pb.TagNumber(5)
  $0.UInt64Value ensureWithdrawalFeeSats() => $_ensure(4);
}

class TriggerUnvaultResponse extends $pb.GeneratedMessage {
  factory TriggerUnvaultResponse({
    $1.ReverseHex? txid,
    $core.int? triggerVout,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (triggerVout != null) {
      $result.triggerVout = triggerVout;
    }
    return $result;
  }
  TriggerUnvaultResponse._() : super();
  factory TriggerUnvaultResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory TriggerUnvaultResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'TriggerUnvaultResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'triggerVout', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  TriggerUnvaultResponse clone() => TriggerUnvaultResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  TriggerUnvaultResponse copyWith(void Function(TriggerUnvaultResponse) updates) => super.copyWith((message) => updates(message as TriggerUnvaultResponse)) as TriggerUnvaultResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static TriggerUnvaultResponse create() => TriggerUnvaultResponse._();
  TriggerUnvaultResponse createEmptyInstance() => create();
  static $pb.PbList<TriggerUnvaultResponse> createRepeated() => $pb.PbList<TriggerUnvaultResponse>();
  @$core.pragma('dart2js:noInline')
  static TriggerUnvaultResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<TriggerUnvaultResponse>(create);
  static TriggerUnvaultResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get triggerVout => $_getIZ(1);
  @$pb.TagNumber(2)
  set triggerVout($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasTriggerVout() => $_has(1);
  @$pb.TagNumber(2)
  void clearTriggerVout() => clearField(2);
}

class CompleteUnvaultRequest extends $pb.GeneratedMessage {
  factory CompleteUnvaultRequest({
    $1.ReverseHex? txid,
    $core.int? vout,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (vout != null) {
      $result.vout = vout;
    }
    return $result;
  }
  CompleteUnvaultRequest._() : super();
  factory CompleteUnvaultRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory CompleteUnvaultRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'CompleteUnvaultRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'vout', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  CompleteUnvaultRequest clone() => CompleteUnvaultRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  CompleteUnvaultRequest copyWith(void Function(CompleteUnvaultRequest) updates) => super.copyWith((message) => updates(message as CompleteUnvaultRequest)) as CompleteUnvaultRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CompleteUnvaultRequest create() => CompleteUnvaultRequest._();
  CompleteUnvaultRequest createEmptyInstance() => create();
  static $pb.PbList<CompleteUnvaultRequest> createRepeated() => $pb.PbList<CompleteUnvaultRequest>();
  @$core.pragma('dart2js:noInline')
  static CompleteUnvaultRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CompleteUnvaultRequest>(create);
  static CompleteUnvaultRequest? _defaultInstance;

  /// The trigger output.
  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get vout => $_getIZ(1);
  @$pb.TagNumber(2)
  set vout($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasVout() => $_has(1);
  @$pb.TagNumber(2)
  void clearVout() => clearField(2);
}

class CompleteUnvaultResponse extends $pb.GeneratedMessage {
  factory CompleteUnvaultResponse({
    $1.ReverseHex? txid,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    return $result;
  }
  CompleteUnvaultResponse._() : super();
  factory CompleteUnvaultResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory CompleteUnvaultResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'CompleteUnvaultResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  CompleteUnvaultResponse clone() => CompleteUnvaultResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  CompleteUnvaultResponse copyWith(void Function(CompleteUnvaultResponse) updates) => super.copyWith((message) => updates(message as CompleteUnvaultResponse)) as CompleteUnvaultResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CompleteUnvaultResponse create() => CompleteUnvaultResponse._();
  CompleteUnvaultResponse createEmptyInstance() => create();
  static $pb.PbList<CompleteUnvaultResponse> createRepeated() => $pb.PbList<CompleteUnvaultResponse>();
  @$core.pragma('dart2js:noInline')
  static CompleteUnvaultResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CompleteUnvaultResponse>(create);
  static CompleteUnvaultResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);
}

class RecoverVaultRequest extends $pb.GeneratedMessage {
  factory RecoverVaultRequest({
    $1.ReverseHex? txid,
    $core.int? vout,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (vout != null) {
      $result.vout = vout;
    }
    return $result;
  }
  RecoverVaultRequest._() : super();
  factory RecoverVaultRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory RecoverVaultRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'RecoverVaultRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'vout', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  RecoverVaultRequest clone() => RecoverVaultRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  RecoverVaultRequest copyWith(void Function(RecoverVaultRequest) updates) => super.copyWith((message) => updates(message as RecoverVaultRequest)) as RecoverVaultRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static RecoverVaultRequest create() => RecoverVaultRequest._();
  RecoverVaultRequest createEmptyInstance() => create();
  static $pb.PbList<RecoverVaultRequest> createRepeated() => $pb.PbList<RecoverVaultRequest>();
  @$core.pragma('dart2js:noInline')
  static RecoverVaultRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<RecoverVaultRequest>(create);
  static RecoverVaultRequest? _defaultInstance;

  /// A vaulted or unvaulting output.
  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get vout => $_getIZ(1);
  @$pb.TagNumber(2)
  set vout($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasVout() => $_has(1);
  @$pb.TagNumber(2)
  void clearVout() => clearField(2);
}

class RecoverVaultResponse extends $pb.GeneratedMessage {
  factory RecoverVaultResponse({
    $1.ReverseHex? txid,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    return $result;
  }
  RecoverVaultResponse._() : super();
  factory RecoverVaultResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory RecoverVaultResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'RecoverVaultResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  RecoverVaultResponse clone() => RecoverVaultResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  RecoverVaultResponse copyWith(void Function(RecoverVaultResponse) updates) => super.copyWith((message) => updates(message as RecoverVaultResponse)) as RecoverVaultResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static RecoverVaultResponse create() => RecoverVaultResponse._();
  RecoverVaultResponse createEmptyInstance() => create();
  static $pb.PbList<RecoverVaultResponse> createRepeated() => $pb.PbList<RecoverVaultResponse>();
  @$core.pragma('dart2js:noInline')
  static RecoverVaultResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<RecoverVaultResponse>(create);
  static RecoverVaultResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);
}

class Bip360ServiceApi {
  $pb.RpcClient _client;
  Bip360ServiceApi(this._client);

  $async.Future<SetP2qhRootResponse> setP2qhRoot($pb.ClientContext? ctx, SetP2qhRootRequest request) =>
    _client.invoke<SetP2qhRootResponse>(ctx, 'Bip360Service', 'SetP2qhRoot', request, SetP2qhRootResponse())
  ;
  $async.Future<RescanP2qhResponse> rescanP2qh($pb.ClientContext? ctx, RescanP2qhRequest request) =>
    _client.invoke<RescanP2qhResponse>(ctx, 'Bip360Service', 'RescanP2qh', request, RescanP2qhResponse())
  ;
  $async.Future<GetP2qhStatusResponse> getP2qhStatus($pb.ClientContext? ctx, GetP2qhStatusRequest request) =>
    _client.invoke<GetP2qhStatusResponse>(ctx, 'Bip360Service', 'GetP2qhStatus', request, GetP2qhStatusResponse())
  ;
  $async.Future<CreateP2qhAddressResponse> createP2qhAddress($pb.ClientContext? ctx, CreateP2qhAddressRequest request) =>
    _client.invoke<CreateP2qhAddressResponse>(ctx, 'Bip360Service', 'CreateP2qhAddress', request, CreateP2qhAddressResponse())
  ;
  $async.Future<ListP2qhOutputsResponse> listP2qhOutputs($pb.ClientContext? ctx, ListP2qhOutputsRequest request) =>
    _client.invoke<ListP2qhOutputsResponse>(ctx, 'Bip360Service', 'ListP2qhOutputs', request, ListP2qhOutputsResponse())
  ;
  $async.Future<SpendP2qhResponse> spendP2qh($pb.ClientContext? ctx, SpendP2qhRequest request) =>
    _client.invoke<SpendP2qhResponse>(ctx, 'Bip360Service', 'SpendP2qh', request, SpendP2qhResponse())
  ;
  $async.Future<GetVaultInfoResponse> getVaultInfo($pb.ClientContext? ctx, GetVaultInfoRequest request) =>
    _client.invoke<GetVaultInfoResponse>(ctx, 'Bip360Service', 'GetVaultInfo', request, GetVaultInfoResponse())
  ;
  $async.Future<ConfigureVaultResponse> configureVault($pb.ClientContext? ctx, ConfigureVaultRequest request) =>
    _client.invoke<ConfigureVaultResponse>(ctx, 'Bip360Service', 'ConfigureVault', request, ConfigureVaultResponse())
  ;
  $async.Future<TriggerUnvaultResponse> triggerUnvault($pb.ClientContext? ctx, TriggerUnvaultRequest request) =>
    _client.invoke<TriggerUnvaultResponse>(ctx, 'Bip360Service', 'TriggerUnvault', request, TriggerUnvaultResponse())
  ;
  $async.Future<CompleteUnvaultResponse> completeUnvault($pb.ClientContext? ctx, CompleteUnvaultRequest request) =>
    _client.invoke<CompleteUnvaultResponse>(ctx, 'Bip360Service', 'CompleteUnvault', request, CompleteUnvaultResponse())
  ;
  $async.Future<RecoverVaultResponse> recoverVault($pb.ClientContext? ctx, RecoverVaultRequest request) =>
    _client.invoke<RecoverVaultResponse>(ctx, 'Bip360Service', 'RecoverVault', request, RecoverVaultResponse())
  ;
}


const _omitFieldNames = $core.bool.fromEnvironment('protobuf.omit_field_names');
const _omitMessageNames = $core.bool.fromEnvironment('protobuf.omit_message_names');
