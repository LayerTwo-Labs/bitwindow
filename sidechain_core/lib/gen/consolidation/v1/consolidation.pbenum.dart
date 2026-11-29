// This is a generated file - do not edit.
//
// Generated from consolidation/v1/consolidation.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

class RunStatus extends $pb.ProtobufEnum {
  static const RunStatus RUN_STATUS_UNSPECIFIED = RunStatus._(0, _omitEnumNames ? '' : 'RUN_STATUS_UNSPECIFIED');

  /// The run waits for the runs before it.
  static const RunStatus RUN_STATUS_QUEUED = RunStatus._(1, _omitEnumNames ? '' : 'RUN_STATUS_QUEUED');

  /// The broadcast started and its result is unknown.
  static const RunStatus RUN_STATUS_SENDING = RunStatus._(2, _omitEnumNames ? '' : 'RUN_STATUS_SENDING');

  /// The transaction waits for a block.
  static const RunStatus RUN_STATUS_PENDING = RunStatus._(3, _omitEnumNames ? '' : 'RUN_STATUS_PENDING');
  static const RunStatus RUN_STATUS_CONFIRMED = RunStatus._(4, _omitEnumNames ? '' : 'RUN_STATUS_CONFIRMED');
  static const RunStatus RUN_STATUS_FAILED = RunStatus._(5, _omitEnumNames ? '' : 'RUN_STATUS_FAILED');
  static const RunStatus RUN_STATUS_STOPPED = RunStatus._(6, _omitEnumNames ? '' : 'RUN_STATUS_STOPPED');

  static const $core.List<RunStatus> values = <RunStatus>[
    RUN_STATUS_UNSPECIFIED,
    RUN_STATUS_QUEUED,
    RUN_STATUS_SENDING,
    RUN_STATUS_PENDING,
    RUN_STATUS_CONFIRMED,
    RUN_STATUS_FAILED,
    RUN_STATUS_STOPPED,
  ];

  static final $core.List<RunStatus?> _byValue = $pb.ProtobufEnum.$_initByValueList(values, 6);
  static RunStatus? valueOf($core.int value) => value < 0 || value >= _byValue.length ? null : _byValue[value];

  const RunStatus._(super.value, super.name);
}

const $core.bool _omitEnumNames = $core.bool.fromEnvironment('protobuf.omit_enum_names');
