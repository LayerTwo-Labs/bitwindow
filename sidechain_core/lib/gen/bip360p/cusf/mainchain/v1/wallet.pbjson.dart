//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/wallet.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

import '../../../google/protobuf/timestamp.pbjson.dart' as $6;
import '../../../google/protobuf/wrappers.pbjson.dart' as $0;
import '../../common/v1/common.pbjson.dart' as $1;

@$core.Deprecated('Use walletTransactionDescriptor instead')
const WalletTransaction$json = {
  '1': 'WalletTransaction',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'raw_transaction', '3': 6, '4': 1, '5': 11, '6': '.cusf.common.v1.ConsensusHex', '10': 'rawTransaction'},
    {'1': 'fee_sats', '3': 2, '4': 1, '5': 4, '10': 'feeSats'},
    {'1': 'received_sats', '3': 3, '4': 1, '5': 4, '10': 'receivedSats'},
    {'1': 'sent_sats', '3': 4, '4': 1, '5': 4, '10': 'sentSats'},
    {'1': 'confirmation_info', '3': 5, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.WalletTransaction.Confirmation', '10': 'confirmationInfo'},
  ],
  '3': [WalletTransaction_Confirmation$json],
};

@$core.Deprecated('Use walletTransactionDescriptor instead')
const WalletTransaction_Confirmation$json = {
  '1': 'Confirmation',
  '2': [
    {'1': 'height', '3': 1, '4': 1, '5': 13, '10': 'height'},
    {'1': 'block_hash', '3': 2, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'blockHash'},
    {'1': 'timestamp', '3': 3, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '10': 'timestamp'},
  ],
};

/// Descriptor for `WalletTransaction`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List walletTransactionDescriptor = $convert.base64Decode(
    'ChFXYWxsZXRUcmFuc2FjdGlvbhIuCgR0eGlkGAEgASgLMhouY3VzZi5jb21tb24udjEuUmV2ZX'
    'JzZUhleFIEdHhpZBJFCg9yYXdfdHJhbnNhY3Rpb24YBiABKAsyHC5jdXNmLmNvbW1vbi52MS5D'
    'b25zZW5zdXNIZXhSDnJhd1RyYW5zYWN0aW9uEhkKCGZlZV9zYXRzGAIgASgEUgdmZWVTYXRzEi'
    'MKDXJlY2VpdmVkX3NhdHMYAyABKARSDHJlY2VpdmVkU2F0cxIbCglzZW50X3NhdHMYBCABKARS'
    'CHNlbnRTYXRzEl4KEWNvbmZpcm1hdGlvbl9pbmZvGAUgASgLMjEuY3VzZi5tYWluY2hhaW4udj'
    'EuV2FsbGV0VHJhbnNhY3Rpb24uQ29uZmlybWF0aW9uUhBjb25maXJtYXRpb25JbmZvGpsBCgxD'
    'b25maXJtYXRpb24SFgoGaGVpZ2h0GAEgASgNUgZoZWlnaHQSOQoKYmxvY2tfaGFzaBgCIAEoCz'
    'IaLmN1c2YuY29tbW9uLnYxLlJldmVyc2VIZXhSCWJsb2NrSGFzaBI4Cgl0aW1lc3RhbXAYAyAB'
    'KAsyGi5nb29nbGUucHJvdG9idWYuVGltZXN0YW1wUgl0aW1lc3RhbXA=');

@$core.Deprecated('Use createNewAddressRequestDescriptor instead')
const CreateNewAddressRequest$json = {
  '1': 'CreateNewAddressRequest',
};

/// Descriptor for `CreateNewAddressRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createNewAddressRequestDescriptor = $convert.base64Decode(
    'ChdDcmVhdGVOZXdBZGRyZXNzUmVxdWVzdA==');

@$core.Deprecated('Use createNewAddressResponseDescriptor instead')
const CreateNewAddressResponse$json = {
  '1': 'CreateNewAddressResponse',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
  ],
};

/// Descriptor for `CreateNewAddressResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createNewAddressResponseDescriptor = $convert.base64Decode(
    'ChhDcmVhdGVOZXdBZGRyZXNzUmVzcG9uc2USGAoHYWRkcmVzcxgBIAEoCVIHYWRkcmVzcw==');

@$core.Deprecated('Use createWalletRequestDescriptor instead')
const CreateWalletRequest$json = {
  '1': 'CreateWalletRequest',
  '2': [
    {'1': 'mnemonic_words', '3': 1, '4': 3, '5': 9, '10': 'mnemonicWords'},
    {'1': 'mnemonic_path', '3': 2, '4': 1, '5': 9, '10': 'mnemonicPath'},
    {'1': 'password', '3': 3, '4': 1, '5': 9, '10': 'password'},
  ],
};

