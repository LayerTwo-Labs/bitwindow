//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/mining.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

import '../../../google/protobuf/wrappers.pb.dart' as $0;
import '../../common/v1/common.pb.dart' as $1;

class GenerateToAddressRequest extends $pb.GeneratedMessage {
  factory GenerateToAddressRequest({
    $0.UInt32Value? blocks,
    $core.String? address,
  }) {
    final $result = create();
    if (blocks != null) {
      $result.blocks = blocks;
    }
    if (address != null) {
      $result.address = address;
    }
    return $result;
  }
  GenerateToAddressRequest._() : super();
  factory GenerateToAddressRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GenerateToAddressRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GenerateToAddressRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$0.UInt32Value>(1, _omitFieldNames ? '' : 'blocks', subBuilder: $0.UInt32Value.create)
    ..aOS(2, _omitFieldNames ? '' : 'address')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GenerateToAddressRequest clone() => GenerateToAddressRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GenerateToAddressRequest copyWith(void Function(GenerateToAddressRequest) updates) => super.copyWith((message) => updates(message as GenerateToAddressRequest)) as GenerateToAddressRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GenerateToAddressRequest create() => GenerateToAddressRequest._();
  GenerateToAddressRequest createEmptyInstance() => create();
  static $pb.PbList<GenerateToAddressRequest> createRepeated() => $pb.PbList<GenerateToAddressRequest>();
  @$core.pragma('dart2js:noInline')
  static GenerateToAddressRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GenerateToAddressRequest>(create);
  static GenerateToAddressRequest? _defaultInstance;

  /// Number of blocks to generate. Defaults to 1.
  @$pb.TagNumber(1)
  $0.UInt32Value get blocks => $_getN(0);
  @$pb.TagNumber(1)
  set blocks($0.UInt32Value v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasBlocks() => $_has(0);
  @$pb.TagNumber(1)
  void clearBlocks() => clearField(1);
  @$pb.TagNumber(1)
  $0.UInt32Value ensureBlocks() => $_ensure(0);

  /// Address to send the newly generated bitcoin to.
  @$pb.TagNumber(2)
  $core.String get address => $_getSZ(1);
  @$pb.TagNumber(2)
  set address($core.String v) { $_setString(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasAddress() => $_has(1);
  @$pb.TagNumber(2)
  void clearAddress() => clearField(2);
}

class GenerateToAddressResponse extends $pb.GeneratedMessage {
  factory GenerateToAddressResponse({
    $core.Iterable<$1.ReverseHex>? blockHashes,
  }) {
    final $result = create();
    if (blockHashes != null) {
      $result.blockHashes.addAll(blockHashes);
    }
    return $result;
  }
  GenerateToAddressResponse._() : super();
  factory GenerateToAddressResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GenerateToAddressResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GenerateToAddressResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..pc<$1.ReverseHex>(1, _omitFieldNames ? '' : 'blockHashes', $pb.PbFieldType.PM, subBuilder: $1.ReverseHex.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GenerateToAddressResponse clone() => GenerateToAddressResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GenerateToAddressResponse copyWith(void Function(GenerateToAddressResponse) updates) => super.copyWith((message) => updates(message as GenerateToAddressResponse)) as GenerateToAddressResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GenerateToAddressResponse create() => GenerateToAddressResponse._();
  GenerateToAddressResponse createEmptyInstance() => create();
  static $pb.PbList<GenerateToAddressResponse> createRepeated() => $pb.PbList<GenerateToAddressResponse>();
  @$core.pragma('dart2js:noInline')
  static GenerateToAddressResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GenerateToAddressResponse>(create);
  static GenerateToAddressResponse? _defaultInstance;

  /// Hashes of the mined blocks, in the order they were mined.
  @$pb.TagNumber(1)
  $core.List<$1.ReverseHex> get blockHashes => $_getList(0);
}

class MiningServiceApi {
  $pb.RpcClient _client;
  MiningServiceApi(this._client);

  $async.Future<GenerateToAddressResponse> generateToAddress($pb.ClientContext? ctx, GenerateToAddressRequest request) =>
    _client.invoke<GenerateToAddressResponse>(ctx, 'MiningService', 'GenerateToAddress', request, GenerateToAddressResponse())
  ;
}


const _omitFieldNames = $core.bool.fromEnvironment('protobuf.omit_field_names');
const _omitMessageNames = $core.bool.fromEnvironment('protobuf.omit_message_names');
