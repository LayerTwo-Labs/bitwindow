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
import 'package:protobuf/well_known_types/google/protobuf/wrappers.pb.dart' as $0;

import '../../common/v1/common.pb.dart' as $2;
import 'block_producer.pbenum.dart';
import 'common.pb.dart' as $1;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

export 'block_producer.pbenum.dart';

class CreateSidechainProposalRequest extends $pb.GeneratedMessage {
  factory CreateSidechainProposalRequest({
    $0.UInt32Value? sidechainId,
    $1.SidechainDeclaration? declaration,
  }) {
    final result = CreateSidechainProposalRequest._();
    if (sidechainId != null) result.sidechainId = sidechainId;
    if (declaration != null) result.declaration = declaration;
    return result;
  }

  CreateSidechainProposalRequest._();

  factory CreateSidechainProposalRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CreateSidechainProposalRequest()..mergeFromBuffer(data, registry);
  factory CreateSidechainProposalRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CreateSidechainProposalRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'CreateSidechainProposalRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: CreateSidechainProposalRequest.$_createMessage)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'sidechainId', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$1.SidechainDeclaration>(2, _omitFieldNames ? '' : 'declaration',
        subBuilder: $1.SidechainDeclaration.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateSidechainProposalRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateSidechainProposalRequest copyWith(void Function(CreateSidechainProposalRequest) updates) =>
      super.copyWith((message) => updates(message as CreateSidechainProposalRequest)) as CreateSidechainProposalRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use CreateSidechainProposalRequest() / CreateSidechainProposalRequest.new instead')
  static CreateSidechainProposalRequest create() => CreateSidechainProposalRequest._();
  static $pb.GeneratedMessage $_createMessage() => CreateSidechainProposalRequest._();
  @$core.override
  CreateSidechainProposalRequest createEmptyInstance() => CreateSidechainProposalRequest._();
  @$core.pragma('dart2js:noInline')
  static CreateSidechainProposalRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<CreateSidechainProposalRequest>(CreateSidechainProposalRequest.$_createMessage);
  static CreateSidechainProposalRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $0.UInt32Value get sidechainId => $_getN(0);
  @$pb.TagNumber(1)
  set sidechainId($0.UInt32Value value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSidechainId() => $_has(0);
  @$pb.TagNumber(1)
  void clearSidechainId() => $_clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureSidechainId() => $_ensure(0);

  @$pb.TagNumber(2)
  $1.SidechainDeclaration get declaration => $_getN(1);
  @$pb.TagNumber(2)
  set declaration($1.SidechainDeclaration value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasDeclaration() => $_has(1);
  @$pb.TagNumber(2)
  void clearDeclaration() => $_clearField(2);
  @$pb.TagNumber(2)
  $1.SidechainDeclaration ensureDeclaration() => $_ensure(1);
}

class CreateSidechainProposalResponse_Confirmed extends $pb.GeneratedMessage {
  factory CreateSidechainProposalResponse_Confirmed({
    $2.ReverseHex? blockHash,
    $0.UInt32Value? confirmations,
    $0.UInt32Value? height,
    $1.OutPoint? outpoint,
    $2.ReverseHex? prevBlockHash,
  }) {
    final result = CreateSidechainProposalResponse_Confirmed._();
    if (blockHash != null) result.blockHash = blockHash;
    if (confirmations != null) result.confirmations = confirmations;
    if (height != null) result.height = height;
    if (outpoint != null) result.outpoint = outpoint;
    if (prevBlockHash != null) result.prevBlockHash = prevBlockHash;
    return result;
  }

  CreateSidechainProposalResponse_Confirmed._();

  factory CreateSidechainProposalResponse_Confirmed.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CreateSidechainProposalResponse_Confirmed()..mergeFromBuffer(data, registry);
  factory CreateSidechainProposalResponse_Confirmed.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CreateSidechainProposalResponse_Confirmed()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CreateSidechainProposalResponse.Confirmed',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: CreateSidechainProposalResponse_Confirmed.$_createMessage)
    ..aOM<$2.ReverseHex>(1, _omitFieldNames ? '' : 'blockHash', subBuilder: $2.ReverseHex.$_createMessage)
    ..aOM<$0.UInt32Value>(2, _omitFieldNames ? '' : 'confirmations', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$0.UInt32Value>(3, _omitFieldNames ? '' : 'height', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$1.OutPoint>(4, _omitFieldNames ? '' : 'outpoint', subBuilder: $1.OutPoint.$_createMessage)
    ..aOM<$2.ReverseHex>(5, _omitFieldNames ? '' : 'prevBlockHash', subBuilder: $2.ReverseHex.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateSidechainProposalResponse_Confirmed clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateSidechainProposalResponse_Confirmed copyWith(
          void Function(CreateSidechainProposalResponse_Confirmed) updates) =>
      super.copyWith((message) => updates(message as CreateSidechainProposalResponse_Confirmed))
          as CreateSidechainProposalResponse_Confirmed;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use CreateSidechainProposalResponse_Confirmed() / CreateSidechainProposalResponse_Confirmed.new instead')
  static CreateSidechainProposalResponse_Confirmed create() => CreateSidechainProposalResponse_Confirmed._();
  static $pb.GeneratedMessage $_createMessage() => CreateSidechainProposalResponse_Confirmed._();
  @$core.override
  CreateSidechainProposalResponse_Confirmed createEmptyInstance() => CreateSidechainProposalResponse_Confirmed._();
  @$core.pragma('dart2js:noInline')
  static CreateSidechainProposalResponse_Confirmed getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CreateSidechainProposalResponse_Confirmed>(
          CreateSidechainProposalResponse_Confirmed.$_createMessage);
  static CreateSidechainProposalResponse_Confirmed? _defaultInstance;

  @$pb.TagNumber(1)
  $2.ReverseHex get blockHash => $_getN(0);
  @$pb.TagNumber(1)
  set blockHash($2.ReverseHex value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasBlockHash() => $_has(0);
  @$pb.TagNumber(1)
  void clearBlockHash() => $_clearField(1);
  @$pb.TagNumber(1)
  $2.ReverseHex ensureBlockHash() => $_ensure(0);

  @$pb.TagNumber(2)
  $0.UInt32Value get confirmations => $_getN(1);
  @$pb.TagNumber(2)
  set confirmations($0.UInt32Value value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasConfirmations() => $_has(1);
  @$pb.TagNumber(2)
  void clearConfirmations() => $_clearField(2);
  @$pb.TagNumber(2)
  $0.UInt32Value ensureConfirmations() => $_ensure(1);

  @$pb.TagNumber(3)
  $0.UInt32Value get height => $_getN(2);
  @$pb.TagNumber(3)
  set height($0.UInt32Value value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasHeight() => $_has(2);
  @$pb.TagNumber(3)
  void clearHeight() => $_clearField(3);
  @$pb.TagNumber(3)
  $0.UInt32Value ensureHeight() => $_ensure(2);

  @$pb.TagNumber(4)
  $1.OutPoint get outpoint => $_getN(3);
  @$pb.TagNumber(4)
  set outpoint($1.OutPoint value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasOutpoint() => $_has(3);
  @$pb.TagNumber(4)
  void clearOutpoint() => $_clearField(4);
  @$pb.TagNumber(4)
  $1.OutPoint ensureOutpoint() => $_ensure(3);

  @$pb.TagNumber(5)
  $2.ReverseHex get prevBlockHash => $_getN(4);
  @$pb.TagNumber(5)
  set prevBlockHash($2.ReverseHex value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasPrevBlockHash() => $_has(4);
  @$pb.TagNumber(5)
  void clearPrevBlockHash() => $_clearField(5);
  @$pb.TagNumber(5)
  $2.ReverseHex ensurePrevBlockHash() => $_ensure(4);
}

class CreateSidechainProposalResponse_NotConfirmed extends $pb.GeneratedMessage {
  factory CreateSidechainProposalResponse_NotConfirmed({
    $2.ReverseHex? blockHash,
    $0.UInt32Value? height,
    $2.ReverseHex? prevBlockHash,
  }) {
    final result = CreateSidechainProposalResponse_NotConfirmed._();
    if (blockHash != null) result.blockHash = blockHash;
    if (height != null) result.height = height;
    if (prevBlockHash != null) result.prevBlockHash = prevBlockHash;
    return result;
  }

  CreateSidechainProposalResponse_NotConfirmed._();

  factory CreateSidechainProposalResponse_NotConfirmed.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CreateSidechainProposalResponse_NotConfirmed()..mergeFromBuffer(data, registry);
  factory CreateSidechainProposalResponse_NotConfirmed.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CreateSidechainProposalResponse_NotConfirmed()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(
      _omitMessageNames ? '' : 'CreateSidechainProposalResponse.NotConfirmed',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: CreateSidechainProposalResponse_NotConfirmed.$_createMessage)
    ..aOM<$2.ReverseHex>(1, _omitFieldNames ? '' : 'blockHash', subBuilder: $2.ReverseHex.$_createMessage)
    ..aOM<$0.UInt32Value>(2, _omitFieldNames ? '' : 'height', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$2.ReverseHex>(3, _omitFieldNames ? '' : 'prevBlockHash', subBuilder: $2.ReverseHex.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateSidechainProposalResponse_NotConfirmed clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateSidechainProposalResponse_NotConfirmed copyWith(
          void Function(CreateSidechainProposalResponse_NotConfirmed) updates) =>
      super.copyWith((message) => updates(message as CreateSidechainProposalResponse_NotConfirmed))
          as CreateSidechainProposalResponse_NotConfirmed;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated(
      'Use CreateSidechainProposalResponse_NotConfirmed() / CreateSidechainProposalResponse_NotConfirmed.new instead')
  static CreateSidechainProposalResponse_NotConfirmed create() => CreateSidechainProposalResponse_NotConfirmed._();
  static $pb.GeneratedMessage $_createMessage() => CreateSidechainProposalResponse_NotConfirmed._();
  @$core.override
  CreateSidechainProposalResponse_NotConfirmed createEmptyInstance() =>
      CreateSidechainProposalResponse_NotConfirmed._();
  @$core.pragma('dart2js:noInline')
  static CreateSidechainProposalResponse_NotConfirmed getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CreateSidechainProposalResponse_NotConfirmed>(
          CreateSidechainProposalResponse_NotConfirmed.$_createMessage);
  static CreateSidechainProposalResponse_NotConfirmed? _defaultInstance;

  @$pb.TagNumber(1)
  $2.ReverseHex get blockHash => $_getN(0);
  @$pb.TagNumber(1)
  set blockHash($2.ReverseHex value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasBlockHash() => $_has(0);
  @$pb.TagNumber(1)
  void clearBlockHash() => $_clearField(1);
  @$pb.TagNumber(1)
  $2.ReverseHex ensureBlockHash() => $_ensure(0);

  @$pb.TagNumber(2)
  $0.UInt32Value get height => $_getN(1);
  @$pb.TagNumber(2)
  set height($0.UInt32Value value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasHeight() => $_has(1);
  @$pb.TagNumber(2)
  void clearHeight() => $_clearField(2);
  @$pb.TagNumber(2)
  $0.UInt32Value ensureHeight() => $_ensure(1);

  @$pb.TagNumber(3)
  $2.ReverseHex get prevBlockHash => $_getN(2);
  @$pb.TagNumber(3)
  set prevBlockHash($2.ReverseHex value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasPrevBlockHash() => $_has(2);
  @$pb.TagNumber(3)
  void clearPrevBlockHash() => $_clearField(3);
  @$pb.TagNumber(3)
  $2.ReverseHex ensurePrevBlockHash() => $_ensure(2);
}

enum CreateSidechainProposalResponse_Event { confirmed, notConfirmed, notSet }

class CreateSidechainProposalResponse extends $pb.GeneratedMessage {
  factory CreateSidechainProposalResponse({
    CreateSidechainProposalResponse_Confirmed? confirmed,
    CreateSidechainProposalResponse_NotConfirmed? notConfirmed,
  }) {
    final result = CreateSidechainProposalResponse._();
    if (confirmed != null) result.confirmed = confirmed;
    if (notConfirmed != null) result.notConfirmed = notConfirmed;
    return result;
  }

  CreateSidechainProposalResponse._();

  factory CreateSidechainProposalResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CreateSidechainProposalResponse()..mergeFromBuffer(data, registry);
  factory CreateSidechainProposalResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      CreateSidechainProposalResponse()..mergeFromJson(json, registry);

  static const $core.Map<$core.int, CreateSidechainProposalResponse_Event> _CreateSidechainProposalResponse_EventByTag =
      {
    1: CreateSidechainProposalResponse_Event.confirmed,
    2: CreateSidechainProposalResponse_Event.notConfirmed,
    0: CreateSidechainProposalResponse_Event.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'CreateSidechainProposalResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: CreateSidechainProposalResponse.$_createMessage)
    ..oo(0, [1, 2])
    ..aOM<CreateSidechainProposalResponse_Confirmed>(1, _omitFieldNames ? '' : 'confirmed',
        subBuilder: CreateSidechainProposalResponse_Confirmed.$_createMessage)
    ..aOM<CreateSidechainProposalResponse_NotConfirmed>(2, _omitFieldNames ? '' : 'notConfirmed',
        subBuilder: CreateSidechainProposalResponse_NotConfirmed.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateSidechainProposalResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  CreateSidechainProposalResponse copyWith(void Function(CreateSidechainProposalResponse) updates) =>
      super.copyWith((message) => updates(message as CreateSidechainProposalResponse))
          as CreateSidechainProposalResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use CreateSidechainProposalResponse() / CreateSidechainProposalResponse.new instead')
  static CreateSidechainProposalResponse create() => CreateSidechainProposalResponse._();
  static $pb.GeneratedMessage $_createMessage() => CreateSidechainProposalResponse._();
  @$core.override
  CreateSidechainProposalResponse createEmptyInstance() => CreateSidechainProposalResponse._();
  @$core.pragma('dart2js:noInline')
  static CreateSidechainProposalResponse getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CreateSidechainProposalResponse>(
          CreateSidechainProposalResponse.$_createMessage);
  static CreateSidechainProposalResponse? _defaultInstance;

  @$pb.TagNumber(1)
  @$pb.TagNumber(2)
  CreateSidechainProposalResponse_Event whichEvent() => _CreateSidechainProposalResponse_EventByTag[$_whichOneof(0)]!;
  @$pb.TagNumber(1)
  @$pb.TagNumber(2)
  void clearEvent() => $_clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  CreateSidechainProposalResponse_Confirmed get confirmed => $_getN(0);
  @$pb.TagNumber(1)
  set confirmed(CreateSidechainProposalResponse_Confirmed value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasConfirmed() => $_has(0);
  @$pb.TagNumber(1)
  void clearConfirmed() => $_clearField(1);
  @$pb.TagNumber(1)
  CreateSidechainProposalResponse_Confirmed ensureConfirmed() => $_ensure(0);

  @$pb.TagNumber(2)
  CreateSidechainProposalResponse_NotConfirmed get notConfirmed => $_getN(1);
  @$pb.TagNumber(2)
  set notConfirmed(CreateSidechainProposalResponse_NotConfirmed value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasNotConfirmed() => $_has(1);
  @$pb.TagNumber(2)
  void clearNotConfirmed() => $_clearField(2);
  @$pb.TagNumber(2)
  CreateSidechainProposalResponse_NotConfirmed ensureNotConfirmed() => $_ensure(1);
}

class SubmitSidechainProposalRequest extends $pb.GeneratedMessage {
  factory SubmitSidechainProposalRequest({
    $0.UInt32Value? sidechainId,
    $1.SidechainDeclaration? declaration,
  }) {
    final result = SubmitSidechainProposalRequest._();
    if (sidechainId != null) result.sidechainId = sidechainId;
    if (declaration != null) result.declaration = declaration;
    return result;
  }

  SubmitSidechainProposalRequest._();

  factory SubmitSidechainProposalRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SubmitSidechainProposalRequest()..mergeFromBuffer(data, registry);
  factory SubmitSidechainProposalRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SubmitSidechainProposalRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SubmitSidechainProposalRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SubmitSidechainProposalRequest.$_createMessage)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'sidechainId', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$1.SidechainDeclaration>(2, _omitFieldNames ? '' : 'declaration',
        subBuilder: $1.SidechainDeclaration.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SubmitSidechainProposalRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SubmitSidechainProposalRequest copyWith(void Function(SubmitSidechainProposalRequest) updates) =>
      super.copyWith((message) => updates(message as SubmitSidechainProposalRequest)) as SubmitSidechainProposalRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SubmitSidechainProposalRequest() / SubmitSidechainProposalRequest.new instead')
  static SubmitSidechainProposalRequest create() => SubmitSidechainProposalRequest._();
  static $pb.GeneratedMessage $_createMessage() => SubmitSidechainProposalRequest._();
  @$core.override
  SubmitSidechainProposalRequest createEmptyInstance() => SubmitSidechainProposalRequest._();
  @$core.pragma('dart2js:noInline')
  static SubmitSidechainProposalRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SubmitSidechainProposalRequest>(SubmitSidechainProposalRequest.$_createMessage);
  static SubmitSidechainProposalRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $0.UInt32Value get sidechainId => $_getN(0);
  @$pb.TagNumber(1)
  set sidechainId($0.UInt32Value value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSidechainId() => $_has(0);
  @$pb.TagNumber(1)
  void clearSidechainId() => $_clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureSidechainId() => $_ensure(0);

  @$pb.TagNumber(2)
  $1.SidechainDeclaration get declaration => $_getN(1);
  @$pb.TagNumber(2)
  set declaration($1.SidechainDeclaration value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasDeclaration() => $_has(1);
  @$pb.TagNumber(2)
  void clearDeclaration() => $_clearField(2);
  @$pb.TagNumber(2)
  $1.SidechainDeclaration ensureDeclaration() => $_ensure(1);
}

class SubmitSidechainProposalResponse extends $pb.GeneratedMessage {
  factory SubmitSidechainProposalResponse() => SubmitSidechainProposalResponse._();

  SubmitSidechainProposalResponse._();

  factory SubmitSidechainProposalResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SubmitSidechainProposalResponse()..mergeFromBuffer(data, registry);
  factory SubmitSidechainProposalResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SubmitSidechainProposalResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SubmitSidechainProposalResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SubmitSidechainProposalResponse.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SubmitSidechainProposalResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SubmitSidechainProposalResponse copyWith(void Function(SubmitSidechainProposalResponse) updates) =>
      super.copyWith((message) => updates(message as SubmitSidechainProposalResponse))
          as SubmitSidechainProposalResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SubmitSidechainProposalResponse() / SubmitSidechainProposalResponse.new instead')
  static SubmitSidechainProposalResponse create() => SubmitSidechainProposalResponse._();
  static $pb.GeneratedMessage $_createMessage() => SubmitSidechainProposalResponse._();
  @$core.override
  SubmitSidechainProposalResponse createEmptyInstance() => SubmitSidechainProposalResponse._();
  @$core.pragma('dart2js:noInline')
  static SubmitSidechainProposalResponse getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SubmitSidechainProposalResponse>(
          SubmitSidechainProposalResponse.$_createMessage);
  static SubmitSidechainProposalResponse? _defaultInstance;
}

class SidechainAck extends $pb.GeneratedMessage {
  factory SidechainAck({
    $0.UInt32Value? sidechainNumber,
    $2.ReverseHex? descriptionSha256dHash,
  }) {
    final result = SidechainAck._();
    if (sidechainNumber != null) result.sidechainNumber = sidechainNumber;
    if (descriptionSha256dHash != null) result.descriptionSha256dHash = descriptionSha256dHash;
    return result;
  }

  SidechainAck._();

  factory SidechainAck.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SidechainAck()..mergeFromBuffer(data, registry);
  factory SidechainAck.fromJson($core.String json, [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SidechainAck()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SidechainAck',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SidechainAck.$_createMessage)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'sidechainNumber', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$2.ReverseHex>(2, _omitFieldNames ? '' : 'descriptionSha256dHash', subBuilder: $2.ReverseHex.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SidechainAck clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SidechainAck copyWith(void Function(SidechainAck) updates) =>
      super.copyWith((message) => updates(message as SidechainAck)) as SidechainAck;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SidechainAck() / SidechainAck.new instead')
  static SidechainAck create() => SidechainAck._();
  static $pb.GeneratedMessage $_createMessage() => SidechainAck._();
  @$core.override
  SidechainAck createEmptyInstance() => SidechainAck._();
  @$core.pragma('dart2js:noInline')
  static SidechainAck getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SidechainAck>(SidechainAck.$_createMessage);
  static SidechainAck? _defaultInstance;

  @$pb.TagNumber(1)
  $0.UInt32Value get sidechainNumber => $_getN(0);
  @$pb.TagNumber(1)
  set sidechainNumber($0.UInt32Value value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSidechainNumber() => $_has(0);
  @$pb.TagNumber(1)
  void clearSidechainNumber() => $_clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureSidechainNumber() => $_ensure(0);

  @$pb.TagNumber(2)
  $2.ReverseHex get descriptionSha256dHash => $_getN(1);
  @$pb.TagNumber(2)
  set descriptionSha256dHash($2.ReverseHex value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasDescriptionSha256dHash() => $_has(1);
  @$pb.TagNumber(2)
  void clearDescriptionSha256dHash() => $_clearField(2);
  @$pb.TagNumber(2)
  $2.ReverseHex ensureDescriptionSha256dHash() => $_ensure(1);
}

class SetSidechainAckRequest extends $pb.GeneratedMessage {
  factory SetSidechainAckRequest({
    $0.UInt32Value? sidechainNumber,
    $2.ReverseHex? descriptionSha256dHash,
    $core.bool? ack,
  }) {
    final result = SetSidechainAckRequest._();
    if (sidechainNumber != null) result.sidechainNumber = sidechainNumber;
    if (descriptionSha256dHash != null) result.descriptionSha256dHash = descriptionSha256dHash;
    if (ack != null) result.ack = ack;
    return result;
  }

  SetSidechainAckRequest._();

  factory SetSidechainAckRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetSidechainAckRequest()..mergeFromBuffer(data, registry);
  factory SetSidechainAckRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetSidechainAckRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SetSidechainAckRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SetSidechainAckRequest.$_createMessage)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'sidechainNumber', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$2.ReverseHex>(2, _omitFieldNames ? '' : 'descriptionSha256dHash', subBuilder: $2.ReverseHex.$_createMessage)
    ..aOB(3, _omitFieldNames ? '' : 'ack')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetSidechainAckRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetSidechainAckRequest copyWith(void Function(SetSidechainAckRequest) updates) =>
      super.copyWith((message) => updates(message as SetSidechainAckRequest)) as SetSidechainAckRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SetSidechainAckRequest() / SetSidechainAckRequest.new instead')
  static SetSidechainAckRequest create() => SetSidechainAckRequest._();
  static $pb.GeneratedMessage $_createMessage() => SetSidechainAckRequest._();
  @$core.override
  SetSidechainAckRequest createEmptyInstance() => SetSidechainAckRequest._();
  @$core.pragma('dart2js:noInline')
  static SetSidechainAckRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SetSidechainAckRequest>(SetSidechainAckRequest.$_createMessage);
  static SetSidechainAckRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $0.UInt32Value get sidechainNumber => $_getN(0);
  @$pb.TagNumber(1)
  set sidechainNumber($0.UInt32Value value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSidechainNumber() => $_has(0);
  @$pb.TagNumber(1)
  void clearSidechainNumber() => $_clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureSidechainNumber() => $_ensure(0);

  @$pb.TagNumber(2)
  $2.ReverseHex get descriptionSha256dHash => $_getN(1);
  @$pb.TagNumber(2)
  set descriptionSha256dHash($2.ReverseHex value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasDescriptionSha256dHash() => $_has(1);
  @$pb.TagNumber(2)
  void clearDescriptionSha256dHash() => $_clearField(2);
  @$pb.TagNumber(2)
  $2.ReverseHex ensureDescriptionSha256dHash() => $_ensure(1);

  /// ACK the proposal if true, withdraw the ACK (NACK) if false.
  @$pb.TagNumber(3)
  $core.bool get ack => $_getBF(2);
  @$pb.TagNumber(3)
  set ack($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAck() => $_has(2);
  @$pb.TagNumber(3)
  void clearAck() => $_clearField(3);
}

class SetSidechainAckResponse extends $pb.GeneratedMessage {
  factory SetSidechainAckResponse() => SetSidechainAckResponse._();

  SetSidechainAckResponse._();

  factory SetSidechainAckResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetSidechainAckResponse()..mergeFromBuffer(data, registry);
  factory SetSidechainAckResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetSidechainAckResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SetSidechainAckResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SetSidechainAckResponse.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetSidechainAckResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetSidechainAckResponse copyWith(void Function(SetSidechainAckResponse) updates) =>
      super.copyWith((message) => updates(message as SetSidechainAckResponse)) as SetSidechainAckResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SetSidechainAckResponse() / SetSidechainAckResponse.new instead')
  static SetSidechainAckResponse create() => SetSidechainAckResponse._();
  static $pb.GeneratedMessage $_createMessage() => SetSidechainAckResponse._();
  @$core.override
  SetSidechainAckResponse createEmptyInstance() => SetSidechainAckResponse._();
  @$core.pragma('dart2js:noInline')
  static SetSidechainAckResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SetSidechainAckResponse>(SetSidechainAckResponse.$_createMessage);
  static SetSidechainAckResponse? _defaultInstance;
}

class SetAckAllProposalsRequest extends $pb.GeneratedMessage {
  factory SetAckAllProposalsRequest({
    AckAllProposalsPolicy? policy,
  }) {
    final result = SetAckAllProposalsRequest._();
    if (policy != null) result.policy = policy;
    return result;
  }

  SetAckAllProposalsRequest._();

  factory SetAckAllProposalsRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetAckAllProposalsRequest()..mergeFromBuffer(data, registry);
  factory SetAckAllProposalsRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetAckAllProposalsRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SetAckAllProposalsRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SetAckAllProposalsRequest.$_createMessage)
    ..aE<AckAllProposalsPolicy>(2, _omitFieldNames ? '' : 'policy', enumValues: AckAllProposalsPolicy.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetAckAllProposalsRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetAckAllProposalsRequest copyWith(void Function(SetAckAllProposalsRequest) updates) =>
      super.copyWith((message) => updates(message as SetAckAllProposalsRequest)) as SetAckAllProposalsRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SetAckAllProposalsRequest() / SetAckAllProposalsRequest.new instead')
  static SetAckAllProposalsRequest create() => SetAckAllProposalsRequest._();
  static $pb.GeneratedMessage $_createMessage() => SetAckAllProposalsRequest._();
  @$core.override
  SetAckAllProposalsRequest createEmptyInstance() => SetAckAllProposalsRequest._();
  @$core.pragma('dart2js:noInline')
  static SetAckAllProposalsRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SetAckAllProposalsRequest>(SetAckAllProposalsRequest.$_createMessage);
  static SetAckAllProposalsRequest? _defaultInstance;

  @$pb.TagNumber(2)
  AckAllProposalsPolicy get policy => $_getN(0);
  @$pb.TagNumber(2)
  set policy(AckAllProposalsPolicy value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasPolicy() => $_has(0);
  @$pb.TagNumber(2)
  void clearPolicy() => $_clearField(2);
}

class SetAckAllProposalsResponse extends $pb.GeneratedMessage {
  factory SetAckAllProposalsResponse() => SetAckAllProposalsResponse._();

  SetAckAllProposalsResponse._();

  factory SetAckAllProposalsResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetAckAllProposalsResponse()..mergeFromBuffer(data, registry);
  factory SetAckAllProposalsResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetAckAllProposalsResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SetAckAllProposalsResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SetAckAllProposalsResponse.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetAckAllProposalsResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetAckAllProposalsResponse copyWith(void Function(SetAckAllProposalsResponse) updates) =>
      super.copyWith((message) => updates(message as SetAckAllProposalsResponse)) as SetAckAllProposalsResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SetAckAllProposalsResponse() / SetAckAllProposalsResponse.new instead')
  static SetAckAllProposalsResponse create() => SetAckAllProposalsResponse._();
  static $pb.GeneratedMessage $_createMessage() => SetAckAllProposalsResponse._();
  @$core.override
  SetAckAllProposalsResponse createEmptyInstance() => SetAckAllProposalsResponse._();
  @$core.pragma('dart2js:noInline')
  static SetAckAllProposalsResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SetAckAllProposalsResponse>(SetAckAllProposalsResponse.$_createMessage);
  static SetAckAllProposalsResponse? _defaultInstance;
}

class SetWithdrawalBundlePolicyRequest extends $pb.GeneratedMessage {
  factory SetWithdrawalBundlePolicyRequest({
    WithdrawalBundlePolicy? policy,
  }) {
    final result = SetWithdrawalBundlePolicyRequest._();
    if (policy != null) result.policy = policy;
    return result;
  }

  SetWithdrawalBundlePolicyRequest._();

  factory SetWithdrawalBundlePolicyRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetWithdrawalBundlePolicyRequest()..mergeFromBuffer(data, registry);
  factory SetWithdrawalBundlePolicyRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetWithdrawalBundlePolicyRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SetWithdrawalBundlePolicyRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SetWithdrawalBundlePolicyRequest.$_createMessage)
    ..aE<WithdrawalBundlePolicy>(1, _omitFieldNames ? '' : 'policy', enumValues: WithdrawalBundlePolicy.values)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetWithdrawalBundlePolicyRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetWithdrawalBundlePolicyRequest copyWith(void Function(SetWithdrawalBundlePolicyRequest) updates) =>
      super.copyWith((message) => updates(message as SetWithdrawalBundlePolicyRequest))
          as SetWithdrawalBundlePolicyRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SetWithdrawalBundlePolicyRequest() / SetWithdrawalBundlePolicyRequest.new instead')
  static SetWithdrawalBundlePolicyRequest create() => SetWithdrawalBundlePolicyRequest._();
  static $pb.GeneratedMessage $_createMessage() => SetWithdrawalBundlePolicyRequest._();
  @$core.override
  SetWithdrawalBundlePolicyRequest createEmptyInstance() => SetWithdrawalBundlePolicyRequest._();
  @$core.pragma('dart2js:noInline')
  static SetWithdrawalBundlePolicyRequest getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SetWithdrawalBundlePolicyRequest>(
          SetWithdrawalBundlePolicyRequest.$_createMessage);
  static SetWithdrawalBundlePolicyRequest? _defaultInstance;

  @$pb.TagNumber(1)
  WithdrawalBundlePolicy get policy => $_getN(0);
  @$pb.TagNumber(1)
  set policy(WithdrawalBundlePolicy value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasPolicy() => $_has(0);
  @$pb.TagNumber(1)
  void clearPolicy() => $_clearField(1);
}

class SetWithdrawalBundlePolicyResponse extends $pb.GeneratedMessage {
  factory SetWithdrawalBundlePolicyResponse() => SetWithdrawalBundlePolicyResponse._();

  SetWithdrawalBundlePolicyResponse._();

  factory SetWithdrawalBundlePolicyResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetWithdrawalBundlePolicyResponse()..mergeFromBuffer(data, registry);
  factory SetWithdrawalBundlePolicyResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetWithdrawalBundlePolicyResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SetWithdrawalBundlePolicyResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SetWithdrawalBundlePolicyResponse.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetWithdrawalBundlePolicyResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetWithdrawalBundlePolicyResponse copyWith(void Function(SetWithdrawalBundlePolicyResponse) updates) =>
      super.copyWith((message) => updates(message as SetWithdrawalBundlePolicyResponse))
          as SetWithdrawalBundlePolicyResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SetWithdrawalBundlePolicyResponse() / SetWithdrawalBundlePolicyResponse.new instead')
  static SetWithdrawalBundlePolicyResponse create() => SetWithdrawalBundlePolicyResponse._();
  static $pb.GeneratedMessage $_createMessage() => SetWithdrawalBundlePolicyResponse._();
  @$core.override
  SetWithdrawalBundlePolicyResponse createEmptyInstance() => SetWithdrawalBundlePolicyResponse._();
  @$core.pragma('dart2js:noInline')
  static SetWithdrawalBundlePolicyResponse getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SetWithdrawalBundlePolicyResponse>(
          SetWithdrawalBundlePolicyResponse.$_createMessage);
  static SetWithdrawalBundlePolicyResponse? _defaultInstance;
}

class WithdrawalBundleAck extends $pb.GeneratedMessage {
  factory WithdrawalBundleAck({
    $0.UInt32Value? sidechainNumber,
    $2.ConsensusHex? m6id,
  }) {
    final result = WithdrawalBundleAck._();
    if (sidechainNumber != null) result.sidechainNumber = sidechainNumber;
    if (m6id != null) result.m6id = m6id;
    return result;
  }

  WithdrawalBundleAck._();

  factory WithdrawalBundleAck.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      WithdrawalBundleAck()..mergeFromBuffer(data, registry);
  factory WithdrawalBundleAck.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      WithdrawalBundleAck()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'WithdrawalBundleAck',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: WithdrawalBundleAck.$_createMessage)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'sidechainNumber', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$2.ConsensusHex>(2, _omitFieldNames ? '' : 'm6id', subBuilder: $2.ConsensusHex.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  WithdrawalBundleAck clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  WithdrawalBundleAck copyWith(void Function(WithdrawalBundleAck) updates) =>
      super.copyWith((message) => updates(message as WithdrawalBundleAck)) as WithdrawalBundleAck;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use WithdrawalBundleAck() / WithdrawalBundleAck.new instead')
  static WithdrawalBundleAck create() => WithdrawalBundleAck._();
  static $pb.GeneratedMessage $_createMessage() => WithdrawalBundleAck._();
  @$core.override
  WithdrawalBundleAck createEmptyInstance() => WithdrawalBundleAck._();
  @$core.pragma('dart2js:noInline')
  static WithdrawalBundleAck getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<WithdrawalBundleAck>(WithdrawalBundleAck.$_createMessage);
  static WithdrawalBundleAck? _defaultInstance;

  @$pb.TagNumber(1)
  $0.UInt32Value get sidechainNumber => $_getN(0);
  @$pb.TagNumber(1)
  set sidechainNumber($0.UInt32Value value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSidechainNumber() => $_has(0);
  @$pb.TagNumber(1)
  void clearSidechainNumber() => $_clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureSidechainNumber() => $_ensure(0);

  @$pb.TagNumber(2)
  $2.ConsensusHex get m6id => $_getN(1);
  @$pb.TagNumber(2)
  set m6id($2.ConsensusHex value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasM6id() => $_has(1);
  @$pb.TagNumber(2)
  void clearM6id() => $_clearField(2);
  @$pb.TagNumber(2)
  $2.ConsensusHex ensureM6id() => $_ensure(1);
}

class SetWithdrawalBundleAckRequest extends $pb.GeneratedMessage {
  factory SetWithdrawalBundleAckRequest({
    $0.UInt32Value? sidechainNumber,
    $2.ConsensusHex? m6id,
    $core.bool? ack,
  }) {
    final result = SetWithdrawalBundleAckRequest._();
    if (sidechainNumber != null) result.sidechainNumber = sidechainNumber;
    if (m6id != null) result.m6id = m6id;
    if (ack != null) result.ack = ack;
    return result;
  }

  SetWithdrawalBundleAckRequest._();

  factory SetWithdrawalBundleAckRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetWithdrawalBundleAckRequest()..mergeFromBuffer(data, registry);
  factory SetWithdrawalBundleAckRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetWithdrawalBundleAckRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SetWithdrawalBundleAckRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SetWithdrawalBundleAckRequest.$_createMessage)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'sidechainNumber', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$2.ConsensusHex>(2, _omitFieldNames ? '' : 'm6id', subBuilder: $2.ConsensusHex.$_createMessage)
    ..aOB(3, _omitFieldNames ? '' : 'ack')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetWithdrawalBundleAckRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetWithdrawalBundleAckRequest copyWith(void Function(SetWithdrawalBundleAckRequest) updates) =>
      super.copyWith((message) => updates(message as SetWithdrawalBundleAckRequest)) as SetWithdrawalBundleAckRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SetWithdrawalBundleAckRequest() / SetWithdrawalBundleAckRequest.new instead')
  static SetWithdrawalBundleAckRequest create() => SetWithdrawalBundleAckRequest._();
  static $pb.GeneratedMessage $_createMessage() => SetWithdrawalBundleAckRequest._();
  @$core.override
  SetWithdrawalBundleAckRequest createEmptyInstance() => SetWithdrawalBundleAckRequest._();
  @$core.pragma('dart2js:noInline')
  static SetWithdrawalBundleAckRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SetWithdrawalBundleAckRequest>(SetWithdrawalBundleAckRequest.$_createMessage);
  static SetWithdrawalBundleAckRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $0.UInt32Value get sidechainNumber => $_getN(0);
  @$pb.TagNumber(1)
  set sidechainNumber($0.UInt32Value value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSidechainNumber() => $_has(0);
  @$pb.TagNumber(1)
  void clearSidechainNumber() => $_clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureSidechainNumber() => $_ensure(0);

  @$pb.TagNumber(2)
  $2.ConsensusHex get m6id => $_getN(1);
  @$pb.TagNumber(2)
  set m6id($2.ConsensusHex value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasM6id() => $_has(1);
  @$pb.TagNumber(2)
  void clearM6id() => $_clearField(2);
  @$pb.TagNumber(2)
  $2.ConsensusHex ensureM6id() => $_ensure(1);

  /// ACK the bundle if true, withdraw the ACK (NACK) if false.
  @$pb.TagNumber(3)
  $core.bool get ack => $_getBF(2);
  @$pb.TagNumber(3)
  set ack($core.bool value) => $_setBool(2, value);
  @$pb.TagNumber(3)
  $core.bool hasAck() => $_has(2);
  @$pb.TagNumber(3)
  void clearAck() => $_clearField(3);
}

class SetWithdrawalBundleAckResponse extends $pb.GeneratedMessage {
  factory SetWithdrawalBundleAckResponse() => SetWithdrawalBundleAckResponse._();

  SetWithdrawalBundleAckResponse._();

  factory SetWithdrawalBundleAckResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetWithdrawalBundleAckResponse()..mergeFromBuffer(data, registry);
  factory SetWithdrawalBundleAckResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      SetWithdrawalBundleAckResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SetWithdrawalBundleAckResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: SetWithdrawalBundleAckResponse.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetWithdrawalBundleAckResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  SetWithdrawalBundleAckResponse copyWith(void Function(SetWithdrawalBundleAckResponse) updates) =>
      super.copyWith((message) => updates(message as SetWithdrawalBundleAckResponse)) as SetWithdrawalBundleAckResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use SetWithdrawalBundleAckResponse() / SetWithdrawalBundleAckResponse.new instead')
  static SetWithdrawalBundleAckResponse create() => SetWithdrawalBundleAckResponse._();
  static $pb.GeneratedMessage $_createMessage() => SetWithdrawalBundleAckResponse._();
  @$core.override
  SetWithdrawalBundleAckResponse createEmptyInstance() => SetWithdrawalBundleAckResponse._();
  @$core.pragma('dart2js:noInline')
  static SetWithdrawalBundleAckResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<SetWithdrawalBundleAckResponse>(SetWithdrawalBundleAckResponse.$_createMessage);
  static SetWithdrawalBundleAckResponse? _defaultInstance;
}

class GetBlockProducerStateRequest extends $pb.GeneratedMessage {
  factory GetBlockProducerStateRequest() => GetBlockProducerStateRequest._();

  GetBlockProducerStateRequest._();

  factory GetBlockProducerStateRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GetBlockProducerStateRequest()..mergeFromBuffer(data, registry);
  factory GetBlockProducerStateRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GetBlockProducerStateRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetBlockProducerStateRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: GetBlockProducerStateRequest.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetBlockProducerStateRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetBlockProducerStateRequest copyWith(void Function(GetBlockProducerStateRequest) updates) =>
      super.copyWith((message) => updates(message as GetBlockProducerStateRequest)) as GetBlockProducerStateRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use GetBlockProducerStateRequest() / GetBlockProducerStateRequest.new instead')
  static GetBlockProducerStateRequest create() => GetBlockProducerStateRequest._();
  static $pb.GeneratedMessage $_createMessage() => GetBlockProducerStateRequest._();
  @$core.override
  GetBlockProducerStateRequest createEmptyInstance() => GetBlockProducerStateRequest._();
  @$core.pragma('dart2js:noInline')
  static GetBlockProducerStateRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GetBlockProducerStateRequest>(GetBlockProducerStateRequest.$_createMessage);
  static GetBlockProducerStateRequest? _defaultInstance;
}

/// A sidechain proposal authored on this node that is not yet on-chain: it
/// becomes an M1 in the next coinbase this producer builds, so it is not yet
/// votable and does not appear in ValidatorService.GetSidechainProposals.
class PendingSidechainProposal extends $pb.GeneratedMessage {
  factory PendingSidechainProposal({
    $0.UInt32Value? sidechainNumber,
    $2.ReverseHex? descriptionSha256dHash,
    $1.SidechainDeclaration? declaration,
    $2.Hex? description,
  }) {
    final result = PendingSidechainProposal._();
    if (sidechainNumber != null) result.sidechainNumber = sidechainNumber;
    if (descriptionSha256dHash != null) result.descriptionSha256dHash = descriptionSha256dHash;
    if (declaration != null) result.declaration = declaration;
    if (description != null) result.description = description;
    return result;
  }

  PendingSidechainProposal._();

  factory PendingSidechainProposal.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      PendingSidechainProposal()..mergeFromBuffer(data, registry);
  factory PendingSidechainProposal.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      PendingSidechainProposal()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'PendingSidechainProposal',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: PendingSidechainProposal.$_createMessage)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'sidechainNumber', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$2.ReverseHex>(2, _omitFieldNames ? '' : 'descriptionSha256dHash', subBuilder: $2.ReverseHex.$_createMessage)
    ..aOM<$1.SidechainDeclaration>(3, _omitFieldNames ? '' : 'declaration',
        subBuilder: $1.SidechainDeclaration.$_createMessage)
    ..aOM<$2.Hex>(4, _omitFieldNames ? '' : 'description', subBuilder: $2.Hex.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  PendingSidechainProposal clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  PendingSidechainProposal copyWith(void Function(PendingSidechainProposal) updates) =>
      super.copyWith((message) => updates(message as PendingSidechainProposal)) as PendingSidechainProposal;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use PendingSidechainProposal() / PendingSidechainProposal.new instead')
  static PendingSidechainProposal create() => PendingSidechainProposal._();
  static $pb.GeneratedMessage $_createMessage() => PendingSidechainProposal._();
  @$core.override
  PendingSidechainProposal createEmptyInstance() => PendingSidechainProposal._();
  @$core.pragma('dart2js:noInline')
  static PendingSidechainProposal getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<PendingSidechainProposal>(PendingSidechainProposal.$_createMessage);
  static PendingSidechainProposal? _defaultInstance;

  @$pb.TagNumber(1)
  $0.UInt32Value get sidechainNumber => $_getN(0);
  @$pb.TagNumber(1)
  set sidechainNumber($0.UInt32Value value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSidechainNumber() => $_has(0);
  @$pb.TagNumber(1)
  void clearSidechainNumber() => $_clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureSidechainNumber() => $_ensure(0);

  /// sha256d of the M1 description.
  @$pb.TagNumber(2)
  $2.ReverseHex get descriptionSha256dHash => $_getN(1);
  @$pb.TagNumber(2)
  set descriptionSha256dHash($2.ReverseHex value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasDescriptionSha256dHash() => $_has(1);
  @$pb.TagNumber(2)
  void clearDescriptionSha256dHash() => $_clearField(2);
  @$pb.TagNumber(2)
  $2.ReverseHex ensureDescriptionSha256dHash() => $_ensure(1);

  /// Parsed M1 declaration. Unset if the stored description can't be decoded.
  @$pb.TagNumber(3)
  $1.SidechainDeclaration get declaration => $_getN(2);
  @$pb.TagNumber(3)
  set declaration($1.SidechainDeclaration value) => $_setField(3, value);
  @$pb.TagNumber(3)
  $core.bool hasDeclaration() => $_has(2);
  @$pb.TagNumber(3)
  void clearDeclaration() => $_clearField(3);
  @$pb.TagNumber(3)
  $1.SidechainDeclaration ensureDeclaration() => $_ensure(2);

  /// Raw M1 description bytes (present even if `declaration` is unset).
  @$pb.TagNumber(4)
  $2.Hex get description => $_getN(3);
  @$pb.TagNumber(4)
  set description($2.Hex value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasDescription() => $_has(3);
  @$pb.TagNumber(4)
  void clearDescription() => $_clearField(4);
  @$pb.TagNumber(4)
  $2.Hex ensureDescription() => $_ensure(3);
}

class GetBlockProducerStateResponse extends $pb.GeneratedMessage {
  factory GetBlockProducerStateResponse({
    $core.Iterable<PendingSidechainProposal>? pendingProposals,
    $core.Iterable<SidechainAck>? explicitAcks,
    AckAllProposalsPolicy? ackPolicy,
    WithdrawalBundlePolicy? withdrawalBundlePolicy,
    $core.Iterable<WithdrawalBundleAck>? explicitBundleAcks,
  }) {
    final result = GetBlockProducerStateResponse._();
    if (pendingProposals != null) result.pendingProposals.addAll(pendingProposals);
    if (explicitAcks != null) result.explicitAcks.addAll(explicitAcks);
    if (ackPolicy != null) result.ackPolicy = ackPolicy;
    if (withdrawalBundlePolicy != null) result.withdrawalBundlePolicy = withdrawalBundlePolicy;
    if (explicitBundleAcks != null) result.explicitBundleAcks.addAll(explicitBundleAcks);
    return result;
  }

  GetBlockProducerStateResponse._();

  factory GetBlockProducerStateResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GetBlockProducerStateResponse()..mergeFromBuffer(data, registry);
  factory GetBlockProducerStateResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GetBlockProducerStateResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetBlockProducerStateResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: GetBlockProducerStateResponse.$_createMessage)
    ..pPM<PendingSidechainProposal>(1, _omitFieldNames ? '' : 'pendingProposals',
        subBuilder: PendingSidechainProposal.$_createMessage)
    ..pPM<SidechainAck>(3, _omitFieldNames ? '' : 'explicitAcks', subBuilder: SidechainAck.$_createMessage)
    ..aE<AckAllProposalsPolicy>(4, _omitFieldNames ? '' : 'ackPolicy', enumValues: AckAllProposalsPolicy.values)
    ..aE<WithdrawalBundlePolicy>(5, _omitFieldNames ? '' : 'withdrawalBundlePolicy',
        enumValues: WithdrawalBundlePolicy.values)
    ..pPM<WithdrawalBundleAck>(6, _omitFieldNames ? '' : 'explicitBundleAcks',
        subBuilder: WithdrawalBundleAck.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetBlockProducerStateResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GetBlockProducerStateResponse copyWith(void Function(GetBlockProducerStateResponse) updates) =>
      super.copyWith((message) => updates(message as GetBlockProducerStateResponse)) as GetBlockProducerStateResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use GetBlockProducerStateResponse() / GetBlockProducerStateResponse.new instead')
  static GetBlockProducerStateResponse create() => GetBlockProducerStateResponse._();
  static $pb.GeneratedMessage $_createMessage() => GetBlockProducerStateResponse._();
  @$core.override
  GetBlockProducerStateResponse createEmptyInstance() => GetBlockProducerStateResponse._();
  @$core.pragma('dart2js:noInline')
  static GetBlockProducerStateResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GetBlockProducerStateResponse>(GetBlockProducerStateResponse.$_createMessage);
  static GetBlockProducerStateResponse? _defaultInstance;

  /// Sidechain proposals authored here but not yet mined into a coinbase.
  @$pb.TagNumber(1)
  $pb.PbList<PendingSidechainProposal> get pendingProposals => $_getList(0);

  /// Proposals explicitly ACKed via `SetSidechainAck`.
  @$pb.TagNumber(3)
  $pb.PbList<SidechainAck> get explicitAcks => $_getList(1);

  /// Which proposals are ACKed automatically, on top of `explicit_acks`.
  @$pb.TagNumber(4)
  AckAllProposalsPolicy get ackPolicy => $_getN(2);
  @$pb.TagNumber(4)
  set ackPolicy(AckAllProposalsPolicy value) => $_setField(4, value);
  @$pb.TagNumber(4)
  $core.bool hasAckPolicy() => $_has(2);
  @$pb.TagNumber(4)
  void clearAckPolicy() => $_clearField(4);

  /// Which withdrawal bundles are upvoted automatically, on top of
  /// `explicit_bundle_acks`.
  @$pb.TagNumber(5)
  WithdrawalBundlePolicy get withdrawalBundlePolicy => $_getN(3);
  @$pb.TagNumber(5)
  set withdrawalBundlePolicy(WithdrawalBundlePolicy value) => $_setField(5, value);
  @$pb.TagNumber(5)
  $core.bool hasWithdrawalBundlePolicy() => $_has(3);
  @$pb.TagNumber(5)
  void clearWithdrawalBundlePolicy() => $_clearField(5);

  /// Bundles explicitly ACKed via `SetWithdrawalBundleAck`.
  @$pb.TagNumber(6)
  $pb.PbList<WithdrawalBundleAck> get explicitBundleAcks => $_getList(4);
}

class ProposeWithdrawalBundleRequest extends $pb.GeneratedMessage {
  factory ProposeWithdrawalBundleRequest({
    $0.UInt32Value? sidechainId,
    $0.BytesValue? transaction,
  }) {
    final result = ProposeWithdrawalBundleRequest._();
    if (sidechainId != null) result.sidechainId = sidechainId;
    if (transaction != null) result.transaction = transaction;
    return result;
  }

  ProposeWithdrawalBundleRequest._();

  factory ProposeWithdrawalBundleRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ProposeWithdrawalBundleRequest()..mergeFromBuffer(data, registry);
  factory ProposeWithdrawalBundleRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ProposeWithdrawalBundleRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ProposeWithdrawalBundleRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: ProposeWithdrawalBundleRequest.$_createMessage)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'sidechainId', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOM<$0.BytesValue>(2, _omitFieldNames ? '' : 'transaction', subBuilder: $0.BytesValue.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ProposeWithdrawalBundleRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ProposeWithdrawalBundleRequest copyWith(void Function(ProposeWithdrawalBundleRequest) updates) =>
      super.copyWith((message) => updates(message as ProposeWithdrawalBundleRequest)) as ProposeWithdrawalBundleRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ProposeWithdrawalBundleRequest() / ProposeWithdrawalBundleRequest.new instead')
  static ProposeWithdrawalBundleRequest create() => ProposeWithdrawalBundleRequest._();
  static $pb.GeneratedMessage $_createMessage() => ProposeWithdrawalBundleRequest._();
  @$core.override
  ProposeWithdrawalBundleRequest createEmptyInstance() => ProposeWithdrawalBundleRequest._();
  @$core.pragma('dart2js:noInline')
  static ProposeWithdrawalBundleRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<ProposeWithdrawalBundleRequest>(ProposeWithdrawalBundleRequest.$_createMessage);
  static ProposeWithdrawalBundleRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $0.UInt32Value get sidechainId => $_getN(0);
  @$pb.TagNumber(1)
  set sidechainId($0.UInt32Value value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasSidechainId() => $_has(0);
  @$pb.TagNumber(1)
  void clearSidechainId() => $_clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureSidechainId() => $_ensure(0);

  @$pb.TagNumber(2)
  $0.BytesValue get transaction => $_getN(1);
  @$pb.TagNumber(2)
  set transaction($0.BytesValue value) => $_setField(2, value);
  @$pb.TagNumber(2)
  $core.bool hasTransaction() => $_has(1);
  @$pb.TagNumber(2)
  void clearTransaction() => $_clearField(2);
  @$pb.TagNumber(2)
  $0.BytesValue ensureTransaction() => $_ensure(1);
}

class ProposeWithdrawalBundleResponse extends $pb.GeneratedMessage {
  factory ProposeWithdrawalBundleResponse() => ProposeWithdrawalBundleResponse._();

  ProposeWithdrawalBundleResponse._();

  factory ProposeWithdrawalBundleResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ProposeWithdrawalBundleResponse()..mergeFromBuffer(data, registry);
  factory ProposeWithdrawalBundleResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      ProposeWithdrawalBundleResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ProposeWithdrawalBundleResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: ProposeWithdrawalBundleResponse.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ProposeWithdrawalBundleResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  ProposeWithdrawalBundleResponse copyWith(void Function(ProposeWithdrawalBundleResponse) updates) =>
      super.copyWith((message) => updates(message as ProposeWithdrawalBundleResponse))
          as ProposeWithdrawalBundleResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use ProposeWithdrawalBundleResponse() / ProposeWithdrawalBundleResponse.new instead')
  static ProposeWithdrawalBundleResponse create() => ProposeWithdrawalBundleResponse._();
  static $pb.GeneratedMessage $_createMessage() => ProposeWithdrawalBundleResponse._();
  @$core.override
  ProposeWithdrawalBundleResponse createEmptyInstance() => ProposeWithdrawalBundleResponse._();
  @$core.pragma('dart2js:noInline')
  static ProposeWithdrawalBundleResponse getDefault() =>
      _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ProposeWithdrawalBundleResponse>(
          ProposeWithdrawalBundleResponse.$_createMessage);
  static ProposeWithdrawalBundleResponse? _defaultInstance;
}

/// Manages drivechain policies for voting on sidechain proposals and withdrawal
/// bundles.
class BlockProducerServiceApi {
  final $pb.RpcClient _client;

  BlockProducerServiceApi(this._client);

  /// Create a new sidechain proposal (M1 in BIP300) and persist to the local
  /// database for further processing.
  /// Sidechain proposals must be included in the coinbase transaction of a
  /// newly mined block, so this proposal is not active until a new block has
  /// been generated.
  /// Returns a stream of (non-)confirmation events for the sidechain proposal.
  $async.Future<CreateSidechainProposalResponse> createSidechainProposal(
          $pb.ClientContext? ctx, CreateSidechainProposalRequest request) =>
      _client.invoke<CreateSidechainProposalResponse>(
          ctx, 'BlockProducerService', 'CreateSidechainProposal', request, CreateSidechainProposalResponse());

  /// Unary variant of `CreateSidechainProposal`. Creates a new sidechain
  /// proposal (M1 in BIP300) and persists it to the local database for further
  /// processing, returning immediately once the proposal has been created.
  $async.Future<SubmitSidechainProposalResponse> submitSidechainProposal(
          $pb.ClientContext? ctx, SubmitSidechainProposalRequest request) =>
      _client.invoke<SubmitSidechainProposalResponse>(
          ctx, 'BlockProducerService', 'SubmitSidechainProposal', request, SubmitSidechainProposalResponse());

  /// Toggle ACK or NACK policy for a specific sidechain proposal. Redundant for
  /// proposals `SetAckAllProposals` already covers.
  $async.Future<SetSidechainAckResponse> setSidechainAck($pb.ClientContext? ctx, SetSidechainAckRequest request) =>
      _client.invoke<SetSidechainAckResponse>(
          ctx, 'BlockProducerService', 'SetSidechainAck', request, SetSidechainAckResponse());

  /// Set which sidechain proposals are ACKed without an explicit
  /// `SetSidechainAck`.
  $async.Future<SetAckAllProposalsResponse> setAckAllProposals(
          $pb.ClientContext? ctx, SetAckAllProposalsRequest request) =>
      _client.invoke<SetAckAllProposalsResponse>(
          ctx, 'BlockProducerService', 'SetAckAllProposals', request, SetAckAllProposalsResponse());

  /// Toggle ACK or NACK for a specific pending withdrawal bundle. An ACKed
  /// bundle is upvoted whatever `SetWithdrawalBundlePolicy` says, and is the
  /// only way to back a bundle under `WITHDRAWAL_BUNDLE_POLICY_NONE`. The ACK
  /// is kept until NACKed, and votes only while the bundle is pending: a reorg
  /// can make a settled bundle pending again.
  $async.Future<SetWithdrawalBundleAckResponse> setWithdrawalBundleAck(
          $pb.ClientContext? ctx, SetWithdrawalBundleAckRequest request) =>
      _client.invoke<SetWithdrawalBundleAckResponse>(
          ctx, 'BlockProducerService', 'SetWithdrawalBundleAck', request, SetWithdrawalBundleAckResponse());

  /// Set which pending withdrawal bundles are upvoted without an explicit
  /// `SetWithdrawalBundleAck`.
  $async.Future<SetWithdrawalBundlePolicyResponse> setWithdrawalBundlePolicy(
          $pb.ClientContext? ctx, SetWithdrawalBundlePolicyRequest request) =>
      _client.invoke<SetWithdrawalBundlePolicyResponse>(
          ctx, 'BlockProducerService', 'SetWithdrawalBundlePolicy', request, SetWithdrawalBundlePolicyResponse());

  /// Store a withdrawal bundle so the block producer proposes it (M3). A bundle
  /// reaches only the block producer database, so a sidechain with no mainchain
  /// wallet still proposes one.
  $async.Future<ProposeWithdrawalBundleResponse> proposeWithdrawalBundle(
          $pb.ClientContext? ctx, ProposeWithdrawalBundleRequest request) =>
      _client.invoke<ProposeWithdrawalBundleResponse>(
          ctx, 'BlockProducerService', 'ProposeWithdrawalBundle', request, ProposeWithdrawalBundleResponse());

  /// Block-producer / operator state that is not (yet) reflected on-chain:
  /// sidechain proposals authored here but not yet mined into a coinbase, plus
  /// the ACK policy. Complements ValidatorService.GetSidechainProposals, which
  /// only reports proposals already on the chain.
  $async.Future<GetBlockProducerStateResponse> getBlockProducerState(
          $pb.ClientContext? ctx, GetBlockProducerStateRequest request) =>
      _client.invoke<GetBlockProducerStateResponse>(
          ctx, 'BlockProducerService', 'GetBlockProducerState', request, GetBlockProducerStateResponse());
}

const $core.bool _omitFieldNames = $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames = $core.bool.fromEnvironment('protobuf.omit_message_names');
