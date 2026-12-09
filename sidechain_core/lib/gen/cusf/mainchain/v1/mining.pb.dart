// This is a generated file - do not edit.
//
// Generated from cusf/mainchain/v1/mining.proto.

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

import '../../common/v1/common.pb.dart' as $1;

export 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;

class GenerateToAddressRequest extends $pb.GeneratedMessage {
  factory GenerateToAddressRequest({
    $0.UInt32Value? blocks,
    $core.String? address,
  }) {
    final result = GenerateToAddressRequest._();
    if (blocks != null) result.blocks = blocks;
    if (address != null) result.address = address;
    return result;
  }

  GenerateToAddressRequest._();

  factory GenerateToAddressRequest.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GenerateToAddressRequest()..mergeFromBuffer(data, registry);
  factory GenerateToAddressRequest.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GenerateToAddressRequest()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GenerateToAddressRequest',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: GenerateToAddressRequest.$_createMessage)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'blocks', subBuilder: $0.UInt32Value.$_createMessage)
    ..aOS(2, _omitFieldNames ? '' : 'address')
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GenerateToAddressRequest clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GenerateToAddressRequest copyWith(void Function(GenerateToAddressRequest) updates) =>
      super.copyWith((message) => updates(message as GenerateToAddressRequest)) as GenerateToAddressRequest;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use GenerateToAddressRequest() / GenerateToAddressRequest.new instead')
  static GenerateToAddressRequest create() => GenerateToAddressRequest._();
  static $pb.GeneratedMessage $_createMessage() => GenerateToAddressRequest._();
  @$core.override
  GenerateToAddressRequest createEmptyInstance() => GenerateToAddressRequest._();
  @$core.pragma('dart2js:noInline')
  static GenerateToAddressRequest getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GenerateToAddressRequest>(GenerateToAddressRequest.$_createMessage);
  static GenerateToAddressRequest? _defaultInstance;

  /// Number of blocks to generate. Defaults to 1.
  @$pb.TagNumber(1)
  $0.UInt32Value get blocks => $_getN(0);
  @$pb.TagNumber(1)
  set blocks($0.UInt32Value value) => $_setField(1, value);
  @$pb.TagNumber(1)
  $core.bool hasBlocks() => $_has(0);
  @$pb.TagNumber(1)
  void clearBlocks() => $_clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureBlocks() => $_ensure(0);

  /// Address to send the newly generated bitcoin to.
  @$pb.TagNumber(2)
  $core.String get address => $_getSZ(1);
  @$pb.TagNumber(2)
  set address($core.String value) => $_setString(1, value);
  @$pb.TagNumber(2)
  $core.bool hasAddress() => $_has(1);
  @$pb.TagNumber(2)
  void clearAddress() => $_clearField(2);
}

class GenerateToAddressResponse extends $pb.GeneratedMessage {
  factory GenerateToAddressResponse({
    $core.Iterable<$1.ReverseHex>? blockHashes,
  }) {
    final result = GenerateToAddressResponse._();
    if (blockHashes != null) result.blockHashes.addAll(blockHashes);
    return result;
  }

  GenerateToAddressResponse._();

  factory GenerateToAddressResponse.fromBuffer($core.List<$core.int> data,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GenerateToAddressResponse()..mergeFromBuffer(data, registry);
  factory GenerateToAddressResponse.fromJson($core.String json,
          [$pb.ExtensionRegistry registry = $pb.ExtensionRegistry.EMPTY]) =>
      GenerateToAddressResponse()..mergeFromJson(json, registry);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GenerateToAddressResponse',
      package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'),
      createEmptyInstance: GenerateToAddressResponse.$_createMessage)
    ..pPM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'blockHashes', subBuilder: $1.ReverseHex.$_createMessage)
    ..hasRequiredFields = false;

  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GenerateToAddressResponse clone() => deepCopy();
  @$core.Deprecated('See https://github.com/google/protobuf.dart/issues/998.')
  GenerateToAddressResponse copyWith(void Function(GenerateToAddressResponse) updates) =>
      super.copyWith((message) => updates(message as GenerateToAddressResponse)) as GenerateToAddressResponse;

  @$core.override
  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  @$core.Deprecated('Use GenerateToAddressResponse() / GenerateToAddressResponse.new instead')
  static GenerateToAddressResponse create() => GenerateToAddressResponse._();
  static $pb.GeneratedMessage $_createMessage() => GenerateToAddressResponse._();
  @$core.override
  GenerateToAddressResponse createEmptyInstance() => GenerateToAddressResponse._();
  @$core.pragma('dart2js:noInline')
  static GenerateToAddressResponse getDefault() => _defaultInstance ??=
      $pb.GeneratedMessage.$_defaultFor<GenerateToAddressResponse>(GenerateToAddressResponse.$_createMessage);
  static GenerateToAddressResponse? _defaultInstance;

  /// Hashes of the mined blocks, in the order they were mined.
  @$pb.TagNumber(1)
  $pb.PbList<$1.ReverseHex> get blockHashes => $_getList(0);
}

class MiningServiceApi {
  final $pb.RpcClient _client;

  MiningServiceApi(this._client);

  /// Mine blocks immediately to a specified address, returning the hashes of
  /// the mined blocks. Analogous to Bitcoin Core's `generatetoaddress` RPC.
  ///
  /// The ACK policy for sidechain proposals is the persisted block producer
  /// policy (see BlockProducerService.SetSidechainAck / SetAckAllProposals).
  ///
  /// Requires the enforcer's own block template server
  /// (`--enable-mempool --enable-block-template-server`).
  ///
  /// On signet, the Bitcoin Core node's wallet signs each block, so it must be
  /// able to solve the signet challenge.
  $async.Future<GenerateToAddressResponse> generateToAddress(
          $pb.ClientContext? ctx, GenerateToAddressRequest request) =>
      _client.invoke<GenerateToAddressResponse>(
          ctx, 'MiningService', 'GenerateToAddress', request, GenerateToAddressResponse());
}

const $core.bool _omitFieldNames = $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames = $core.bool.fromEnvironment('protobuf.omit_message_names');
