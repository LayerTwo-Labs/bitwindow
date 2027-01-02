// This is a generated file - do not edit.
//
// Generated from orchestrator/v1/bitcoin_conf.proto.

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

@$core.Deprecated('Use walletBackendDescriptor instead')
const WalletBackend$json = {
  '1': 'WalletBackend',
  '2': [
    {'1': 'WALLET_BACKEND_UNSPECIFIED', '2': 0},
    {'1': 'WALLET_BACKEND_ELECTRUM', '2': 1},
    {'1': 'WALLET_BACKEND_CORE', '2': 2},
  ],
  '4': [
    {'1': 3, '2': 3},
  ],
  '5': ['WALLET_BACKEND_ENFORCER'],
};

/// Descriptor for `WalletBackend`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List walletBackendDescriptor =
    $convert.base64Decode('Cg1XYWxsZXRCYWNrZW5kEh4KGldBTExFVF9CQUNLRU5EX1VOU1BFQ0lGSUVEEAASGwoXV0FMTE'
        'VUX0JBQ0tFTkRfRUxFQ1RSVU0QARIXChNXQUxMRVRfQkFDS0VORF9DT1JFEAIiBAgDEAMqF1dB'
        'TExFVF9CQUNLRU5EX0VORk9SQ0VS');

@$core.Deprecated('Use getBitcoinConfigRequestDescriptor instead')
const GetBitcoinConfigRequest$json = {
  '1': 'GetBitcoinConfigRequest',
};

/// Descriptor for `GetBitcoinConfigRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBitcoinConfigRequestDescriptor =
    $convert.base64Decode('ChdHZXRCaXRjb2luQ29uZmlnUmVxdWVzdA==');

@$core.Deprecated('Use getBitcoinConfigResponseDescriptor instead')
const GetBitcoinConfigResponse$json = {
  '1': 'GetBitcoinConfigResponse',
  '2': [
    {'1': 'network', '3': 1, '4': 1, '5': 9, '10': 'network'},
    {'1': 'rpc_port', '3': 2, '4': 1, '5': 5, '10': 'rpcPort'},
    {'1': 'has_private_conf', '3': 3, '4': 1, '5': 8, '10': 'hasPrivateConf'},
    {'1': 'config_path', '3': 4, '4': 1, '5': 9, '10': 'configPath'},
    {'1': 'detected_data_dir', '3': 5, '4': 1, '5': 9, '10': 'detectedDataDir'},
    {'1': 'config_content', '3': 6, '4': 1, '5': 9, '10': 'configContent'},
    {'1': 'network_supports_sidechains', '3': 7, '4': 1, '5': 8, '10': 'networkSupportsSidechains'},
    {'1': 'is_demo_mode', '3': 8, '4': 1, '5': 8, '10': 'isDemoMode'},
    {'1': 'rpc_user', '3': 9, '4': 1, '5': 9, '10': 'rpcUser'},
    {'1': 'rpc_password', '3': 10, '4': 1, '5': 9, '10': 'rpcPassword'},
    {'1': 'default_datadir', '3': 11, '4': 1, '5': 9, '10': 'defaultDatadir'},
    {'1': 'ecash_datadir', '3': 13, '4': 1, '5': 9, '10': 'ecashDatadir'},
    {'1': 'must_select_datadir', '3': 15, '4': 1, '5': 8, '10': 'mustSelectDatadir'},
    {'1': 'ecash_esplora_url', '3': 16, '4': 1, '5': 9, '10': 'ecashEsploraUrl'},
    {'1': 'ecash_explorer_host', '3': 17, '4': 1, '5': 9, '10': 'ecashExplorerHost'},
    {'1': 'esplora_url', '3': 18, '4': 1, '5': 9, '10': 'esploraUrl'},
  ],
  '9': [
    {'1': 12, '2': 13},
  ],
};