/// Descriptor for `CreateWalletRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createWalletRequestDescriptor = $convert.base64Decode(
    'ChNDcmVhdGVXYWxsZXRSZXF1ZXN0EiUKDm1uZW1vbmljX3dvcmRzGAEgAygJUg1tbmVtb25pY1'
    'dvcmRzEiMKDW1uZW1vbmljX3BhdGgYAiABKAlSDG1uZW1vbmljUGF0aBIaCghwYXNzd29yZBgD'
    'IAEoCVIIcGFzc3dvcmQ=');

@$core.Deprecated('Use createWalletResponseDescriptor instead')
const CreateWalletResponse$json = {
  '1': 'CreateWalletResponse',
};

/// Descriptor for `CreateWalletResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createWalletResponseDescriptor = $convert.base64Decode(
    'ChRDcmVhdGVXYWxsZXRSZXNwb25zZQ==');

@$core.Deprecated('Use fullScanRequestDescriptor instead')
const FullScanRequest$json = {
  '1': 'FullScanRequest',
};

/// Descriptor for `FullScanRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List fullScanRequestDescriptor = $convert.base64Decode(
    'Cg9GdWxsU2NhblJlcXVlc3Q=');

@$core.Deprecated('Use fullScanResponseDescriptor instead')
const FullScanResponse$json = {
  '1': 'FullScanResponse',
  '2': [
    {'1': 'tip_hash', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'tipHash'},
  ],
};

/// Descriptor for `FullScanResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List fullScanResponseDescriptor = $convert.base64Decode(
    'ChBGdWxsU2NhblJlc3BvbnNlEjUKCHRpcF9oYXNoGAEgASgLMhouY3VzZi5jb21tb24udjEuUm'
    'V2ZXJzZUhleFIHdGlwSGFzaA==');

@$core.Deprecated('Use getBalanceRequestDescriptor instead')
const GetBalanceRequest$json = {
  '1': 'GetBalanceRequest',
};

/// Descriptor for `GetBalanceRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBalanceRequestDescriptor = $convert.base64Decode(
    'ChFHZXRCYWxhbmNlUmVxdWVzdA==');

@$core.Deprecated('Use getBalanceResponseDescriptor instead')
const GetBalanceResponse$json = {
  '1': 'GetBalanceResponse',
  '2': [
    {'1': 'confirmed_sats', '3': 1, '4': 1, '5': 4, '10': 'confirmedSats'},
    {'1': 'pending_sats', '3': 2, '4': 1, '5': 4, '10': 'pendingSats'},
    {'1': 'has_synced', '3': 3, '4': 1, '5': 8, '10': 'hasSynced'},
  ],
};

/// Descriptor for `GetBalanceResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBalanceResponseDescriptor = $convert.base64Decode(
    'ChJHZXRCYWxhbmNlUmVzcG9uc2USJQoOY29uZmlybWVkX3NhdHMYASABKARSDWNvbmZpcm1lZF'
    'NhdHMSIQoMcGVuZGluZ19zYXRzGAIgASgEUgtwZW5kaW5nU2F0cxIdCgpoYXNfc3luY2VkGAMg'
    'ASgIUgloYXNTeW5jZWQ=');

@$core.Deprecated('Use listTransactionsRequestDescriptor instead')
const ListTransactionsRequest$json = {
  '1': 'ListTransactionsRequest',
};

/// Descriptor for `ListTransactionsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listTransactionsRequestDescriptor = $convert.base64Decode(
    'ChdMaXN0VHJhbnNhY3Rpb25zUmVxdWVzdA==');

@$core.Deprecated('Use listTransactionsResponseDescriptor instead')
const ListTransactionsResponse$json = {
  '1': 'ListTransactionsResponse',
  '2': [
    {'1': 'transactions', '3': 1, '4': 3, '5': 11, '6': '.cusf.mainchain.v1.WalletTransaction', '10': 'transactions'},
  ],
};

/// Descriptor for `ListTransactionsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listTransactionsResponseDescriptor = $convert.base64Decode(
    'ChhMaXN0VHJhbnNhY3Rpb25zUmVzcG9uc2USSAoMdHJhbnNhY3Rpb25zGAEgAygLMiQuY3VzZi'
    '5tYWluY2hhaW4udjEuV2FsbGV0VHJhbnNhY3Rpb25SDHRyYW5zYWN0aW9ucw==');

