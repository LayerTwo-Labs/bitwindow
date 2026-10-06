//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/bip360.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

import '../../../google/protobuf/wrappers.pbjson.dart' as $0;
import '../../common/v1/common.pbjson.dart' as $1;

@$core.Deprecated('Use p2qhSchemeDescriptor instead')
const P2qhScheme$json = {
  '1': 'P2qhScheme',
  '2': [
    {'1': 'P2QH_SCHEME_UNSPECIFIED', '2': 0},
    {'1': 'P2QH_SCHEME_SCHNORR', '2': 1},
    {'1': 'P2QH_SCHEME_MLDSA', '2': 2},
    {'1': 'P2QH_SCHEME_SLH', '2': 3},
    {'1': 'P2QH_SCHEME_HYBRID_EC_SLH', '2': 4},
  ],
};

/// Descriptor for `P2qhScheme`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List p2qhSchemeDescriptor = $convert.base64Decode(
    'CgpQMnFoU2NoZW1lEhsKF1AyUUhfU0NIRU1FX1VOU1BFQ0lGSUVEEAASFwoTUDJRSF9TQ0hFTU'
    'VfU0NITk9SUhABEhUKEVAyUUhfU0NIRU1FX01MRFNBEAISEwoPUDJRSF9TQ0hFTUVfU0xIEAMS'
    'HQoZUDJRSF9TQ0hFTUVfSFlCUklEX0VDX1NMSBAE');

@$core.Deprecated('Use setP2qhRootRequestDescriptor instead')
const SetP2qhRootRequest$json = {
  '1': 'SetP2qhRootRequest',
  '2': [
    {'1': 'root_secret', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.Hex', '10': 'rootSecret'},
  ],
};

/// Descriptor for `SetP2qhRootRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setP2qhRootRequestDescriptor = $convert.base64Decode(
    'ChJTZXRQMnFoUm9vdFJlcXVlc3QSNAoLcm9vdF9zZWNyZXQYASABKAsyEy5jdXNmLmNvbW1vbi'
    '52MS5IZXhSCnJvb3RTZWNyZXQ=');

@$core.Deprecated('Use setP2qhRootResponseDescriptor instead')
const SetP2qhRootResponse$json = {
  '1': 'SetP2qhRootResponse',
  '2': [
    {'1': 'recovered_outputs', '3': 1, '4': 1, '5': 13, '10': 'recoveredOutputs'},
  ],
};

/// Descriptor for `SetP2qhRootResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setP2qhRootResponseDescriptor = $convert.base64Decode(
    'ChNTZXRQMnFoUm9vdFJlc3BvbnNlEisKEXJlY292ZXJlZF9vdXRwdXRzGAEgASgNUhByZWNvdm'
    'VyZWRPdXRwdXRz');

@$core.Deprecated('Use rescanP2qhRequestDescriptor instead')
const RescanP2qhRequest$json = {
  '1': 'RescanP2qhRequest',
  '2': [
    {'1': 'gap', '3': 1, '4': 1, '5': 13, '10': 'gap'},
  ],
};

/// Descriptor for `RescanP2qhRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List rescanP2qhRequestDescriptor = $convert.base64Decode(
    'ChFSZXNjYW5QMnFoUmVxdWVzdBIQCgNnYXAYASABKA1SA2dhcA==');

@$core.Deprecated('Use rescanP2qhResponseDescriptor instead')
const RescanP2qhResponse$json = {
  '1': 'RescanP2qhResponse',
  '2': [
    {'1': 'recovered_outputs', '3': 1, '4': 1, '5': 13, '10': 'recoveredOutputs'},
  ],
};

/// Descriptor for `RescanP2qhResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List rescanP2qhResponseDescriptor = $convert.base64Decode(
    'ChJSZXNjYW5QMnFoUmVzcG9uc2USKwoRcmVjb3ZlcmVkX291dHB1dHMYASABKA1SEHJlY292ZX'
    'JlZE91dHB1dHM=');

@$core.Deprecated('Use getP2qhStatusRequestDescriptor instead')
const GetP2qhStatusRequest$json = {
  '1': 'GetP2qhStatusRequest',
};

/// Descriptor for `GetP2qhStatusRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getP2qhStatusRequestDescriptor = $convert.base64Decode(
    'ChRHZXRQMnFoU3RhdHVzUmVxdWVzdA==');

@$core.Deprecated('Use getP2qhStatusResponseDescriptor instead')
const GetP2qhStatusResponse$json = {
  '1': 'GetP2qhStatusResponse',
  '2': [
    {'1': 'root_installed', '3': 1, '4': 1, '5': 8, '10': 'rootInstalled'},
    {'1': 'recovering', '3': 2, '4': 1, '5': 8, '10': 'recovering'},
    {'1': 'recovered_outputs', '3': 3, '4': 1, '5': 13, '10': 'recoveredOutputs'},
    {'1': 'pending_spends', '3': 4, '4': 1, '5': 13, '10': 'pendingSpends'},
  ],
};

