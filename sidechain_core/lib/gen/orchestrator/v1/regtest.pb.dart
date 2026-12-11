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

class RegtestServiceApi {
  final $pb.RpcClient _client;

  RegtestServiceApi(this._client);

  /// Delete the regtest chain and start again at block 0. Stops the sidechains,
  /// the enforcer and Bitcoin Core, deletes their regtest data, then starts Core
  /// and the enforcer. Fails on any network but regtest. Streams one message
  /// per step.
  $async.Future<ResetRegtestResponse> resetRegtest($pb.ClientContext? ctx, ResetRegtestRequest request) =>
      _client.invoke<ResetRegtestResponse>(ctx, 'RegtestService', 'ResetRegtest', request, ResetRegtestResponse());
}

const $core.bool _omitFieldNames = $core.bool.fromEnvironment('protobuf.omit_field_names');
const $core.bool _omitMessageNames = $core.bool.fromEnvironment('protobuf.omit_message_names');