@$core.Deprecated('Use sendTransactionRequestDescriptor instead')
const SendTransactionRequest$json = {
  '1': 'SendTransactionRequest',
  '2': [
    {'1': 'destinations', '3': 1, '4': 3, '5': 11, '6': '.cusf.mainchain.v1.SendTransactionRequest.DestinationsEntry', '10': 'destinations'},
    {'1': 'fee_rate', '3': 2, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.SendTransactionRequest.FeeRate', '9': 0, '10': 'feeRate', '17': true},
    {'1': 'op_return_message', '3': 3, '4': 1, '5': 11, '6': '.cusf.common.v1.Hex', '9': 1, '10': 'opReturnMessage', '17': true},
    {'1': 'required_utxos', '3': 4, '4': 3, '5': 11, '6': '.cusf.mainchain.v1.SendTransactionRequest.RequiredUtxo', '10': 'requiredUtxos'},
    {'1': 'drain_wallet_to', '3': 5, '4': 1, '5': 9, '9': 2, '10': 'drainWalletTo', '17': true},
  ],
  '3': [SendTransactionRequest_FeeRate$json, SendTransactionRequest_RequiredUtxo$json, SendTransactionRequest_DestinationsEntry$json],
  '8': [
    {'1': '_fee_rate'},
    {'1': '_op_return_message'},
    {'1': '_drain_wallet_to'},
  ],
};

@$core.Deprecated('Use sendTransactionRequestDescriptor instead')
const SendTransactionRequest_FeeRate$json = {
  '1': 'FeeRate',
  '2': [
    {'1': 'sat_per_vbyte', '3': 1, '4': 1, '5': 4, '9': 0, '10': 'satPerVbyte'},
    {'1': 'sats', '3': 2, '4': 1, '5': 4, '9': 0, '10': 'sats'},
  ],
  '8': [
    {'1': 'fee'},
  ],
};

@$core.Deprecated('Use sendTransactionRequestDescriptor instead')
const SendTransactionRequest_RequiredUtxo$json = {
  '1': 'RequiredUtxo',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'vout', '3': 2, '4': 1, '5': 13, '10': 'vout'},
  ],
};

@$core.Deprecated('Use sendTransactionRequestDescriptor instead')
const SendTransactionRequest_DestinationsEntry$json = {
  '1': 'DestinationsEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 4, '10': 'value'},
  ],
  '7': {'7': true},
};

/// Descriptor for `SendTransactionRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sendTransactionRequestDescriptor = $convert.base64Decode(
    'ChZTZW5kVHJhbnNhY3Rpb25SZXF1ZXN0El8KDGRlc3RpbmF0aW9ucxgBIAMoCzI7LmN1c2YubW'
    'FpbmNoYWluLnYxLlNlbmRUcmFuc2FjdGlvblJlcXVlc3QuRGVzdGluYXRpb25zRW50cnlSDGRl'
    'c3RpbmF0aW9ucxJRCghmZWVfcmF0ZRgCIAEoCzIxLmN1c2YubWFpbmNoYWluLnYxLlNlbmRUcm'
    'Fuc2FjdGlvblJlcXVlc3QuRmVlUmF0ZUgAUgdmZWVSYXRliAEBEkQKEW9wX3JldHVybl9tZXNz'
    'YWdlGAMgASgLMhMuY3VzZi5jb21tb24udjEuSGV4SAFSD29wUmV0dXJuTWVzc2FnZYgBARJdCg'
    '5yZXF1aXJlZF91dHhvcxgEIAMoCzI2LmN1c2YubWFpbmNoYWluLnYxLlNlbmRUcmFuc2FjdGlv'
    'blJlcXVlc3QuUmVxdWlyZWRVdHhvUg1yZXF1aXJlZFV0eG9zEisKD2RyYWluX3dhbGxldF90bx'
    'gFIAEoCUgCUg1kcmFpbldhbGxldFRviAEBGkwKB0ZlZVJhdGUSJAoNc2F0X3Blcl92Ynl0ZRgB'
    'IAEoBEgAUgtzYXRQZXJWYnl0ZRIUCgRzYXRzGAIgASgESABSBHNhdHNCBQoDZmVlGlIKDFJlcX'
    'VpcmVkVXR4bxIuCgR0eGlkGAEgASgLMhouY3VzZi5jb21tb24udjEuUmV2ZXJzZUhleFIEdHhp'
    'ZBISCgR2b3V0GAIgASgNUgR2b3V0Gj8KEURlc3RpbmF0aW9uc0VudHJ5EhAKA2tleRgBIAEoCV'
    'IDa2V5EhQKBXZhbHVlGAIgASgEUgV2YWx1ZToCOAFCCwoJX2ZlZV9yYXRlQhQKEl9vcF9yZXR1'
    'cm5fbWVzc2FnZUISChBfZHJhaW5fd2FsbGV0X3Rv');