/// Descriptor for `GetP2qhStatusResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getP2qhStatusResponseDescriptor = $convert.base64Decode(
    'ChVHZXRQMnFoU3RhdHVzUmVzcG9uc2USJQoOcm9vdF9pbnN0YWxsZWQYASABKAhSDXJvb3RJbn'
    'N0YWxsZWQSHgoKcmVjb3ZlcmluZxgCIAEoCFIKcmVjb3ZlcmluZxIrChFyZWNvdmVyZWRfb3V0'
    'cHV0cxgDIAEoDVIQcmVjb3ZlcmVkT3V0cHV0cxIlCg5wZW5kaW5nX3NwZW5kcxgEIAEoDVINcG'
    'VuZGluZ1NwZW5kcw==');

@$core.Deprecated('Use createP2qhAddressRequestDescriptor instead')
const CreateP2qhAddressRequest$json = {
  '1': 'CreateP2qhAddressRequest',
  '2': [
    {'1': 'scheme', '3': 1, '4': 1, '5': 14, '6': '.cusf.mainchain.v1.P2qhScheme', '10': 'scheme'},
  ],
};

/// Descriptor for `CreateP2qhAddressRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createP2qhAddressRequestDescriptor = $convert.base64Decode(
    'ChhDcmVhdGVQMnFoQWRkcmVzc1JlcXVlc3QSNQoGc2NoZW1lGAEgASgOMh0uY3VzZi5tYWluY2'
    'hhaW4udjEuUDJxaFNjaGVtZVIGc2NoZW1l');

@$core.Deprecated('Use createP2qhAddressResponseDescriptor instead')
const CreateP2qhAddressResponse$json = {
  '1': 'CreateP2qhAddressResponse',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
    {'1': 'script_pubkey', '3': 2, '4': 1, '5': 11, '6': '.cusf.common.v1.ConsensusHex', '10': 'scriptPubkey'},
    {'1': 'scheme', '3': 3, '4': 1, '5': 14, '6': '.cusf.mainchain.v1.P2qhScheme', '10': 'scheme'},
    {'1': 'index', '3': 4, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'index'},
  ],
};

/// Descriptor for `CreateP2qhAddressResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createP2qhAddressResponseDescriptor = $convert.base64Decode(
    'ChlDcmVhdGVQMnFoQWRkcmVzc1Jlc3BvbnNlEhgKB2FkZHJlc3MYASABKAlSB2FkZHJlc3MSQQ'
    'oNc2NyaXB0X3B1YmtleRgCIAEoCzIcLmN1c2YuY29tbW9uLnYxLkNvbnNlbnN1c0hleFIMc2Ny'
    'aXB0UHVia2V5EjUKBnNjaGVtZRgDIAEoDjIdLmN1c2YubWFpbmNoYWluLnYxLlAycWhTY2hlbW'
    'VSBnNjaGVtZRIyCgVpbmRleBgEIAEoCzIcLmdvb2dsZS5wcm90b2J1Zi5VSW50MzJWYWx1ZVIF'
    'aW5kZXg=');

@$core.Deprecated('Use listP2qhOutputsRequestDescriptor instead')
const ListP2qhOutputsRequest$json = {
  '1': 'ListP2qhOutputsRequest',
};

/// Descriptor for `ListP2qhOutputsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listP2qhOutputsRequestDescriptor = $convert.base64Decode(
    'ChZMaXN0UDJxaE91dHB1dHNSZXF1ZXN0');

@$core.Deprecated('Use listP2qhOutputsResponseDescriptor instead')
const ListP2qhOutputsResponse$json = {
  '1': 'ListP2qhOutputsResponse',
  '2': [
    {'1': 'outputs', '3': 1, '4': 3, '5': 11, '6': '.cusf.mainchain.v1.ListP2qhOutputsResponse.Output', '10': 'outputs'},
  ],
  '3': [ListP2qhOutputsResponse_Output$json],
};

