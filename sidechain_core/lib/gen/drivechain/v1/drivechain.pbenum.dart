// This is a generated file - do not edit.
//
// Generated from drivechain/v1/drivechain.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

class DrivechainEventKind extends $pb.ProtobufEnum {
  static const DrivechainEventKind DRIVECHAIN_EVENT_KIND_UNSPECIFIED =
      DrivechainEventKind._(0, _omitEnumNames ? '' : 'DRIVECHAIN_EVENT_KIND_UNSPECIFIED');
  static const DrivechainEventKind DRIVECHAIN_EVENT_KIND_DEPOSIT =
      DrivechainEventKind._(1, _omitEnumNames ? '' : 'DRIVECHAIN_EVENT_KIND_DEPOSIT');
  static const DrivechainEventKind DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED =
      DrivechainEventKind._(2, _omitEnumNames ? '' : 'DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED');
  static const DrivechainEventKind DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE =
      DrivechainEventKind._(3, _omitEnumNames ? '' : 'DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE');
  static const DrivechainEventKind DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID =
      DrivechainEventKind._(4, _omitEnumNames ? '' : 'DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID');
  static const DrivechainEventKind DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED =
      DrivechainEventKind._(5, _omitEnumNames ? '' : 'DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED');
  static const DrivechainEventKind DRIVECHAIN_EVENT_KIND_BMM_BLOCK =
      DrivechainEventKind._(6, _omitEnumNames ? '' : 'DRIVECHAIN_EVENT_KIND_BMM_BLOCK');
  static const DrivechainEventKind DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL =
      DrivechainEventKind._(7, _omitEnumNames ? '' : 'DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL');
  static const DrivechainEventKind DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED =
      DrivechainEventKind._(8, _omitEnumNames ? '' : 'DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED');

  static const $core.List<DrivechainEventKind> values = <DrivechainEventKind>[
    DRIVECHAIN_EVENT_KIND_UNSPECIFIED,
    DRIVECHAIN_EVENT_KIND_DEPOSIT,
    DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED,
    DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE,
    DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID,
    DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED,
    DRIVECHAIN_EVENT_KIND_BMM_BLOCK,
    DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL,
    DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED,
  ];

  static final $core.List<DrivechainEventKind?> _byValue = $pb.ProtobufEnum.$_initByValueList(values, 8);
  static DrivechainEventKind? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const DrivechainEventKind._(super.value, super.name);
}

const $core.bool _omitEnumNames = $core.bool.fromEnvironment('protobuf.omit_enum_names');