@$core.Deprecated('Use sendTransactionResponseDescriptor instead')
const SendTransactionResponse$json = {
  '1': 'SendTransactionResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
  ],
};

/// Descriptor for `SendTransactionResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sendTransactionResponseDescriptor = $convert.base64Decode(
    'ChdTZW5kVHJhbnNhY3Rpb25SZXNwb25zZRIuCgR0eGlkGAEgASgLMhouY3VzZi5jb21tb24udj'
    'EuUmV2ZXJzZUhleFIEdHhpZA==');

@$core.Deprecated('Use unlockWalletRequestDescriptor instead')
const UnlockWalletRequest$json = {
  '1': 'UnlockWalletRequest',
  '2': [
    {'1': 'password', '3': 1, '4': 1, '5': 9, '10': 'password'},
  ],
};

/// Descriptor for `UnlockWalletRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List unlockWalletRequestDescriptor = $convert.base64Decode(
    'ChNVbmxvY2tXYWxsZXRSZXF1ZXN0EhoKCHBhc3N3b3JkGAEgASgJUghwYXNzd29yZA==');

@$core.Deprecated('Use unlockWalletResponseDescriptor instead')
const UnlockWalletResponse$json = {
  '1': 'UnlockWalletResponse',
};

/// Descriptor for `UnlockWalletResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List unlockWalletResponseDescriptor = $convert.base64Decode(
    'ChRVbmxvY2tXYWxsZXRSZXNwb25zZQ==');

@$core.Deprecated('Use getInfoRequestDescriptor instead')
const GetInfoRequest$json = {
  '1': 'GetInfoRequest',
};

/// Descriptor for `GetInfoRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getInfoRequestDescriptor = $convert.base64Decode(
    'Cg5HZXRJbmZvUmVxdWVzdA==');