/// Descriptor for `GetBitcoinConfigResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBitcoinConfigResponseDescriptor =
    $convert.base64Decode('ChhHZXRCaXRjb2luQ29uZmlnUmVzcG9uc2USGAoHbmV0d29yaxgBIAEoCVIHbmV0d29yaxIZCg'
        'hycGNfcG9ydBgCIAEoBVIHcnBjUG9ydBIoChBoYXNfcHJpdmF0ZV9jb25mGAMgASgIUg5oYXNQ'
        'cml2YXRlQ29uZhIfCgtjb25maWdfcGF0aBgEIAEoCVIKY29uZmlnUGF0aBIqChFkZXRlY3RlZF'
        '9kYXRhX2RpchgFIAEoCVIPZGV0ZWN0ZWREYXRhRGlyEiUKDmNvbmZpZ19jb250ZW50GAYgASgJ'
        'Ug1jb25maWdDb250ZW50Ej4KG25ldHdvcmtfc3VwcG9ydHNfc2lkZWNoYWlucxgHIAEoCFIZbm'
        'V0d29ya1N1cHBvcnRzU2lkZWNoYWlucxIgCgxpc19kZW1vX21vZGUYCCABKAhSCmlzRGVtb01v'
        'ZGUSGQoIcnBjX3VzZXIYCSABKAlSB3JwY1VzZXISIQoMcnBjX3Bhc3N3b3JkGAogASgJUgtycG'
        'NQYXNzd29yZBInCg9kZWZhdWx0X2RhdGFkaXIYCyABKAlSDmRlZmF1bHREYXRhZGlyEiMKDWVj'
        'YXNoX2RhdGFkaXIYDSABKAlSDGVjYXNoRGF0YWRpchIuChNtdXN0X3NlbGVjdF9kYXRhZGlyGA'
        '8gASgIUhFtdXN0U2VsZWN0RGF0YWRpchIqChFlY2FzaF9lc3Bsb3JhX3VybBgQIAEoCVIPZWNh'
        'c2hFc3Bsb3JhVXJsEi4KE2VjYXNoX2V4cGxvcmVyX2hvc3QYESABKAlSEWVjYXNoRXhwbG9yZX'
        'JIb3N0Eh8KC2VzcGxvcmFfdXJsGBIgASgJUgplc3Bsb3JhVXJsSgQIDBAN');

@$core.Deprecated('Use getBitcoinNetworkInfoRequestDescriptor instead')
const GetBitcoinNetworkInfoRequest$json = {
  '1': 'GetBitcoinNetworkInfoRequest',
};

/// Descriptor for `GetBitcoinNetworkInfoRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBitcoinNetworkInfoRequestDescriptor =
    $convert.base64Decode('ChxHZXRCaXRjb2luTmV0d29ya0luZm9SZXF1ZXN0');

@$core.Deprecated('Use getBitcoinNetworkInfoResponseDescriptor instead')
const GetBitcoinNetworkInfoResponse$json = {
  '1': 'GetBitcoinNetworkInfoResponse',
  '2': [
    {'1': 'network', '3': 1, '4': 1, '5': 9, '10': 'network'},
    {'1': 'has_private_conf', '3': 2, '4': 1, '5': 8, '10': 'hasPrivateConf'},
    {'1': 'signet_challenge', '3': 3, '4': 1, '5': 9, '10': 'signetChallenge'},
    {'1': 'addnodes', '3': 4, '4': 3, '5': 9, '10': 'addnodes'},
    {'1': 'connect_peers', '3': 5, '4': 3, '5': 9, '10': 'connectPeers'},
  ],
};

/// Descriptor for `GetBitcoinNetworkInfoResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBitcoinNetworkInfoResponseDescriptor =
    $convert.base64Decode('Ch1HZXRCaXRjb2luTmV0d29ya0luZm9SZXNwb25zZRIYCgduZXR3b3JrGAEgASgJUgduZXR3b3'
        'JrEigKEGhhc19wcml2YXRlX2NvbmYYAiABKAhSDmhhc1ByaXZhdGVDb25mEikKEHNpZ25ldF9j'
        'aGFsbGVuZ2UYAyABKAlSD3NpZ25ldENoYWxsZW5nZRIaCghhZGRub2RlcxgEIAMoCVIIYWRkbm'
        '9kZXMSIwoNY29ubmVjdF9wZWVycxgFIAMoCVIMY29ubmVjdFBlZXJz');