@$core.Deprecated('Use listP2qhOutputsResponseDescriptor instead')
const ListP2qhOutputsResponse_Output$json = {
  '1': 'Output',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'vout', '3': 2, '4': 1, '5': 13, '10': 'vout'},
    {'1': 'value_sats', '3': 3, '4': 1, '5': 4, '10': 'valueSats'},
    {'1': 'script_pubkey', '3': 4, '4': 1, '5': 11, '6': '.cusf.common.v1.ConsensusHex', '10': 'scriptPubkey'},
    {'1': 'is_mine', '3': 5, '4': 1, '5': 8, '10': 'isMine'},
    {'1': 'scheme', '3': 6, '4': 1, '5': 14, '6': '.cusf.mainchain.v1.P2qhScheme', '10': 'scheme'},
    {'1': 'index', '3': 7, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'index'},
    {'1': 'address', '3': 8, '4': 1, '5': 9, '10': 'address'},
    {'1': 'pending_spend_txid', '3': 9, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'pendingSpendTxid'},
  ],
};

/// Descriptor for `ListP2qhOutputsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listP2qhOutputsResponseDescriptor = $convert.base64Decode(
    'ChdMaXN0UDJxaE91dHB1dHNSZXNwb25zZRJLCgdvdXRwdXRzGAEgAygLMjEuY3VzZi5tYWluY2'
    'hhaW4udjEuTGlzdFAycWhPdXRwdXRzUmVzcG9uc2UuT3V0cHV0UgdvdXRwdXRzGpYDCgZPdXRw'
    'dXQSLgoEdHhpZBgBIAEoCzIaLmN1c2YuY29tbW9uLnYxLlJldmVyc2VIZXhSBHR4aWQSEgoEdm'
    '91dBgCIAEoDVIEdm91dBIdCgp2YWx1ZV9zYXRzGAMgASgEUgl2YWx1ZVNhdHMSQQoNc2NyaXB0'
    'X3B1YmtleRgEIAEoCzIcLmN1c2YuY29tbW9uLnYxLkNvbnNlbnN1c0hleFIMc2NyaXB0UHVia2'
    'V5EhcKB2lzX21pbmUYBSABKAhSBmlzTWluZRI1CgZzY2hlbWUYBiABKA4yHS5jdXNmLm1haW5j'
    'aGFpbi52MS5QMnFoU2NoZW1lUgZzY2hlbWUSMgoFaW5kZXgYByABKAsyHC5nb29nbGUucHJvdG'
    '9idWYuVUludDMyVmFsdWVSBWluZGV4EhgKB2FkZHJlc3MYCCABKAlSB2FkZHJlc3MSSAoScGVu'
    'ZGluZ19zcGVuZF90eGlkGAkgASgLMhouY3VzZi5jb21tb24udjEuUmV2ZXJzZUhleFIQcGVuZG'
    'luZ1NwZW5kVHhpZA==');

@$core.Deprecated('Use spendP2qhRequestDescriptor instead')
const SpendP2qhRequest$json = {
  '1': 'SpendP2qhRequest',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'vout', '3': 2, '4': 1, '5': 13, '10': 'vout'},
    {'1': 'destination', '3': 3, '4': 1, '5': 9, '10': 'destination'},
    {'1': 'amount_sats', '3': 4, '4': 1, '5': 4, '10': 'amountSats'},
    {'1': 'fee_sats', '3': 5, '4': 1, '5': 11, '6': '.google.protobuf.UInt64Value', '10': 'feeSats'},
  ],
};

/// Descriptor for `SpendP2qhRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List spendP2qhRequestDescriptor = $convert.base64Decode(
    'ChBTcGVuZFAycWhSZXF1ZXN0Ei4KBHR4aWQYASABKAsyGi5jdXNmLmNvbW1vbi52MS5SZXZlcn'
    'NlSGV4UgR0eGlkEhIKBHZvdXQYAiABKA1SBHZvdXQSIAoLZGVzdGluYXRpb24YAyABKAlSC2Rl'
    'c3RpbmF0aW9uEh8KC2Ftb3VudF9zYXRzGAQgASgEUgphbW91bnRTYXRzEjcKCGZlZV9zYXRzGA'
    'UgASgLMhwuZ29vZ2xlLnByb3RvYnVmLlVJbnQ2NFZhbHVlUgdmZWVTYXRz');

@$core.Deprecated('Use spendP2qhResponseDescriptor instead')
const SpendP2qhResponse$json = {
  '1': 'SpendP2qhResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'change_address', '3': 2, '4': 1, '5': 9, '10': 'changeAddress'},
    {'1': 'change_sats', '3': 3, '4': 1, '5': 4, '10': 'changeSats'},
  ],
};

/// Descriptor for `SpendP2qhResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List spendP2qhResponseDescriptor = $convert.base64Decode(
    'ChFTcGVuZFAycWhSZXNwb25zZRIuCgR0eGlkGAEgASgLMhouY3VzZi5jb21tb24udjEuUmV2ZX'
    'JzZUhleFIEdHhpZBIlCg5jaGFuZ2VfYWRkcmVzcxgCIAEoCVINY2hhbmdlQWRkcmVzcxIfCgtj'
    'aGFuZ2Vfc2F0cxgDIAEoBFIKY2hhbmdlU2F0cw==');

