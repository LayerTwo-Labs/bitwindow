//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/wallet.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

class GetInfoResponse_SyncSource_Kind extends $pb.ProtobufEnum {
  static const GetInfoResponse_SyncSource_Kind KIND_UNSPECIFIED = GetInfoResponse_SyncSource_Kind._(0, _omitEnumNames ? '' : 'KIND_UNSPECIFIED');
  static const GetInfoResponse_SyncSource_Kind KIND_ELECTRUM = GetInfoResponse_SyncSource_Kind._(1, _omitEnumNames ? '' : 'KIND_ELECTRUM');
  static const GetInfoResponse_SyncSource_Kind KIND_ESPLORA = GetInfoResponse_SyncSource_Kind._(2, _omitEnumNames ? '' : 'KIND_ESPLORA');
  static const GetInfoResponse_SyncSource_Kind KIND_DISABLED = GetInfoResponse_SyncSource_Kind._(3, _omitEnumNames ? '' : 'KIND_DISABLED');

  static const $core.List<GetInfoResponse_SyncSource_Kind> values = <GetInfoResponse_SyncSource_Kind> [
    KIND_UNSPECIFIED,
    KIND_ELECTRUM,
    KIND_ESPLORA,
    KIND_DISABLED,
  ];

  static final $core.Map<$core.int, GetInfoResponse_SyncSource_Kind> _byValue = $pb.ProtobufEnum.initByValue(values);
  static GetInfoResponse_SyncSource_Kind? valueOf($core.int value) => _byValue[value];

  const GetInfoResponse_SyncSource_Kind._($core.int v, $core.String n) : super(v, n);
}

class GetInfoResponse_SyncSource_State extends $pb.ProtobufEnum {
  static const GetInfoResponse_SyncSource_State STATE_UNSPECIFIED = GetInfoResponse_SyncSource_State._(0, _omitEnumNames ? '' : 'STATE_UNSPECIFIED');
  static const GetInfoResponse_SyncSource_State STATE_DISABLED = GetInfoResponse_SyncSource_State._(1, _omitEnumNames ? '' : 'STATE_DISABLED');
  static const GetInfoResponse_SyncSource_State STATE_UNAVAILABLE = GetInfoResponse_SyncSource_State._(2, _omitEnumNames ? '' : 'STATE_UNAVAILABLE');
  static const GetInfoResponse_SyncSource_State STATE_AVAILABLE = GetInfoResponse_SyncSource_State._(3, _omitEnumNames ? '' : 'STATE_AVAILABLE');
  static const GetInfoResponse_SyncSource_State STATE_FAILING = GetInfoResponse_SyncSource_State._(4, _omitEnumNames ? '' : 'STATE_FAILING');

  static const $core.List<GetInfoResponse_SyncSource_State> values = <GetInfoResponse_SyncSource_State> [
    STATE_UNSPECIFIED,
    STATE_DISABLED,
    STATE_UNAVAILABLE,
    STATE_AVAILABLE,
    STATE_FAILING,
  ];

  static final $core.Map<$core.int, GetInfoResponse_SyncSource_State> _byValue = $pb.ProtobufEnum.initByValue(values);
  static GetInfoResponse_SyncSource_State? valueOf($core.int value) => _byValue[value];

  const GetInfoResponse_SyncSource_State._($core.int v, $core.String n) : super(v, n);
}


const _omitEnumNames = $core.bool.fromEnvironment('protobuf.omit_enum_names');