@$core.Deprecated('Use getInfoResponseDescriptor instead')
const GetInfoResponse$json = {
  '1': 'GetInfoResponse',
  '2': [
    {'1': 'network', '3': 1, '4': 1, '5': 9, '10': 'network'},
    {'1': 'transaction_count', '3': 2, '4': 1, '5': 13, '10': 'transactionCount'},
    {'1': 'unspent_output_count', '3': 3, '4': 1, '5': 13, '10': 'unspentOutputCount'},
    {'1': 'descriptors', '3': 4, '4': 3, '5': 11, '6': '.cusf.mainchain.v1.GetInfoResponse.DescriptorsEntry', '10': 'descriptors'},
    {'1': 'tip', '3': 5, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.GetInfoResponse.Tip', '10': 'tip'},
    {'1': 'sync_source', '3': 6, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.GetInfoResponse.SyncSource', '10': 'syncSource'},
  ],
  '3': [GetInfoResponse_DescriptorsEntry$json, GetInfoResponse_Tip$json, GetInfoResponse_SyncSource$json],
};

@$core.Deprecated('Use getInfoResponseDescriptor instead')
const GetInfoResponse_DescriptorsEntry$json = {
  '1': 'DescriptorsEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 9, '10': 'value'},
  ],
  '7': {'7': true},
};

@$core.Deprecated('Use getInfoResponseDescriptor instead')
const GetInfoResponse_Tip$json = {
  '1': 'Tip',
  '2': [
    {'1': 'height', '3': 1, '4': 1, '5': 13, '10': 'height'},
    {'1': 'hash', '3': 2, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'hash'},
  ],
};

@$core.Deprecated('Use getInfoResponseDescriptor instead')
const GetInfoResponse_SyncSource$json = {
  '1': 'SyncSource',
  '2': [
    {'1': 'kind', '3': 1, '4': 1, '5': 14, '6': '.cusf.mainchain.v1.GetInfoResponse.SyncSource.Kind', '10': 'kind'},
    {'1': 'endpoint', '3': 2, '4': 1, '5': 9, '9': 0, '10': 'endpoint', '17': true},
    {'1': 'state', '3': 3, '4': 1, '5': 14, '6': '.cusf.mainchain.v1.GetInfoResponse.SyncSource.State', '10': 'state'},
    {'1': 'last_error', '3': 4, '4': 1, '5': 9, '9': 1, '10': 'lastError', '17': true},
    {'1': 'last_synced_at', '3': 5, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '9': 2, '10': 'lastSyncedAt', '17': true},
  ],
  '4': [GetInfoResponse_SyncSource_Kind$json, GetInfoResponse_SyncSource_State$json],
  '8': [
    {'1': '_endpoint'},
    {'1': '_last_error'},
    {'1': '_last_synced_at'},
  ],
};

@$core.Deprecated('Use getInfoResponseDescriptor instead')
const GetInfoResponse_SyncSource_Kind$json = {
  '1': 'Kind',
  '2': [
    {'1': 'KIND_UNSPECIFIED', '2': 0},
    {'1': 'KIND_ELECTRUM', '2': 1},
    {'1': 'KIND_ESPLORA', '2': 2},
    {'1': 'KIND_DISABLED', '2': 3},
  ],
};

@$core.Deprecated('Use getInfoResponseDescriptor instead')
const GetInfoResponse_SyncSource_State$json = {
  '1': 'State',
  '2': [
    {'1': 'STATE_UNSPECIFIED', '2': 0},
    {'1': 'STATE_DISABLED', '2': 1},
    {'1': 'STATE_UNAVAILABLE', '2': 2},
    {'1': 'STATE_AVAILABLE', '2': 3},
    {'1': 'STATE_FAILING', '2': 4},
  ],
};

/// Descriptor for `GetInfoResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getInfoResponseDescriptor = $convert.base64Decode(
    'Cg9HZXRJbmZvUmVzcG9uc2USGAoHbmV0d29yaxgBIAEoCVIHbmV0d29yaxIrChF0cmFuc2FjdG'
    'lvbl9jb3VudBgCIAEoDVIQdHJhbnNhY3Rpb25Db3VudBIwChR1bnNwZW50X291dHB1dF9jb3Vu'
    'dBgDIAEoDVISdW5zcGVudE91dHB1dENvdW50ElUKC2Rlc2NyaXB0b3JzGAQgAygLMjMuY3VzZi'
    '5tYWluY2hhaW4udjEuR2V0SW5mb1Jlc3BvbnNlLkRlc2NyaXB0b3JzRW50cnlSC2Rlc2NyaXB0'
    'b3JzEjgKA3RpcBgFIAEoCzImLmN1c2YubWFpbmNoYWluLnYxLkdldEluZm9SZXNwb25zZS5UaX'
    'BSA3RpcBJOCgtzeW5jX3NvdXJjZRgGIAEoCzItLmN1c2YubWFpbmNoYWluLnYxLkdldEluZm9S'
    'ZXNwb25zZS5TeW5jU291cmNlUgpzeW5jU291cmNlGj4KEERlc2NyaXB0b3JzRW50cnkSEAoDa2'
    'V5GAEgASgJUgNrZXkSFAoFdmFsdWUYAiABKAlSBXZhbHVlOgI4ARpNCgNUaXASFgoGaGVpZ2h0'
    'GAEgASgNUgZoZWlnaHQSLgoEaGFzaBgCIAEoCzIaLmN1c2YuY29tbW9uLnYxLlJldmVyc2VIZX'
    'hSBGhhc2gaowQKClN5bmNTb3VyY2USRgoEa2luZBgBIAEoDjIyLmN1c2YubWFpbmNoYWluLnYx'
    'LkdldEluZm9SZXNwb25zZS5TeW5jU291cmNlLktpbmRSBGtpbmQSHwoIZW5kcG9pbnQYAiABKA'
    'lIAFIIZW5kcG9pbnSIAQESSQoFc3RhdGUYAyABKA4yMy5jdXNmLm1haW5jaGFpbi52MS5HZXRJ'
    'bmZvUmVzcG9uc2UuU3luY1NvdXJjZS5TdGF0ZVIFc3RhdGUSIgoKbGFzdF9lcnJvchgEIAEoCU'
    'gBUglsYXN0RXJyb3KIAQESRQoObGFzdF9zeW5jZWRfYXQYBSABKAsyGi5nb29nbGUucHJvdG9i'
    'dWYuVGltZXN0YW1wSAJSDGxhc3RTeW5jZWRBdIgBASJUCgRLaW5kEhQKEEtJTkRfVU5TUEVDSU'
    'ZJRUQQABIRCg1LSU5EX0VMRUNUUlVNEAESEAoMS0lORF9FU1BMT1JBEAISEQoNS0lORF9ESVNB'
    'QkxFRBADInEKBVN0YXRlEhUKEVNUQVRFX1VOU1BFQ0lGSUVEEAASEgoOU1RBVEVfRElTQUJMRU'
    'QQARIVChFTVEFURV9VTkFWQUlMQUJMRRACEhMKD1NUQVRFX0FWQUlMQUJMRRADEhEKDVNUQVRF'
    'X0ZBSUxJTkcQBEILCglfZW5kcG9pbnRCDQoLX2xhc3RfZXJyb3JCEQoPX2xhc3Rfc3luY2VkX2'
    'F0');