@$core.Deprecated('Use vaultConfigDescriptor instead')
const VaultConfig$json = {
  '1': 'VaultConfig',
  '2': [
    {'1': 'trigger_pubkey', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.Hex', '10': 'triggerPubkey'},
    {'1': 'recovery_key', '3': 2, '4': 1, '5': 9, '10': 'recoveryKey'},
    {'1': 'recovery_address', '3': 3, '4': 1, '5': 9, '10': 'recoveryAddress'},
    {'1': 'spend_delay_blocks', '3': 4, '4': 1, '5': 13, '10': 'spendDelayBlocks'},
    {'1': 'vault_address', '3': 5, '4': 1, '5': 9, '10': 'vaultAddress'},
  ],
};

/// Descriptor for `VaultConfig`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List vaultConfigDescriptor = $convert.base64Decode(
    'CgtWYXVsdENvbmZpZxI6Cg50cmlnZ2VyX3B1YmtleRgBIAEoCzITLmN1c2YuY29tbW9uLnYxLk'
    'hleFINdHJpZ2dlclB1YmtleRIhCgxyZWNvdmVyeV9rZXkYAiABKAlSC3JlY292ZXJ5S2V5EikK'
    'EHJlY292ZXJ5X2FkZHJlc3MYAyABKAlSD3JlY292ZXJ5QWRkcmVzcxIsChJzcGVuZF9kZWxheV'
    '9ibG9ja3MYBCABKA1SEHNwZW5kRGVsYXlCbG9ja3MSIwoNdmF1bHRfYWRkcmVzcxgFIAEoCVIM'
    'dmF1bHRBZGRyZXNz');

@$core.Deprecated('Use vaultOutputDescriptor instead')
const VaultOutput$json = {
  '1': 'VaultOutput',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'vout', '3': 2, '4': 1, '5': 13, '10': 'vout'},
    {'1': 'value_sats', '3': 3, '4': 1, '5': 4, '10': 'valueSats'},
    {'1': 'state', '3': 4, '4': 1, '5': 14, '6': '.cusf.mainchain.v1.VaultOutput.State', '10': 'state'},
    {'1': 'confirmed_height', '3': 5, '4': 1, '5': 13, '10': 'confirmedHeight'},
    {'1': 'unlock_height', '3': 6, '4': 1, '5': 13, '10': 'unlockHeight'},
    {'1': 'target_address', '3': 7, '4': 1, '5': 9, '10': 'targetAddress'},
    {'1': 'target_sats', '3': 8, '4': 1, '5': 4, '10': 'targetSats'},
  ],
  '4': [VaultOutput_State$json],
};

@$core.Deprecated('Use vaultOutputDescriptor instead')
const VaultOutput_State$json = {
  '1': 'State',
  '2': [
    {'1': 'STATE_UNSPECIFIED', '2': 0},
    {'1': 'STATE_VAULTED', '2': 1},
    {'1': 'STATE_UNVAULTING', '2': 2},
    {'1': 'STATE_UNVAULT_READY', '2': 3},
  ],
};

/// Descriptor for `VaultOutput`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List vaultOutputDescriptor = $convert.base64Decode(
    'CgtWYXVsdE91dHB1dBIuCgR0eGlkGAEgASgLMhouY3VzZi5jb21tb24udjEuUmV2ZXJzZUhleF'
    'IEdHhpZBISCgR2b3V0GAIgASgNUgR2b3V0Eh0KCnZhbHVlX3NhdHMYAyABKARSCXZhbHVlU2F0'
    'cxI6CgVzdGF0ZRgEIAEoDjIkLmN1c2YubWFpbmNoYWluLnYxLlZhdWx0T3V0cHV0LlN0YXRlUg'
    'VzdGF0ZRIpChBjb25maXJtZWRfaGVpZ2h0GAUgASgNUg9jb25maXJtZWRIZWlnaHQSIwoNdW5s'
    'b2NrX2hlaWdodBgGIAEoDVIMdW5sb2NrSGVpZ2h0EiUKDnRhcmdldF9hZGRyZXNzGAcgASgJUg'
    '10YXJnZXRBZGRyZXNzEh8KC3RhcmdldF9zYXRzGAggASgEUgp0YXJnZXRTYXRzImAKBVN0YXRl'
    'EhUKEVNUQVRFX1VOU1BFQ0lGSUVEEAASEQoNU1RBVEVfVkFVTFRFRBABEhQKEFNUQVRFX1VOVk'
    'FVTFRJTkcQAhIXChNTVEFURV9VTlZBVUxUX1JFQURZEAM=');

