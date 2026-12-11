// This is a generated file - do not edit.
//
// Generated from orchestrator/v1/regtest.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports
// ignore_for_file: unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use resetRegtestRequestDescriptor instead')
const ResetRegtestRequest$json = {
  '1': 'ResetRegtestRequest',
};

/// Descriptor for `ResetRegtestRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List resetRegtestRequestDescriptor = $convert.base64Decode('ChNSZXNldFJlZ3Rlc3RSZXF1ZXN0');

@$core.Deprecated('Use resetRegtestResponseDescriptor instead')
const ResetRegtestResponse$json = {
  '1': 'ResetRegtestResponse',
  '2': [
    {'1': 'message', '3': 1, '4': 1, '5': 9, '10': 'message'},
    {'1': 'error', '3': 2, '4': 1, '5': 9, '10': 'error'},
  ],
};

/// Descriptor for `ResetRegtestResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List resetRegtestResponseDescriptor = $convert.base64Decode(
    'ChRSZXNldFJlZ3Rlc3RSZXNwb25zZRIYCgdtZXNzYWdlGAEgASgJUgdtZXNzYWdlEhQKBWVycm'
    '9yGAIgASgJUgVlcnJvcg==');

const $core.Map<$core.String, $core.dynamic> RegtestServiceBase$json = {
  '1': 'RegtestService',
  '2': [
    {
      '1': 'ResetRegtest',
      '2': '.orchestrator.v1.ResetRegtestRequest',
      '3': '.orchestrator.v1.ResetRegtestResponse',
      '6': true
    },
  ],
};

@$core.Deprecated('Use regtestServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> RegtestServiceBase$messageJson = {
  '.orchestrator.v1.ResetRegtestRequest': ResetRegtestRequest$json,
  '.orchestrator.v1.ResetRegtestResponse': ResetRegtestResponse$json,
};

/// Descriptor for `RegtestService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List regtestServiceDescriptor = $convert.base64Decode(
    'Cg5SZWd0ZXN0U2VydmljZRJdCgxSZXNldFJlZ3Rlc3QSJC5vcmNoZXN0cmF0b3IudjEuUmVzZX'
    'RSZWd0ZXN0UmVxdWVzdBolLm9yY2hlc3RyYXRvci52MS5SZXNldFJlZ3Rlc3RSZXNwb25zZTAB');
