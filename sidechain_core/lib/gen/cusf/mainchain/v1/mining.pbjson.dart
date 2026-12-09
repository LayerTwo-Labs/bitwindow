// This is a generated file - do not edit.
//
// Generated from cusf/mainchain/v1/mining.proto.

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

import 'package:protobuf/well_known_types/google/protobuf/wrappers.pbjson.dart' as $0;

import '../../common/v1/common.pbjson.dart' as $1;

@$core.Deprecated('Use generateToAddressRequestDescriptor instead')
const GenerateToAddressRequest$json = {
  '1': 'GenerateToAddressRequest',
  '2': [
    {'1': 'blocks', '3': 1, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'blocks'},
    {'1': 'address', '3': 2, '4': 1, '5': 9, '10': 'address'},
  ],
};

/// Descriptor for `GenerateToAddressRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List generateToAddressRequestDescriptor =
    $convert.base64Decode('ChhHZW5lcmF0ZVRvQWRkcmVzc1JlcXVlc3QSNAoGYmxvY2tzGAEgASgLMhwuZ29vZ2xlLnByb3'
        'RvYnVmLlVJbnQzMlZhbHVlUgZibG9ja3MSGAoHYWRkcmVzcxgCIAEoCVIHYWRkcmVzcw==');

@$core.Deprecated('Use generateToAddressResponseDescriptor instead')
const GenerateToAddressResponse$json = {
  '1': 'GenerateToAddressResponse',
  '2': [
    {'1': 'block_hashes', '3': 1, '4': 3, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'blockHashes'},
  ],
};

/// Descriptor for `GenerateToAddressResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List generateToAddressResponseDescriptor =
    $convert.base64Decode('ChlHZW5lcmF0ZVRvQWRkcmVzc1Jlc3BvbnNlEj0KDGJsb2NrX2hhc2hlcxgBIAMoCzIaLmN1c2'
        'YuY29tbW9uLnYxLlJldmVyc2VIZXhSC2Jsb2NrSGFzaGVz');

const $core.Map<$core.String, $core.dynamic> MiningServiceBase$json = {
  '1': 'MiningService',
  '2': [
    {
      '1': 'GenerateToAddress',
      '2': '.cusf.mainchain.v1.GenerateToAddressRequest',
      '3': '.cusf.mainchain.v1.GenerateToAddressResponse'
    },
  ],
};

@$core.Deprecated('Use miningServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> MiningServiceBase$messageJson = {
  '.cusf.mainchain.v1.GenerateToAddressRequest': GenerateToAddressRequest$json,
  '.google.protobuf.UInt32Value': $0.UInt32Value$json,
  '.cusf.mainchain.v1.GenerateToAddressResponse': GenerateToAddressResponse$json,
  '.cusf.common.v1.ReverseHex': $1.ReverseHex$json,
  '.google.protobuf.StringValue': $0.StringValue$json,
};

/// Descriptor for `MiningService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List miningServiceDescriptor =
    $convert.base64Decode('Cg1NaW5pbmdTZXJ2aWNlEm4KEUdlbmVyYXRlVG9BZGRyZXNzEisuY3VzZi5tYWluY2hhaW4udj'
        'EuR2VuZXJhdGVUb0FkZHJlc3NSZXF1ZXN0GiwuY3VzZi5tYWluY2hhaW4udjEuR2VuZXJhdGVU'
        'b0FkZHJlc3NSZXNwb25zZQ==');
