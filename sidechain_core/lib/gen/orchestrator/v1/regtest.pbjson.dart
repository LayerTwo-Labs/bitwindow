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

@$core.Deprecated('Use btcGuestRequestDescriptor instead')
const BtcGuestRequest$json = {
  '1': 'BtcGuestRequest',
  '2': [
    {'1': 'blocks', '3': 1, '4': 1, '5': 5, '10': 'blocks'},
    {'1': 'depth', '3': 2, '4': 1, '5': 5, '10': 'depth'},
  ],
};

/// Descriptor for `BtcGuestRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List btcGuestRequestDescriptor = $convert.base64Decode(
    'Cg9CdGNHdWVzdFJlcXVlc3QSFgoGYmxvY2tzGAEgASgFUgZibG9ja3MSFAoFZGVwdGgYAiABKAVS'
    'BWRlcHRo');

@$core.Deprecated('Use btcGuestStatusDescriptor instead')
const BtcGuestStatus$json = {
  '1': 'BtcGuestStatus',
  '2': [
    {'1': 'configured', '3': 1, '4': 1, '5': 8, '10': 'configured'},
    {'1': 'running', '3': 2, '4': 1, '5': 8, '10': 'running'},
    {'1': 'height', '3': 3, '4': 1, '5': 3, '10': 'height'},
    {'1': 'tip_hash', '3': 4, '4': 1, '5': 9, '10': 'tipHash'},
    {'1': 'rpc_url', '3': 5, '4': 1, '5': 9, '10': 'rpcUrl'},
    {'1': 'datadir', '3': 6, '4': 1, '5': 9, '10': 'datadir'},
    {'1': 'error', '3': 7, '4': 1, '5': 9, '10': 'error'},
    {'1': 'old_tip_hash', '3': 8, '4': 1, '5': 9, '10': 'oldTipHash'},
  ],
};

/// Descriptor for `BtcGuestStatus`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List btcGuestStatusDescriptor = $convert.base64Decode(
    'Cg5CdGNHdWVzdFN0YXR1cxIeCgpjb25maWd1cmVkGAEgASgIUgpjb25maWd1cmVkEhgKB3J1bm5p'
    'bmcYAiABKAhSB3J1bm5pbmcSFgoGaGVpZ2h0GAMgASgDUgZoZWlnaHQSGQoIdGlwX2hhc2gYBCAB'
    'KAlSB3RpcEhhc2gSFwoHcnBjX3VybBgFIAEoCVIGcnBjVXJsEhgKB2RhdGFkaXIYBiABKAlSB2Rh'
    'dGFkaXISFAoFZXJyb3IYByABKAlSBWVycm9yEiAKDG9sZF90aXBfaGFzaBgIIAEoCVIKb2xkVGlw'
    'SGFzaA==');

const $core.Map<$core.String, $core.dynamic> RegtestServiceBase$json = {
  '1': 'RegtestService',
  '2': [
    {
      '1': 'ResetRegtest',
      '2': '.orchestrator.v1.ResetRegtestRequest',
      '3': '.orchestrator.v1.ResetRegtestResponse',
      '6': true
    },
    {'1': 'GetBtcGuest', '2': '.orchestrator.v1.BtcGuestRequest', '3': '.orchestrator.v1.BtcGuestStatus'},
    {'1': 'StartBtcGuest', '2': '.orchestrator.v1.BtcGuestRequest', '3': '.orchestrator.v1.BtcGuestStatus'},
    {'1': 'MineBtcGuest', '2': '.orchestrator.v1.BtcGuestRequest', '3': '.orchestrator.v1.BtcGuestStatus'},
    {'1': 'ReorgBtcGuest', '2': '.orchestrator.v1.BtcGuestRequest', '3': '.orchestrator.v1.BtcGuestStatus'},
  ],
};

@$core.Deprecated('Use regtestServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> RegtestServiceBase$messageJson = {
  '.orchestrator.v1.ResetRegtestRequest': ResetRegtestRequest$json,
  '.orchestrator.v1.ResetRegtestResponse': ResetRegtestResponse$json,
  '.orchestrator.v1.BtcGuestRequest': BtcGuestRequest$json,
  '.orchestrator.v1.BtcGuestStatus': BtcGuestStatus$json,
};

/// Descriptor for `RegtestService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List regtestServiceDescriptor = $convert.base64Decode(
    'Cg5SZWd0ZXN0U2VydmljZRJdCgxSZXNldFJlZ3Rlc3QSJC5vcmNoZXN0cmF0b3IudjEuUmVzZXRS'
    'ZWd0ZXN0UmVxdWVzdBolLm9yY2hlc3RyYXRvci52MS5SZXNldFJlZ3Rlc3RSZXNwb25zZTABElAK'
    'C0dldEJ0Y0d1ZXN0EiAub3JjaGVzdHJhdG9yLnYxLkJ0Y0d1ZXN0UmVxdWVzdBofLm9yY2hlc3Ry'
    'YXRvci52MS5CdGNHdWVzdFN0YXR1cxJSCg1TdGFydEJ0Y0d1ZXN0EiAub3JjaGVzdHJhdG9yLnYx'
    'LkJ0Y0d1ZXN0UmVxdWVzdBofLm9yY2hlc3RyYXRvci52MS5CdGNHdWVzdFN0YXR1cxJRCgxNaW5l'
    'QnRjR3Vlc3QSIC5vcmNoZXN0cmF0b3IudjEuQnRjR3Vlc3RSZXF1ZXN0Gh8ub3JjaGVzdHJhdG9y'
    'LnYxLkJ0Y0d1ZXN0U3RhdHVzElIKDVJlb3JnQnRjR3Vlc3QSIC5vcmNoZXN0cmF0b3IudjEuQnRj'
    'R3Vlc3RSZXF1ZXN0Gh8ub3JjaGVzdHJhdG9yLnYxLkJ0Y0d1ZXN0U3RhdHVz');
