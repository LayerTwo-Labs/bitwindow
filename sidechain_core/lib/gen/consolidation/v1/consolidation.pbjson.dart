// This is a generated file - do not edit.
//
// Generated from consolidation/v1/consolidation.proto.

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

import 'package:protobuf/well_known_types/google/protobuf/empty.pbjson.dart' as $0;

@$core.Deprecated('Use runStatusDescriptor instead')
const RunStatus$json = {
  '1': 'RunStatus',
  '2': [
    {'1': 'RUN_STATUS_UNSPECIFIED', '2': 0},
    {'1': 'RUN_STATUS_QUEUED', '2': 1},
    {'1': 'RUN_STATUS_SENDING', '2': 2},
    {'1': 'RUN_STATUS_PENDING', '2': 3},
    {'1': 'RUN_STATUS_CONFIRMED', '2': 4},
    {'1': 'RUN_STATUS_FAILED', '2': 5},
    {'1': 'RUN_STATUS_STOPPED', '2': 6},
  ],
};

/// Descriptor for `RunStatus`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List runStatusDescriptor =
    $convert.base64Decode('CglSdW5TdGF0dXMSGgoWUlVOX1NUQVRVU19VTlNQRUNJRklFRBAAEhUKEVJVTl9TVEFUVVNfUV'
        'VFVUVEEAESFgoSUlVOX1NUQVRVU19TRU5ESU5HEAISFgoSUlVOX1NUQVRVU19QRU5ESU5HEAMS'
        'GAoUUlVOX1NUQVRVU19DT05GSVJNRUQQBBIVChFSVU5fU1RBVFVTX0ZBSUxFRBAFEhYKElJVTl'
        '9TVEFUVVNfU1RPUFBFRBAG');

@$core.Deprecated('Use runDescriptor instead')
const Run$json = {
  '1': 'Run',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'outpoints', '3': 2, '4': 3, '5': 9, '10': 'outpoints'},
    {'1': 'status', '3': 3, '4': 1, '5': 14, '6': '.consolidation.v1.RunStatus', '10': 'status'},
    {'1': 'vbytes', '3': 4, '4': 1, '5': 3, '10': 'vbytes'},
    {'1': 'output_sats', '3': 5, '4': 1, '5': 3, '10': 'outputSats'},
    {'1': 'txid', '3': 6, '4': 1, '5': 9, '10': 'txid'},
    {'1': 'error', '3': 7, '4': 1, '5': 9, '10': 'error'},
    {'1': 'coins_frozen', '3': 8, '4': 1, '5': 8, '10': 'coinsFrozen'},
    {'1': 'address', '3': 9, '4': 1, '5': 9, '10': 'address'},
  ],
};

/// Descriptor for `Run`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List runDescriptor =
    $convert.base64Decode('CgNSdW4SDgoCaWQYASABKAlSAmlkEhwKCW91dHBvaW50cxgCIAMoCVIJb3V0cG9pbnRzEjMKBn'
        'N0YXR1cxgDIAEoDjIbLmNvbnNvbGlkYXRpb24udjEuUnVuU3RhdHVzUgZzdGF0dXMSFgoGdmJ5'
        'dGVzGAQgASgDUgZ2Ynl0ZXMSHwoLb3V0cHV0X3NhdHMYBSABKANSCm91dHB1dFNhdHMSEgoEdH'
        'hpZBgGIAEoCVIEdHhpZBIUCgVlcnJvchgHIAEoCVIFZXJyb3ISIQoMY29pbnNfZnJvemVuGAgg'
        'ASgIUgtjb2luc0Zyb3plbhIYCgdhZGRyZXNzGAkgASgJUgdhZGRyZXNz');

@$core.Deprecated('Use listRunsRequestDescriptor instead')
const ListRunsRequest$json = {
  '1': 'ListRunsRequest',
  '2': [
    {'1': 'wallet_id', '3': 1, '4': 1, '5': 9, '10': 'walletId'},
  ],
};

/// Descriptor for `ListRunsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listRunsRequestDescriptor =
    $convert.base64Decode('Cg9MaXN0UnVuc1JlcXVlc3QSGwoJd2FsbGV0X2lkGAEgASgJUgh3YWxsZXRJZA==');

@$core.Deprecated('Use listRunsResponseDescriptor instead')
const ListRunsResponse$json = {
  '1': 'ListRunsResponse',
  '2': [
    {'1': 'runs', '3': 1, '4': 3, '5': 11, '6': '.consolidation.v1.Run', '10': 'runs'},
  ],
};