@$core.Deprecated('Use listUnspentOutputsRequestDescriptor instead')
const ListUnspentOutputsRequest$json = {
  '1': 'ListUnspentOutputsRequest',
};

/// Descriptor for `ListUnspentOutputsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listUnspentOutputsRequestDescriptor = $convert.base64Decode(
    'ChlMaXN0VW5zcGVudE91dHB1dHNSZXF1ZXN0');

@$core.Deprecated('Use listUnspentOutputsResponseDescriptor instead')
const ListUnspentOutputsResponse$json = {
  '1': 'ListUnspentOutputsResponse',
  '2': [
    {'1': 'outputs', '3': 1, '4': 3, '5': 11, '6': '.cusf.mainchain.v1.ListUnspentOutputsResponse.Output', '10': 'outputs'},
  ],
  '3': [ListUnspentOutputsResponse_Output$json],
};

@$core.Deprecated('Use listUnspentOutputsResponseDescriptor instead')
const ListUnspentOutputsResponse_Output$json = {
  '1': 'Output',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'txid'},
    {'1': 'vout', '3': 2, '4': 1, '5': 13, '10': 'vout'},
    {'1': 'value_sats', '3': 3, '4': 1, '5': 4, '10': 'valueSats'},
    {'1': 'is_internal', '3': 4, '4': 1, '5': 8, '10': 'isInternal'},
    {'1': 'is_confirmed', '3': 5, '4': 1, '5': 8, '10': 'isConfirmed'},
    {'1': 'confirmed_at_block', '3': 6, '4': 1, '5': 13, '10': 'confirmedAtBlock'},
    {'1': 'confirmed_at_time', '3': 7, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '10': 'confirmedAtTime'},
    {'1': 'confirmed_transitively', '3': 8, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'confirmedTransitively'},
    {'1': 'unconfirmed_last_seen', '3': 9, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '10': 'unconfirmedLastSeen'},
    {'1': 'address', '3': 10, '4': 1, '5': 11, '6': '.google.protobuf.StringValue', '10': 'address'},
  ],
};

/// Descriptor for `ListUnspentOutputsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listUnspentOutputsResponseDescriptor = $convert.base64Decode(
    'ChpMaXN0VW5zcGVudE91dHB1dHNSZXNwb25zZRJOCgdvdXRwdXRzGAEgAygLMjQuY3VzZi5tYW'
    'luY2hhaW4udjEuTGlzdFVuc3BlbnRPdXRwdXRzUmVzcG9uc2UuT3V0cHV0UgdvdXRwdXRzGoAE'
    'CgZPdXRwdXQSLgoEdHhpZBgBIAEoCzIaLmN1c2YuY29tbW9uLnYxLlJldmVyc2VIZXhSBHR4aW'
    'QSEgoEdm91dBgCIAEoDVIEdm91dBIdCgp2YWx1ZV9zYXRzGAMgASgEUgl2YWx1ZVNhdHMSHwoL'
    'aXNfaW50ZXJuYWwYBCABKAhSCmlzSW50ZXJuYWwSIQoMaXNfY29uZmlybWVkGAUgASgIUgtpc0'
    'NvbmZpcm1lZBIsChJjb25maXJtZWRfYXRfYmxvY2sYBiABKA1SEGNvbmZpcm1lZEF0QmxvY2sS'
    'RgoRY29uZmlybWVkX2F0X3RpbWUYByABKAsyGi5nb29nbGUucHJvdG9idWYuVGltZXN0YW1wUg'
    '9jb25maXJtZWRBdFRpbWUSUQoWY29uZmlybWVkX3RyYW5zaXRpdmVseRgIIAEoCzIaLmN1c2Yu'
    'Y29tbW9uLnYxLlJldmVyc2VIZXhSFWNvbmZpcm1lZFRyYW5zaXRpdmVseRJOChV1bmNvbmZpcm'
    '1lZF9sYXN0X3NlZW4YCSABKAsyGi5nb29nbGUucHJvdG9idWYuVGltZXN0YW1wUhN1bmNvbmZp'
    'cm1lZExhc3RTZWVuEjYKB2FkZHJlc3MYCiABKAsyHC5nb29nbGUucHJvdG9idWYuU3RyaW5nVm'
    'FsdWVSB2FkZHJlc3M=');