@$core.Deprecated('Use getVaultInfoRequestDescriptor instead')
const GetVaultInfoRequest$json = {
  '1': 'GetVaultInfoRequest',
};

/// Descriptor for `GetVaultInfoRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getVaultInfoRequestDescriptor = $convert.base64Decode(
    'ChNHZXRWYXVsdEluZm9SZXF1ZXN0');

@$core.Deprecated('Use getVaultInfoResponseDescriptor instead')
const GetVaultInfoResponse$json = {
  '1': 'GetVaultInfoResponse',
  '2': [
    {'1': 'config', '3': 1, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.VaultConfig', '10': 'config'},
    {'1': 'vaulted_sats', '3': 2, '4': 1, '5': 4, '10': 'vaultedSats'},
    {'1': 'unvaulting_sats', '3': 3, '4': 1, '5': 4, '10': 'unvaultingSats'},
    {'1': 'outputs', '3': 4, '4': 3, '5': 11, '6': '.cusf.mainchain.v1.VaultOutput', '10': 'outputs'},
    {'1': 'tip_height', '3': 5, '4': 1, '5': 13, '10': 'tipHeight'},
  ],
};

/// Descriptor for `GetVaultInfoResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getVaultInfoResponseDescriptor = $convert.base64Decode(
    'ChRHZXRWYXVsdEluZm9SZXNwb25zZRI2CgZjb25maWcYASABKAsyHi5jdXNmLm1haW5jaGFpbi'
    '52MS5WYXVsdENvbmZpZ1IGY29uZmlnEiEKDHZhdWx0ZWRfc2F0cxgCIAEoBFILdmF1bHRlZFNh'
    'dHMSJwoPdW52YXVsdGluZ19zYXRzGAMgASgEUg51bnZhdWx0aW5nU2F0cxI4CgdvdXRwdXRzGA'
    'QgAygLMh4uY3VzZi5tYWluY2hhaW4udjEuVmF1bHRPdXRwdXRSB291dHB1dHMSHQoKdGlwX2hl'
    'aWdodBgFIAEoDVIJdGlwSGVpZ2h0');

@$core.Deprecated('Use configureVaultRequestDescriptor instead')
const ConfigureVaultRequest$json = {
  '1': 'ConfigureVaultRequest',
  '2': [
    {'1': 'recovery_key', '3': 1, '4': 1, '5': 9, '10': 'recoveryKey'},
    {'1': 'spend_delay_blocks', '3': 2, '4': 1, '5': 13, '10': 'spendDelayBlocks'},
    {'1': 'probe', '3': 3, '4': 1, '5': 8, '10': 'probe'},
  ],
};

/// Descriptor for `ConfigureVaultRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List configureVaultRequestDescriptor = $convert.base64Decode(
    'ChVDb25maWd1cmVWYXVsdFJlcXVlc3QSIQoMcmVjb3Zlcnlfa2V5GAEgASgJUgtyZWNvdmVyeU'
    'tleRIsChJzcGVuZF9kZWxheV9ibG9ja3MYAiABKA1SEHNwZW5kRGVsYXlCbG9ja3MSFAoFcHJv'
    'YmUYAyABKAhSBXByb2Jl');

@$core.Deprecated('Use configureVaultResponseDescriptor instead')
const ConfigureVaultResponse$json = {
  '1': 'ConfigureVaultResponse',
  '2': [
    {'1': 'config', '3': 1, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.VaultConfig', '10': 'config'},
    {'1': 'discovered_outputs', '3': 2, '4': 1, '5': 13, '10': 'discoveredOutputs'},
  ],
};

/// Descriptor for `ConfigureVaultResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List configureVaultResponseDescriptor = $convert.base64Decode(
    'ChZDb25maWd1cmVWYXVsdFJlc3BvbnNlEjYKBmNvbmZpZxgBIAEoCzIeLmN1c2YubWFpbmNoYW'
    'luLnYxLlZhdWx0Q29uZmlnUgZjb25maWcSLQoSZGlzY292ZXJlZF9vdXRwdXRzGAIgASgNUhFk'
    'aXNjb3ZlcmVkT3V0cHV0cw==');

@$core.Deprecated('Use triggerUnvaultRequestDescriptor instead')
const TriggerUnvaultRequest$json = {
  '1': 'TriggerUnvaultRequest',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'vout', '3': 2, '4': 1, '5': 13, '10': 'vout'},
    {'1': 'destination', '3': 3, '4': 1, '5': 9, '10': 'destination'},
    {'1': 'amount_sats', '3': 4, '4': 1, '5': 4, '10': 'amountSats'},
    {'1': 'withdrawal_fee_sats', '3': 5, '4': 1, '5': 11, '6': '.google.protobuf.UInt64Value', '10': 'withdrawalFeeSats'},
  ],
};