@$core.Deprecated('Use listNetworksRequestDescriptor instead')
const ListNetworksRequest$json = {
  '1': 'ListNetworksRequest',
};

/// Descriptor for `ListNetworksRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listNetworksRequestDescriptor = $convert.base64Decode('ChNMaXN0TmV0d29ya3NSZXF1ZXN0');

@$core.Deprecated('Use networkOptionDescriptor instead')
const NetworkOption$json = {
  '1': 'NetworkOption',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'display_name', '3': 2, '4': 1, '5': 9, '10': 'displayName'},
    {'1': 'network', '3': 3, '4': 1, '5': 9, '10': 'network'},
    {'1': 'is_current', '3': 4, '4': 1, '5': 8, '10': 'isCurrent'},
    {'1': 'explorer_host', '3': 5, '4': 1, '5': 9, '10': 'explorerHost'},
    {'1': 'solana_site_url', '3': 6, '4': 1, '5': 9, '10': 'solanaSiteUrl'},
  ],
};

/// Descriptor for `NetworkOption`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List networkOptionDescriptor =
    $convert.base64Decode('Cg1OZXR3b3JrT3B0aW9uEg4KAmlkGAEgASgJUgJpZBIhCgxkaXNwbGF5X25hbWUYAiABKAlSC2'
        'Rpc3BsYXlOYW1lEhgKB25ldHdvcmsYAyABKAlSB25ldHdvcmsSHQoKaXNfY3VycmVudBgEIAEo'
        'CFIJaXNDdXJyZW50EiMKDWV4cGxvcmVyX2hvc3QYBSABKAlSDGV4cGxvcmVySG9zdBImCg9zb2'
        'xhbmFfc2l0ZV91cmwYBiABKAlSDXNvbGFuYVNpdGVVcmw=');