const $core.Map<$core.String, $core.dynamic> WalletServiceBase$json = {
  '1': 'WalletService',
  '2': [
    {'1': 'CreateNewAddress', '2': '.cusf.mainchain.v1.CreateNewAddressRequest', '3': '.cusf.mainchain.v1.CreateNewAddressResponse'},
    {'1': 'CreateWallet', '2': '.cusf.mainchain.v1.CreateWalletRequest', '3': '.cusf.mainchain.v1.CreateWalletResponse'},
    {'1': 'FullScan', '2': '.cusf.mainchain.v1.FullScanRequest', '3': '.cusf.mainchain.v1.FullScanResponse'},
    {
      '1': 'GetBalance',
      '2': '.cusf.mainchain.v1.GetBalanceRequest',
      '3': '.cusf.mainchain.v1.GetBalanceResponse',
      '4': {'34': 1},
    },
    {
      '1': 'ListTransactions',
      '2': '.cusf.mainchain.v1.ListTransactionsRequest',
      '3': '.cusf.mainchain.v1.ListTransactionsResponse',
      '4': {'34': 1},
    },
    {
      '1': 'ListUnspentOutputs',
      '2': '.cusf.mainchain.v1.ListUnspentOutputsRequest',
      '3': '.cusf.mainchain.v1.ListUnspentOutputsResponse',
      '4': {'34': 1},
    },
    {
      '1': 'GetInfo',
      '2': '.cusf.mainchain.v1.GetInfoRequest',
      '3': '.cusf.mainchain.v1.GetInfoResponse',
      '4': {'34': 1},
    },
    {'1': 'SendTransaction', '2': '.cusf.mainchain.v1.SendTransactionRequest', '3': '.cusf.mainchain.v1.SendTransactionResponse'},
    {
      '1': 'UnlockWallet',
      '2': '.cusf.mainchain.v1.UnlockWalletRequest',
      '3': '.cusf.mainchain.v1.UnlockWalletResponse',
      '4': {'34': 2},
    },
  ],
};

@$core.Deprecated('Use walletServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> WalletServiceBase$messageJson = {
  '.cusf.mainchain.v1.CreateNewAddressRequest': CreateNewAddressRequest$json,
  '.cusf.mainchain.v1.CreateNewAddressResponse': CreateNewAddressResponse$json,
  '.cusf.mainchain.v1.CreateWalletRequest': CreateWalletRequest$json,
  '.cusf.mainchain.v1.CreateWalletResponse': CreateWalletResponse$json,
  '.cusf.mainchain.v1.FullScanRequest': FullScanRequest$json,
  '.cusf.mainchain.v1.FullScanResponse': FullScanResponse$json,
  '.cusf.common.v1.ReverseHex': $1.ReverseHex$json,
  '.google.protobuf.StringValue': $0.StringValue$json,
  '.cusf.mainchain.v1.GetBalanceRequest': GetBalanceRequest$json,
  '.cusf.mainchain.v1.GetBalanceResponse': GetBalanceResponse$json,
  '.cusf.mainchain.v1.ListTransactionsRequest': ListTransactionsRequest$json,
  '.cusf.mainchain.v1.ListTransactionsResponse': ListTransactionsResponse$json,
  '.cusf.mainchain.v1.WalletTransaction': WalletTransaction$json,
  '.cusf.mainchain.v1.WalletTransaction.Confirmation': WalletTransaction_Confirmation$json,
  '.google.protobuf.Timestamp': $6.Timestamp$json,
  '.cusf.common.v1.ConsensusHex': $1.ConsensusHex$json,
  '.cusf.mainchain.v1.ListUnspentOutputsRequest': ListUnspentOutputsRequest$json,
  '.cusf.mainchain.v1.ListUnspentOutputsResponse': ListUnspentOutputsResponse$json,
  '.cusf.mainchain.v1.ListUnspentOutputsResponse.Output': ListUnspentOutputsResponse_Output$json,
  '.cusf.mainchain.v1.GetInfoRequest': GetInfoRequest$json,
  '.cusf.mainchain.v1.GetInfoResponse': GetInfoResponse$json,
  '.cusf.mainchain.v1.GetInfoResponse.DescriptorsEntry': GetInfoResponse_DescriptorsEntry$json,
  '.cusf.mainchain.v1.GetInfoResponse.Tip': GetInfoResponse_Tip$json,
  '.cusf.mainchain.v1.GetInfoResponse.SyncSource': GetInfoResponse_SyncSource$json,
  '.cusf.mainchain.v1.SendTransactionRequest': SendTransactionRequest$json,
  '.cusf.mainchain.v1.SendTransactionRequest.DestinationsEntry': SendTransactionRequest_DestinationsEntry$json,
  '.cusf.mainchain.v1.SendTransactionRequest.FeeRate': SendTransactionRequest_FeeRate$json,
  '.cusf.common.v1.Hex': $1.Hex$json,
  '.cusf.mainchain.v1.SendTransactionRequest.RequiredUtxo': SendTransactionRequest_RequiredUtxo$json,
  '.cusf.mainchain.v1.SendTransactionResponse': SendTransactionResponse$json,
  '.cusf.mainchain.v1.UnlockWalletRequest': UnlockWalletRequest$json,
  '.cusf.mainchain.v1.UnlockWalletResponse': UnlockWalletResponse$json,
};