/// Descriptor for `TriggerUnvaultRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List triggerUnvaultRequestDescriptor = $convert.base64Decode(
    'ChVUcmlnZ2VyVW52YXVsdFJlcXVlc3QSLgoEdHhpZBgBIAEoCzIaLmN1c2YuY29tbW9uLnYxLl'
    'JldmVyc2VIZXhSBHR4aWQSEgoEdm91dBgCIAEoDVIEdm91dBIgCgtkZXN0aW5hdGlvbhgDIAEo'
    'CVILZGVzdGluYXRpb24SHwoLYW1vdW50X3NhdHMYBCABKARSCmFtb3VudFNhdHMSTAoTd2l0aG'
    'RyYXdhbF9mZWVfc2F0cxgFIAEoCzIcLmdvb2dsZS5wcm90b2J1Zi5VSW50NjRWYWx1ZVIRd2l0'
    'aGRyYXdhbEZlZVNhdHM=');

@$core.Deprecated('Use triggerUnvaultResponseDescriptor instead')
const TriggerUnvaultResponse$json = {
  '1': 'TriggerUnvaultResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'trigger_vout', '3': 2, '4': 1, '5': 13, '10': 'triggerVout'},
  ],
};

/// Descriptor for `TriggerUnvaultResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List triggerUnvaultResponseDescriptor = $convert.base64Decode(
    'ChZUcmlnZ2VyVW52YXVsdFJlc3BvbnNlEi4KBHR4aWQYASABKAsyGi5jdXNmLmNvbW1vbi52MS'
    '5SZXZlcnNlSGV4UgR0eGlkEiEKDHRyaWdnZXJfdm91dBgCIAEoDVILdHJpZ2dlclZvdXQ=');

@$core.Deprecated('Use completeUnvaultRequestDescriptor instead')
const CompleteUnvaultRequest$json = {
  '1': 'CompleteUnvaultRequest',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'vout', '3': 2, '4': 1, '5': 13, '10': 'vout'},
  ],
};

/// Descriptor for `CompleteUnvaultRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List completeUnvaultRequestDescriptor = $convert.base64Decode(
    'ChZDb21wbGV0ZVVudmF1bHRSZXF1ZXN0Ei4KBHR4aWQYASABKAsyGi5jdXNmLmNvbW1vbi52MS'
    '5SZXZlcnNlSGV4UgR0eGlkEhIKBHZvdXQYAiABKA1SBHZvdXQ=');

@$core.Deprecated('Use completeUnvaultResponseDescriptor instead')
const CompleteUnvaultResponse$json = {
  '1': 'CompleteUnvaultResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
  ],
};

/// Descriptor for `CompleteUnvaultResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List completeUnvaultResponseDescriptor = $convert.base64Decode(
    'ChdDb21wbGV0ZVVudmF1bHRSZXNwb25zZRIuCgR0eGlkGAEgASgLMhouY3VzZi5jb21tb24udj'
    'EuUmV2ZXJzZUhleFIEdHhpZA==');

@$core.Deprecated('Use recoverVaultRequestDescriptor instead')
const RecoverVaultRequest$json = {
  '1': 'RecoverVaultRequest',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'vout', '3': 2, '4': 1, '5': 13, '10': 'vout'},
  ],
};

/// Descriptor for `RecoverVaultRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List recoverVaultRequestDescriptor = $convert.base64Decode(
    'ChNSZWNvdmVyVmF1bHRSZXF1ZXN0Ei4KBHR4aWQYASABKAsyGi5jdXNmLmNvbW1vbi52MS5SZX'
    'ZlcnNlSGV4UgR0eGlkEhIKBHZvdXQYAiABKA1SBHZvdXQ=');

@$core.Deprecated('Use recoverVaultResponseDescriptor instead')
const RecoverVaultResponse$json = {
  '1': 'RecoverVaultResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
  ],
};

/// Descriptor for `RecoverVaultResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List recoverVaultResponseDescriptor = $convert.base64Decode(
    'ChRSZWNvdmVyVmF1bHRSZXNwb25zZRIuCgR0eGlkGAEgASgLMhouY3VzZi5jb21tb24udjEuUm'
    'V2ZXJzZUhleFIEdHhpZA==');