/// Descriptor for `ListRunsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listRunsResponseDescriptor =
    $convert.base64Decode('ChBMaXN0UnVuc1Jlc3BvbnNlEikKBHJ1bnMYASADKAsyFS5jb25zb2xpZGF0aW9uLnYxLlJ1bl'
        'IEcnVucw==');

@$core.Deprecated('Use replaceRunsRequestDescriptor instead')
const ReplaceRunsRequest$json = {
  '1': 'ReplaceRunsRequest',
  '2': [
    {'1': 'wallet_id', '3': 1, '4': 1, '5': 9, '10': 'walletId'},
    {'1': 'runs', '3': 2, '4': 3, '5': 11, '6': '.consolidation.v1.Run', '10': 'runs'},
  ],
};

/// Descriptor for `ReplaceRunsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List replaceRunsRequestDescriptor =
    $convert.base64Decode('ChJSZXBsYWNlUnVuc1JlcXVlc3QSGwoJd2FsbGV0X2lkGAEgASgJUgh3YWxsZXRJZBIpCgRydW'
        '5zGAIgAygLMhUuY29uc29saWRhdGlvbi52MS5SdW5SBHJ1bnM=');

@$core.Deprecated('Use replaceRunsResponseDescriptor instead')
const ReplaceRunsResponse$json = {
  '1': 'ReplaceRunsResponse',
  '2': [
    {'1': 'ids', '3': 1, '4': 3, '5': 9, '10': 'ids'},
  ],
};

/// Descriptor for `ReplaceRunsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List replaceRunsResponseDescriptor =
    $convert.base64Decode('ChNSZXBsYWNlUnVuc1Jlc3BvbnNlEhAKA2lkcxgBIAMoCVIDaWRz');

@$core.Deprecated('Use saveRunRequestDescriptor instead')
const SaveRunRequest$json = {
  '1': 'SaveRunRequest',
  '2': [
    {'1': 'run', '3': 1, '4': 1, '5': 11, '6': '.consolidation.v1.Run', '10': 'run'},
  ],
};

/// Descriptor for `SaveRunRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List saveRunRequestDescriptor =
    $convert.base64Decode('Cg5TYXZlUnVuUmVxdWVzdBInCgNydW4YASABKAsyFS5jb25zb2xpZGF0aW9uLnYxLlJ1blIDcn'
        'Vu');

const $core.Map<$core.String, $core.dynamic> ConsolidationServiceBase$json = {
  '1': 'ConsolidationService',
  '2': [
    {'1': 'ListRuns', '2': '.consolidation.v1.ListRunsRequest', '3': '.consolidation.v1.ListRunsResponse'},
    {'1': 'ReplaceRuns', '2': '.consolidation.v1.ReplaceRunsRequest', '3': '.consolidation.v1.ReplaceRunsResponse'},
    {'1': 'SaveRun', '2': '.consolidation.v1.SaveRunRequest', '3': '.google.protobuf.Empty'},
  ],
};

@$core.Deprecated('Use consolidationServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> ConsolidationServiceBase$messageJson = {
  '.consolidation.v1.ListRunsRequest': ListRunsRequest$json,
  '.consolidation.v1.ListRunsResponse': ListRunsResponse$json,
  '.consolidation.v1.Run': Run$json,
  '.consolidation.v1.ReplaceRunsRequest': ReplaceRunsRequest$json,
  '.consolidation.v1.ReplaceRunsResponse': ReplaceRunsResponse$json,
  '.consolidation.v1.SaveRunRequest': SaveRunRequest$json,
  '.google.protobuf.Empty': $0.Empty$json,
};

/// Descriptor for `ConsolidationService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List consolidationServiceDescriptor =
    $convert.base64Decode('ChRDb25zb2xpZGF0aW9uU2VydmljZRJRCghMaXN0UnVucxIhLmNvbnNvbGlkYXRpb24udjEuTG'
        'lzdFJ1bnNSZXF1ZXN0GiIuY29uc29saWRhdGlvbi52MS5MaXN0UnVuc1Jlc3BvbnNlEloKC1Jl'
        'cGxhY2VSdW5zEiQuY29uc29saWRhdGlvbi52MS5SZXBsYWNlUnVuc1JlcXVlc3QaJS5jb25zb2'
        'xpZGF0aW9uLnYxLlJlcGxhY2VSdW5zUmVzcG9uc2USQwoHU2F2ZVJ1bhIgLmNvbnNvbGlkYXRp'
        'b24udjEuU2F2ZVJ1blJlcXVlc3QaFi5nb29nbGUucHJvdG9idWYuRW1wdHk=');