/// Descriptor for `WalletService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List walletServiceDescriptor = $convert.base64Decode(
    'Cg1XYWxsZXRTZXJ2aWNlEmsKEENyZWF0ZU5ld0FkZHJlc3MSKi5jdXNmLm1haW5jaGFpbi52MS'
    '5DcmVhdGVOZXdBZGRyZXNzUmVxdWVzdBorLmN1c2YubWFpbmNoYWluLnYxLkNyZWF0ZU5ld0Fk'
    'ZHJlc3NSZXNwb25zZRJfCgxDcmVhdGVXYWxsZXQSJi5jdXNmLm1haW5jaGFpbi52MS5DcmVhdG'
    'VXYWxsZXRSZXF1ZXN0GicuY3VzZi5tYWluY2hhaW4udjEuQ3JlYXRlV2FsbGV0UmVzcG9uc2US'
    'UwoIRnVsbFNjYW4SIi5jdXNmLm1haW5jaGFpbi52MS5GdWxsU2NhblJlcXVlc3QaIy5jdXNmLm'
    '1haW5jaGFpbi52MS5GdWxsU2NhblJlc3BvbnNlEl4KCkdldEJhbGFuY2USJC5jdXNmLm1haW5j'
    'aGFpbi52MS5HZXRCYWxhbmNlUmVxdWVzdBolLmN1c2YubWFpbmNoYWluLnYxLkdldEJhbGFuY2'
    'VSZXNwb25zZSIDkAIBEnAKEExpc3RUcmFuc2FjdGlvbnMSKi5jdXNmLm1haW5jaGFpbi52MS5M'
    'aXN0VHJhbnNhY3Rpb25zUmVxdWVzdBorLmN1c2YubWFpbmNoYWluLnYxLkxpc3RUcmFuc2FjdG'
    'lvbnNSZXNwb25zZSIDkAIBEnYKEkxpc3RVbnNwZW50T3V0cHV0cxIsLmN1c2YubWFpbmNoYWlu'
    'LnYxLkxpc3RVbnNwZW50T3V0cHV0c1JlcXVlc3QaLS5jdXNmLm1haW5jaGFpbi52MS5MaXN0VW'
    '5zcGVudE91dHB1dHNSZXNwb25zZSIDkAIBElUKB0dldEluZm8SIS5jdXNmLm1haW5jaGFpbi52'
    'MS5HZXRJbmZvUmVxdWVzdBoiLmN1c2YubWFpbmNoYWluLnYxLkdldEluZm9SZXNwb25zZSIDkA'
    'IBEmgKD1NlbmRUcmFuc2FjdGlvbhIpLmN1c2YubWFpbmNoYWluLnYxLlNlbmRUcmFuc2FjdGlv'
    'blJlcXVlc3QaKi5jdXNmLm1haW5jaGFpbi52MS5TZW5kVHJhbnNhY3Rpb25SZXNwb25zZRJkCg'
    'xVbmxvY2tXYWxsZXQSJi5jdXNmLm1haW5jaGFpbi52MS5VbmxvY2tXYWxsZXRSZXF1ZXN0Gicu'
    'Y3VzZi5tYWluY2hhaW4udjEuVW5sb2NrV2FsbGV0UmVzcG9uc2UiA5ACAg==');