const $core.Map<$core.String, $core.dynamic> Bip360ServiceBase$json = {
  '1': 'Bip360Service',
  '2': [
    {'1': 'SetP2qhRoot', '2': '.cusf.mainchain.v1.SetP2qhRootRequest', '3': '.cusf.mainchain.v1.SetP2qhRootResponse'},
    {'1': 'RescanP2qh', '2': '.cusf.mainchain.v1.RescanP2qhRequest', '3': '.cusf.mainchain.v1.RescanP2qhResponse'},
    {
      '1': 'GetP2qhStatus',
      '2': '.cusf.mainchain.v1.GetP2qhStatusRequest',
      '3': '.cusf.mainchain.v1.GetP2qhStatusResponse',
      '4': {'34': 1},
    },
    {'1': 'CreateP2qhAddress', '2': '.cusf.mainchain.v1.CreateP2qhAddressRequest', '3': '.cusf.mainchain.v1.CreateP2qhAddressResponse'},
    {
      '1': 'ListP2qhOutputs',
      '2': '.cusf.mainchain.v1.ListP2qhOutputsRequest',
      '3': '.cusf.mainchain.v1.ListP2qhOutputsResponse',
      '4': {'34': 1},
    },
    {'1': 'SpendP2qh', '2': '.cusf.mainchain.v1.SpendP2qhRequest', '3': '.cusf.mainchain.v1.SpendP2qhResponse'},
    {
      '1': 'GetVaultInfo',
      '2': '.cusf.mainchain.v1.GetVaultInfoRequest',
      '3': '.cusf.mainchain.v1.GetVaultInfoResponse',
      '4': {'34': 1},
    },
    {'1': 'ConfigureVault', '2': '.cusf.mainchain.v1.ConfigureVaultRequest', '3': '.cusf.mainchain.v1.ConfigureVaultResponse'},
    {'1': 'TriggerUnvault', '2': '.cusf.mainchain.v1.TriggerUnvaultRequest', '3': '.cusf.mainchain.v1.TriggerUnvaultResponse'},
    {'1': 'CompleteUnvault', '2': '.cusf.mainchain.v1.CompleteUnvaultRequest', '3': '.cusf.mainchain.v1.CompleteUnvaultResponse'},
    {'1': 'RecoverVault', '2': '.cusf.mainchain.v1.RecoverVaultRequest', '3': '.cusf.mainchain.v1.RecoverVaultResponse'},
  ],
};

@$core.Deprecated('Use bip360ServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> Bip360ServiceBase$messageJson = {
  '.cusf.mainchain.v1.SetP2qhRootRequest': SetP2qhRootRequest$json,
  '.cusf.common.v1.Hex': $1.Hex$json,
  '.google.protobuf.StringValue': $0.StringValue$json,
  '.cusf.mainchain.v1.SetP2qhRootResponse': SetP2qhRootResponse$json,
  '.cusf.mainchain.v1.RescanP2qhRequest': RescanP2qhRequest$json,
  '.cusf.mainchain.v1.RescanP2qhResponse': RescanP2qhResponse$json,
  '.cusf.mainchain.v1.GetP2qhStatusRequest': GetP2qhStatusRequest$json,
  '.cusf.mainchain.v1.GetP2qhStatusResponse': GetP2qhStatusResponse$json,
  '.cusf.mainchain.v1.CreateP2qhAddressRequest': CreateP2qhAddressRequest$json,
  '.cusf.mainchain.v1.CreateP2qhAddressResponse': CreateP2qhAddressResponse$json,
  '.cusf.common.v1.ConsensusHex': $1.ConsensusHex$json,
  '.google.protobuf.UInt32Value': $0.UInt32Value$json,
  '.cusf.mainchain.v1.ListP2qhOutputsRequest': ListP2qhOutputsRequest$json,
  '.cusf.mainchain.v1.ListP2qhOutputsResponse': ListP2qhOutputsResponse$json,
  '.cusf.mainchain.v1.ListP2qhOutputsResponse.Output': ListP2qhOutputsResponse_Output$json,
  '.cusf.common.v1.ReverseHex': $1.ReverseHex$json,
  '.cusf.mainchain.v1.SpendP2qhRequest': SpendP2qhRequest$json,
  '.google.protobuf.UInt64Value': $0.UInt64Value$json,
  '.cusf.mainchain.v1.SpendP2qhResponse': SpendP2qhResponse$json,
  '.cusf.mainchain.v1.GetVaultInfoRequest': GetVaultInfoRequest$json,
  '.cusf.mainchain.v1.GetVaultInfoResponse': GetVaultInfoResponse$json,
  '.cusf.mainchain.v1.VaultConfig': VaultConfig$json,
  '.cusf.mainchain.v1.VaultOutput': VaultOutput$json,
  '.cusf.mainchain.v1.ConfigureVaultRequest': ConfigureVaultRequest$json,
  '.cusf.mainchain.v1.ConfigureVaultResponse': ConfigureVaultResponse$json,
  '.cusf.mainchain.v1.TriggerUnvaultRequest': TriggerUnvaultRequest$json,
  '.cusf.mainchain.v1.TriggerUnvaultResponse': TriggerUnvaultResponse$json,
  '.cusf.mainchain.v1.CompleteUnvaultRequest': CompleteUnvaultRequest$json,
  '.cusf.mainchain.v1.CompleteUnvaultResponse': CompleteUnvaultResponse$json,
  '.cusf.mainchain.v1.RecoverVaultRequest': RecoverVaultRequest$json,
  '.cusf.mainchain.v1.RecoverVaultResponse': RecoverVaultResponse$json,
};