@$core.Deprecated('Use listNetworksResponseDescriptor instead')
const ListNetworksResponse$json = {
  '1': 'ListNetworksResponse',
  '2': [
    {'1': 'networks', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.NetworkOption', '10': 'networks'},
  ],
};

/// Descriptor for `ListNetworksResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listNetworksResponseDescriptor =
    $convert.base64Decode('ChRMaXN0TmV0d29ya3NSZXNwb25zZRI6CghuZXR3b3JrcxgBIAMoCzIeLm9yY2hlc3RyYXRvci'
        '52MS5OZXR3b3JrT3B0aW9uUghuZXR3b3Jrcw==');

@$core.Deprecated('Use watchBitcoinConfigRequestDescriptor instead')
const WatchBitcoinConfigRequest$json = {
  '1': 'WatchBitcoinConfigRequest',
};

/// Descriptor for `WatchBitcoinConfigRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchBitcoinConfigRequestDescriptor =
    $convert.base64Decode('ChlXYXRjaEJpdGNvaW5Db25maWdSZXF1ZXN0');

@$core.Deprecated('Use watchBitcoinConfigResponseDescriptor instead')
const WatchBitcoinConfigResponse$json = {
  '1': 'WatchBitcoinConfigResponse',
  '2': [
    {'1': 'config', '3': 1, '4': 1, '5': 11, '6': '.orchestrator.v1.GetBitcoinConfigResponse', '10': 'config'},
    {'1': 'networks', '3': 2, '4': 3, '5': 11, '6': '.orchestrator.v1.NetworkOption', '10': 'networks'},
    {'1': 'heartbeat', '3': 3, '4': 1, '5': 8, '10': 'heartbeat'},
  ],
};

/// Descriptor for `WatchBitcoinConfigResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchBitcoinConfigResponseDescriptor =
    $convert.base64Decode('ChpXYXRjaEJpdGNvaW5Db25maWdSZXNwb25zZRJBCgZjb25maWcYASABKAsyKS5vcmNoZXN0cm'
        'F0b3IudjEuR2V0Qml0Y29pbkNvbmZpZ1Jlc3BvbnNlUgZjb25maWcSOgoIbmV0d29ya3MYAiAD'
        'KAsyHi5vcmNoZXN0cmF0b3IudjEuTmV0d29ya09wdGlvblIIbmV0d29ya3MSHAoJaGVhcnRiZW'
        'F0GAMgASgIUgloZWFydGJlYXQ=');

@$core.Deprecated('Use takeNewNetworksRequestDescriptor instead')
const TakeNewNetworksRequest$json = {
  '1': 'TakeNewNetworksRequest',
};

/// Descriptor for `TakeNewNetworksRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List takeNewNetworksRequestDescriptor =
    $convert.base64Decode('ChZUYWtlTmV3TmV0d29ya3NSZXF1ZXN0');

@$core.Deprecated('Use takeNewNetworksResponseDescriptor instead')
const TakeNewNetworksResponse$json = {
  '1': 'TakeNewNetworksResponse',
  '2': [
    {'1': 'networks', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.NetworkOption', '10': 'networks'},
  ],
};

/// Descriptor for `TakeNewNetworksResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List takeNewNetworksResponseDescriptor =
    $convert.base64Decode('ChdUYWtlTmV3TmV0d29ya3NSZXNwb25zZRI6CghuZXR3b3JrcxgBIAMoCzIeLm9yY2hlc3RyYX'
        'Rvci52MS5OZXR3b3JrT3B0aW9uUghuZXR3b3Jrcw==');

@$core.Deprecated('Use prepareNetworkChangeRequestDescriptor instead')
const PrepareNetworkChangeRequest$json = {
  '1': 'PrepareNetworkChangeRequest',
  '2': [
    {'1': 'network', '3': 1, '4': 1, '5': 9, '10': 'network'},
    {'1': 'wallet_backend', '3': 2, '4': 1, '5': 14, '6': '.orchestrator.v1.WalletBackend', '10': 'walletBackend'},
    {'1': 'wallet_id', '3': 3, '4': 1, '5': 9, '10': 'walletId'},
  ],
};

/// Descriptor for `PrepareNetworkChangeRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List prepareNetworkChangeRequestDescriptor =
    $convert.base64Decode('ChtQcmVwYXJlTmV0d29ya0NoYW5nZVJlcXVlc3QSGAoHbmV0d29yaxgBIAEoCVIHbmV0d29yax'
        'JFCg53YWxsZXRfYmFja2VuZBgCIAEoDjIeLm9yY2hlc3RyYXRvci52MS5XYWxsZXRCYWNrZW5k'
        'Ug13YWxsZXRCYWNrZW5kEhsKCXdhbGxldF9pZBgDIAEoCVIId2FsbGV0SWQ=');

@$core.Deprecated('Use networkChangePlanDescriptor instead')
const NetworkChangePlan$json = {
  '1': 'NetworkChangePlan',
  '2': [
    {'1': 'network', '3': 1, '4': 1, '5': 9, '10': 'network'},
    {'1': 'wallet_backend', '3': 2, '4': 1, '5': 14, '6': '.orchestrator.v1.WalletBackend', '10': 'walletBackend'},
    {'1': 'must_select_datadir', '3': 3, '4': 1, '5': 8, '10': 'mustSelectDatadir'},
    {'1': 'datadir', '3': 4, '4': 1, '5': 9, '10': 'datadir'},
    {'1': 'datadir_group', '3': 5, '4': 1, '5': 9, '10': 'datadirGroup'},
    {'1': 'needs_local_backends', '3': 6, '4': 1, '5': 8, '10': 'needsLocalBackends'},
    {'1': 'implies_chain_download', '3': 7, '4': 1, '5': 8, '10': 'impliesChainDownload'},
    {'1': 'missing_binaries', '3': 8, '4': 3, '5': 9, '10': 'missingBinaries'},
    {'1': 'needs_binary_download', '3': 9, '4': 1, '5': 8, '10': 'needsBinaryDownload'},
    {'1': 'no_op', '3': 10, '4': 1, '5': 8, '10': 'noOp'},
  ],
};

/// Descriptor for `NetworkChangePlan`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List networkChangePlanDescriptor =
    $convert.base64Decode('ChFOZXR3b3JrQ2hhbmdlUGxhbhIYCgduZXR3b3JrGAEgASgJUgduZXR3b3JrEkUKDndhbGxldF'
        '9iYWNrZW5kGAIgASgOMh4ub3JjaGVzdHJhdG9yLnYxLldhbGxldEJhY2tlbmRSDXdhbGxldEJh'
        'Y2tlbmQSLgoTbXVzdF9zZWxlY3RfZGF0YWRpchgDIAEoCFIRbXVzdFNlbGVjdERhdGFkaXISGA'
        'oHZGF0YWRpchgEIAEoCVIHZGF0YWRpchIjCg1kYXRhZGlyX2dyb3VwGAUgASgJUgxkYXRhZGly'
        'R3JvdXASMAoUbmVlZHNfbG9jYWxfYmFja2VuZHMYBiABKAhSEm5lZWRzTG9jYWxCYWNrZW5kcx'
        'I0ChZpbXBsaWVzX2NoYWluX2Rvd25sb2FkGAcgASgIUhRpbXBsaWVzQ2hhaW5Eb3dubG9hZBIp'
        'ChBtaXNzaW5nX2JpbmFyaWVzGAggAygJUg9taXNzaW5nQmluYXJpZXMSMgoVbmVlZHNfYmluYX'
        'J5X2Rvd25sb2FkGAkgASgIUhNuZWVkc0JpbmFyeURvd25sb2FkEhMKBW5vX29wGAogASgIUgRu'
        'b09w');

@$core.Deprecated('Use setBitcoinConfigNetworkRequestDescriptor instead')
const SetBitcoinConfigNetworkRequest$json = {
  '1': 'SetBitcoinConfigNetworkRequest',
  '2': [
    {'1': 'network', '3': 1, '4': 1, '5': 9, '10': 'network'},
    {'1': 'data_dir', '3': 2, '4': 1, '5': 9, '10': 'dataDir'},
  ],
};

/// Descriptor for `SetBitcoinConfigNetworkRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setBitcoinConfigNetworkRequestDescriptor =
    $convert.base64Decode('Ch5TZXRCaXRjb2luQ29uZmlnTmV0d29ya1JlcXVlc3QSGAoHbmV0d29yaxgBIAEoCVIHbmV0d2'
        '9yaxIZCghkYXRhX2RpchgCIAEoCVIHZGF0YURpcg==');

@$core.Deprecated('Use setBitcoinConfigNetworkResponseDescriptor instead')
const SetBitcoinConfigNetworkResponse$json = {
  '1': 'SetBitcoinConfigNetworkResponse',
  '2': [
    {'1': 'applied', '3': 1, '4': 1, '5': 11, '6': '.orchestrator.v1.NetworkChangePlan', '10': 'applied'},
  ],
};

/// Descriptor for `SetBitcoinConfigNetworkResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setBitcoinConfigNetworkResponseDescriptor =
    $convert.base64Decode('Ch9TZXRCaXRjb2luQ29uZmlnTmV0d29ya1Jlc3BvbnNlEjwKB2FwcGxpZWQYASABKAsyIi5vcm'
        'NoZXN0cmF0b3IudjEuTmV0d29ya0NoYW5nZVBsYW5SB2FwcGxpZWQ=');

@$core.Deprecated('Use getBitcoinDataDirRequestDescriptor instead')
const GetBitcoinDataDirRequest$json = {
  '1': 'GetBitcoinDataDirRequest',
};

/// Descriptor for `GetBitcoinDataDirRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBitcoinDataDirRequestDescriptor =
    $convert.base64Decode('ChhHZXRCaXRjb2luRGF0YURpclJlcXVlc3Q=');

@$core.Deprecated('Use getBitcoinDataDirResponseDescriptor instead')
const GetBitcoinDataDirResponse$json = {
  '1': 'GetBitcoinDataDirResponse',
  '2': [
    {'1': 'network', '3': 1, '4': 1, '5': 9, '10': 'network'},
    {'1': 'data_dir', '3': 2, '4': 1, '5': 9, '10': 'dataDir'},
    {'1': 'has_private_conf', '3': 3, '4': 1, '5': 8, '10': 'hasPrivateConf'},
    {'1': 'picked_dir', '3': 4, '4': 1, '5': 9, '10': 'pickedDir'},
  ],
};

/// Descriptor for `GetBitcoinDataDirResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBitcoinDataDirResponseDescriptor =
    $convert.base64Decode('ChlHZXRCaXRjb2luRGF0YURpclJlc3BvbnNlEhgKB25ldHdvcmsYASABKAlSB25ldHdvcmsSGQ'
        'oIZGF0YV9kaXIYAiABKAlSB2RhdGFEaXISKAoQaGFzX3ByaXZhdGVfY29uZhgDIAEoCFIOaGFz'
        'UHJpdmF0ZUNvbmYSHQoKcGlja2VkX2RpchgEIAEoCVIJcGlja2VkRGly');

@$core.Deprecated('Use setBitcoinConfigDataDirRequestDescriptor instead')
const SetBitcoinConfigDataDirRequest$json = {
  '1': 'SetBitcoinConfigDataDirRequest',
  '2': [
    {'1': 'data_dir', '3': 1, '4': 1, '5': 9, '10': 'dataDir'},
    {'1': 'network', '3': 2, '4': 1, '5': 9, '10': 'network'},
  ],
};

/// Descriptor for `SetBitcoinConfigDataDirRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setBitcoinConfigDataDirRequestDescriptor =
    $convert.base64Decode('Ch5TZXRCaXRjb2luQ29uZmlnRGF0YURpclJlcXVlc3QSGQoIZGF0YV9kaXIYASABKAlSB2RhdG'
        'FEaXISGAoHbmV0d29yaxgCIAEoCVIHbmV0d29yaw==');

@$core.Deprecated('Use setBitcoinConfigDataDirResponseDescriptor instead')
const SetBitcoinConfigDataDirResponse$json = {
  '1': 'SetBitcoinConfigDataDirResponse',
};

/// Descriptor for `SetBitcoinConfigDataDirResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setBitcoinConfigDataDirResponseDescriptor =
    $convert.base64Decode('Ch9TZXRCaXRjb2luQ29uZmlnRGF0YURpclJlc3BvbnNl');

@$core.Deprecated('Use writeBitcoinConfigRequestDescriptor instead')
const WriteBitcoinConfigRequest$json = {
  '1': 'WriteBitcoinConfigRequest',
  '2': [
    {'1': 'config_content', '3': 1, '4': 1, '5': 9, '10': 'configContent'},
  ],
};

/// Descriptor for `WriteBitcoinConfigRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List writeBitcoinConfigRequestDescriptor =
    $convert.base64Decode('ChlXcml0ZUJpdGNvaW5Db25maWdSZXF1ZXN0EiUKDmNvbmZpZ19jb250ZW50GAEgASgJUg1jb2'
        '5maWdDb250ZW50');

@$core.Deprecated('Use writeBitcoinConfigResponseDescriptor instead')
const WriteBitcoinConfigResponse$json = {
  '1': 'WriteBitcoinConfigResponse',
};

/// Descriptor for `WriteBitcoinConfigResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List writeBitcoinConfigResponseDescriptor =
    $convert.base64Decode('ChpXcml0ZUJpdGNvaW5Db25maWdSZXNwb25zZQ==');

const $core.Map<$core.String, $core.dynamic> BitcoinConfServiceBase$json = {
  '1': 'BitcoinConfService',
  '2': [
    {
      '1': 'GetBitcoinConfig',
      '2': '.orchestrator.v1.GetBitcoinConfigRequest',
      '3': '.orchestrator.v1.GetBitcoinConfigResponse'
    },
    {
      '1': 'GetBitcoinNetworkInfo',
      '2': '.orchestrator.v1.GetBitcoinNetworkInfoRequest',
      '3': '.orchestrator.v1.GetBitcoinNetworkInfoResponse'
    },
    {
      '1': 'WatchBitcoinConfig',
      '2': '.orchestrator.v1.WatchBitcoinConfigRequest',
      '3': '.orchestrator.v1.WatchBitcoinConfigResponse',
      '6': true
    },
    {
      '1': 'PrepareNetworkChange',
      '2': '.orchestrator.v1.PrepareNetworkChangeRequest',
      '3': '.orchestrator.v1.NetworkChangePlan'
    },
    {'1': 'ListNetworks', '2': '.orchestrator.v1.ListNetworksRequest', '3': '.orchestrator.v1.ListNetworksResponse'},
    {
      '1': 'TakeNewNetworks',
      '2': '.orchestrator.v1.TakeNewNetworksRequest',
      '3': '.orchestrator.v1.TakeNewNetworksResponse'
    },
    {
      '1': 'SetBitcoinConfigNetwork',
      '2': '.orchestrator.v1.SetBitcoinConfigNetworkRequest',
      '3': '.orchestrator.v1.SetBitcoinConfigNetworkResponse'
    },
    {
      '1': 'SetBitcoinConfigDataDir',
      '2': '.orchestrator.v1.SetBitcoinConfigDataDirRequest',
      '3': '.orchestrator.v1.SetBitcoinConfigDataDirResponse'
    },
    {
      '1': 'GetBitcoinDataDir',
      '2': '.orchestrator.v1.GetBitcoinDataDirRequest',
      '3': '.orchestrator.v1.GetBitcoinDataDirResponse'
    },
    {
      '1': 'WriteBitcoinConfig',
      '2': '.orchestrator.v1.WriteBitcoinConfigRequest',
      '3': '.orchestrator.v1.WriteBitcoinConfigResponse'
    },
  ],
};

@$core.Deprecated('Use bitcoinConfServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> BitcoinConfServiceBase$messageJson = {
  '.orchestrator.v1.GetBitcoinConfigRequest': GetBitcoinConfigRequest$json,
  '.orchestrator.v1.GetBitcoinConfigResponse': GetBitcoinConfigResponse$json,
  '.orchestrator.v1.GetBitcoinNetworkInfoRequest': GetBitcoinNetworkInfoRequest$json,
  '.orchestrator.v1.GetBitcoinNetworkInfoResponse': GetBitcoinNetworkInfoResponse$json,
  '.orchestrator.v1.WatchBitcoinConfigRequest': WatchBitcoinConfigRequest$json,
  '.orchestrator.v1.WatchBitcoinConfigResponse': WatchBitcoinConfigResponse$json,
  '.orchestrator.v1.NetworkOption': NetworkOption$json,
  '.orchestrator.v1.PrepareNetworkChangeRequest': PrepareNetworkChangeRequest$json,
  '.orchestrator.v1.NetworkChangePlan': NetworkChangePlan$json,
  '.orchestrator.v1.ListNetworksRequest': ListNetworksRequest$json,
  '.orchestrator.v1.ListNetworksResponse': ListNetworksResponse$json,
  '.orchestrator.v1.TakeNewNetworksRequest': TakeNewNetworksRequest$json,
  '.orchestrator.v1.TakeNewNetworksResponse': TakeNewNetworksResponse$json,
  '.orchestrator.v1.SetBitcoinConfigNetworkRequest': SetBitcoinConfigNetworkRequest$json,
  '.orchestrator.v1.SetBitcoinConfigNetworkResponse': SetBitcoinConfigNetworkResponse$json,
  '.orchestrator.v1.SetBitcoinConfigDataDirRequest': SetBitcoinConfigDataDirRequest$json,
  '.orchestrator.v1.SetBitcoinConfigDataDirResponse': SetBitcoinConfigDataDirResponse$json,
  '.orchestrator.v1.GetBitcoinDataDirRequest': GetBitcoinDataDirRequest$json,
  '.orchestrator.v1.GetBitcoinDataDirResponse': GetBitcoinDataDirResponse$json,
  '.orchestrator.v1.WriteBitcoinConfigRequest': WriteBitcoinConfigRequest$json,
  '.orchestrator.v1.WriteBitcoinConfigResponse': WriteBitcoinConfigResponse$json,
};

/// Descriptor for `BitcoinConfService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List bitcoinConfServiceDescriptor =
    $convert.base64Decode('ChJCaXRjb2luQ29uZlNlcnZpY2USZwoQR2V0Qml0Y29pbkNvbmZpZxIoLm9yY2hlc3RyYXRvci'
        '52MS5HZXRCaXRjb2luQ29uZmlnUmVxdWVzdBopLm9yY2hlc3RyYXRvci52MS5HZXRCaXRjb2lu'
        'Q29uZmlnUmVzcG9uc2USdgoVR2V0Qml0Y29pbk5ldHdvcmtJbmZvEi0ub3JjaGVzdHJhdG9yLn'
        'YxLkdldEJpdGNvaW5OZXR3b3JrSW5mb1JlcXVlc3QaLi5vcmNoZXN0cmF0b3IudjEuR2V0Qml0'
        'Y29pbk5ldHdvcmtJbmZvUmVzcG9uc2USbwoSV2F0Y2hCaXRjb2luQ29uZmlnEioub3JjaGVzdH'
        'JhdG9yLnYxLldhdGNoQml0Y29pbkNvbmZpZ1JlcXVlc3QaKy5vcmNoZXN0cmF0b3IudjEuV2F0'
        'Y2hCaXRjb2luQ29uZmlnUmVzcG9uc2UwARJoChRQcmVwYXJlTmV0d29ya0NoYW5nZRIsLm9yY2'
        'hlc3RyYXRvci52MS5QcmVwYXJlTmV0d29ya0NoYW5nZVJlcXVlc3QaIi5vcmNoZXN0cmF0b3Iu'
        'djEuTmV0d29ya0NoYW5nZVBsYW4SWwoMTGlzdE5ldHdvcmtzEiQub3JjaGVzdHJhdG9yLnYxLk'
        'xpc3ROZXR3b3Jrc1JlcXVlc3QaJS5vcmNoZXN0cmF0b3IudjEuTGlzdE5ldHdvcmtzUmVzcG9u'
        'c2USZAoPVGFrZU5ld05ldHdvcmtzEicub3JjaGVzdHJhdG9yLnYxLlRha2VOZXdOZXR3b3Jrc1'
        'JlcXVlc3QaKC5vcmNoZXN0cmF0b3IudjEuVGFrZU5ld05ldHdvcmtzUmVzcG9uc2USfAoXU2V0'
        'Qml0Y29pbkNvbmZpZ05ldHdvcmsSLy5vcmNoZXN0cmF0b3IudjEuU2V0Qml0Y29pbkNvbmZpZ0'
        '5ldHdvcmtSZXF1ZXN0GjAub3JjaGVzdHJhdG9yLnYxLlNldEJpdGNvaW5Db25maWdOZXR3b3Jr'
        'UmVzcG9uc2USfAoXU2V0Qml0Y29pbkNvbmZpZ0RhdGFEaXISLy5vcmNoZXN0cmF0b3IudjEuU2'
        'V0Qml0Y29pbkNvbmZpZ0RhdGFEaXJSZXF1ZXN0GjAub3JjaGVzdHJhdG9yLnYxLlNldEJpdGNv'
        'aW5Db25maWdEYXRhRGlyUmVzcG9uc2USagoRR2V0Qml0Y29pbkRhdGFEaXISKS5vcmNoZXN0cm'
        'F0b3IudjEuR2V0Qml0Y29pbkRhdGFEaXJSZXF1ZXN0Gioub3JjaGVzdHJhdG9yLnYxLkdldEJp'
        'dGNvaW5EYXRhRGlyUmVzcG9uc2USbQoSV3JpdGVCaXRjb2luQ29uZmlnEioub3JjaGVzdHJhdG'
        '9yLnYxLldyaXRlQml0Y29pbkNvbmZpZ1JlcXVlc3QaKy5vcmNoZXN0cmF0b3IudjEuV3JpdGVC'
        'aXRjb2luQ29uZmlnUmVzcG9uc2U=');