/// Descriptor for `Bip360Service`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List bip360ServiceDescriptor = $convert.base64Decode(
    'Cg1CaXAzNjBTZXJ2aWNlElwKC1NldFAycWhSb290EiUuY3VzZi5tYWluY2hhaW4udjEuU2V0UD'
    'JxaFJvb3RSZXF1ZXN0GiYuY3VzZi5tYWluY2hhaW4udjEuU2V0UDJxaFJvb3RSZXNwb25zZRJZ'
    'CgpSZXNjYW5QMnFoEiQuY3VzZi5tYWluY2hhaW4udjEuUmVzY2FuUDJxaFJlcXVlc3QaJS5jdX'
    'NmLm1haW5jaGFpbi52MS5SZXNjYW5QMnFoUmVzcG9uc2USZwoNR2V0UDJxaFN0YXR1cxInLmN1'
    'c2YubWFpbmNoYWluLnYxLkdldFAycWhTdGF0dXNSZXF1ZXN0GiguY3VzZi5tYWluY2hhaW4udj'
    'EuR2V0UDJxaFN0YXR1c1Jlc3BvbnNlIgOQAgESbgoRQ3JlYXRlUDJxaEFkZHJlc3MSKy5jdXNm'
    'Lm1haW5jaGFpbi52MS5DcmVhdGVQMnFoQWRkcmVzc1JlcXVlc3QaLC5jdXNmLm1haW5jaGFpbi'
    '52MS5DcmVhdGVQMnFoQWRkcmVzc1Jlc3BvbnNlEm0KD0xpc3RQMnFoT3V0cHV0cxIpLmN1c2Yu'
    'bWFpbmNoYWluLnYxLkxpc3RQMnFoT3V0cHV0c1JlcXVlc3QaKi5jdXNmLm1haW5jaGFpbi52MS'
    '5MaXN0UDJxaE91dHB1dHNSZXNwb25zZSIDkAIBElYKCVNwZW5kUDJxaBIjLmN1c2YubWFpbmNo'
    'YWluLnYxLlNwZW5kUDJxaFJlcXVlc3QaJC5jdXNmLm1haW5jaGFpbi52MS5TcGVuZFAycWhSZX'
    'Nwb25zZRJkCgxHZXRWYXVsdEluZm8SJi5jdXNmLm1haW5jaGFpbi52MS5HZXRWYXVsdEluZm9S'
    'ZXF1ZXN0GicuY3VzZi5tYWluY2hhaW4udjEuR2V0VmF1bHRJbmZvUmVzcG9uc2UiA5ACARJlCg'
    '5Db25maWd1cmVWYXVsdBIoLmN1c2YubWFpbmNoYWluLnYxLkNvbmZpZ3VyZVZhdWx0UmVxdWVz'
    'dBopLmN1c2YubWFpbmNoYWluLnYxLkNvbmZpZ3VyZVZhdWx0UmVzcG9uc2USZQoOVHJpZ2dlcl'
    'VudmF1bHQSKC5jdXNmLm1haW5jaGFpbi52MS5UcmlnZ2VyVW52YXVsdFJlcXVlc3QaKS5jdXNm'
    'Lm1haW5jaGFpbi52MS5UcmlnZ2VyVW52YXVsdFJlc3BvbnNlEmgKD0NvbXBsZXRlVW52YXVsdB'
    'IpLmN1c2YubWFpbmNoYWluLnYxLkNvbXBsZXRlVW52YXVsdFJlcXVlc3QaKi5jdXNmLm1haW5j'
    'aGFpbi52MS5Db21wbGV0ZVVudmF1bHRSZXNwb25zZRJfCgxSZWNvdmVyVmF1bHQSJi5jdXNmLm'
    '1haW5jaGFpbi52MS5SZWNvdmVyVmF1bHRSZXF1ZXN0GicuY3VzZi5tYWluY2hhaW4udjEuUmVj'
    'b3ZlclZhdWx0UmVzcG9uc2U=');

