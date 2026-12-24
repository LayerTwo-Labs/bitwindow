// This is a generated file - do not edit.
//
// Generated from truthcoin/v1/truthcoin.proto.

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

@$core.Deprecated('Use getBalanceRequestDescriptor instead')
const GetBalanceRequest$json = {
  '1': 'GetBalanceRequest',
};

/// Descriptor for `GetBalanceRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBalanceRequestDescriptor = $convert.base64Decode('ChFHZXRCYWxhbmNlUmVxdWVzdA==');

@$core.Deprecated('Use getBalanceResponseDescriptor instead')
const GetBalanceResponse$json = {
  '1': 'GetBalanceResponse',
  '2': [
    {'1': 'total_sats', '3': 1, '4': 1, '5': 3, '10': 'totalSats'},
    {'1': 'available_sats', '3': 2, '4': 1, '5': 3, '10': 'availableSats'},
  ],
};

/// Descriptor for `GetBalanceResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBalanceResponseDescriptor =
    $convert.base64Decode('ChJHZXRCYWxhbmNlUmVzcG9uc2USHQoKdG90YWxfc2F0cxgBIAEoA1IJdG90YWxTYXRzEiUKDm'
        'F2YWlsYWJsZV9zYXRzGAIgASgDUg1hdmFpbGFibGVTYXRz');

@$core.Deprecated('Use getBlockCountRequestDescriptor instead')
const GetBlockCountRequest$json = {
  '1': 'GetBlockCountRequest',
};

/// Descriptor for `GetBlockCountRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBlockCountRequestDescriptor = $convert.base64Decode('ChRHZXRCbG9ja0NvdW50UmVxdWVzdA==');

@$core.Deprecated('Use getBlockCountResponseDescriptor instead')
const GetBlockCountResponse$json = {
  '1': 'GetBlockCountResponse',
  '2': [
    {'1': 'count', '3': 1, '4': 1, '5': 3, '10': 'count'},
  ],
};

/// Descriptor for `GetBlockCountResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBlockCountResponseDescriptor =
    $convert.base64Decode('ChVHZXRCbG9ja0NvdW50UmVzcG9uc2USFAoFY291bnQYASABKANSBWNvdW50');

@$core.Deprecated('Use stopRequestDescriptor instead')
const StopRequest$json = {
  '1': 'StopRequest',
};

/// Descriptor for `StopRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List stopRequestDescriptor = $convert.base64Decode('CgtTdG9wUmVxdWVzdA==');

@$core.Deprecated('Use stopResponseDescriptor instead')
const StopResponse$json = {
  '1': 'StopResponse',
};

/// Descriptor for `StopResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List stopResponseDescriptor = $convert.base64Decode('CgxTdG9wUmVzcG9uc2U=');

@$core.Deprecated('Use getNewAddressRequestDescriptor instead')
const GetNewAddressRequest$json = {
  '1': 'GetNewAddressRequest',
};

/// Descriptor for `GetNewAddressRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getNewAddressRequestDescriptor = $convert.base64Decode('ChRHZXROZXdBZGRyZXNzUmVxdWVzdA==');

@$core.Deprecated('Use getNewAddressResponseDescriptor instead')
const GetNewAddressResponse$json = {
  '1': 'GetNewAddressResponse',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
  ],
};

/// Descriptor for `GetNewAddressResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getNewAddressResponseDescriptor =
    $convert.base64Decode('ChVHZXROZXdBZGRyZXNzUmVzcG9uc2USGAoHYWRkcmVzcxgBIAEoCVIHYWRkcmVzcw==');

@$core.Deprecated('Use withdrawRequestDescriptor instead')
const WithdrawRequest$json = {
  '1': 'WithdrawRequest',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
    {'1': 'amount_sats', '3': 2, '4': 1, '5': 3, '10': 'amountSats'},
    {'1': 'main_fee_sats', '3': 4, '4': 1, '5': 3, '10': 'mainFeeSats'},
    {'1': 'fee_rate', '3': 5, '4': 1, '5': 3, '9': 0, '10': 'feeRate', '17': true},
  ],
  '8': [
    {'1': '_fee_rate'},
  ],
  '9': [
    {'1': 3, '2': 4},
  ],
};

/// Descriptor for `WithdrawRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List withdrawRequestDescriptor =
    $convert.base64Decode('Cg9XaXRoZHJhd1JlcXVlc3QSGAoHYWRkcmVzcxgBIAEoCVIHYWRkcmVzcxIfCgthbW91bnRfc2'
        'F0cxgCIAEoA1IKYW1vdW50U2F0cxIiCg1tYWluX2ZlZV9zYXRzGAQgASgDUgttYWluRmVlU2F0'
        'cxIeCghmZWVfcmF0ZRgFIAEoA0gAUgdmZWVSYXRliAEBQgsKCV9mZWVfcmF0ZUoECAMQBA==');

@$core.Deprecated('Use withdrawResponseDescriptor instead')
const WithdrawResponse$json = {
  '1': 'WithdrawResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `WithdrawResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List withdrawResponseDescriptor =
    $convert.base64Decode('ChBXaXRoZHJhd1Jlc3BvbnNlEhIKBHR4aWQYASABKAlSBHR4aWQ=');

@$core.Deprecated('Use transferRequestDescriptor instead')
const TransferRequest$json = {
  '1': 'TransferRequest',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
    {'1': 'amount_sats', '3': 2, '4': 1, '5': 3, '10': 'amountSats'},
    {'1': 'fee_rate', '3': 4, '4': 1, '5': 3, '9': 0, '10': 'feeRate', '17': true},
  ],
  '8': [
    {'1': '_fee_rate'},
  ],
  '9': [
    {'1': 3, '2': 4},
  ],
};

/// Descriptor for `TransferRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List transferRequestDescriptor =
    $convert.base64Decode('Cg9UcmFuc2ZlclJlcXVlc3QSGAoHYWRkcmVzcxgBIAEoCVIHYWRkcmVzcxIfCgthbW91bnRfc2'
        'F0cxgCIAEoA1IKYW1vdW50U2F0cxIeCghmZWVfcmF0ZRgEIAEoA0gAUgdmZWVSYXRliAEBQgsK'
        'CV9mZWVfcmF0ZUoECAMQBA==');

@$core.Deprecated('Use transferResponseDescriptor instead')
const TransferResponse$json = {
  '1': 'TransferResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `TransferResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List transferResponseDescriptor =
    $convert.base64Decode('ChBUcmFuc2ZlclJlc3BvbnNlEhIKBHR4aWQYASABKAlSBHR4aWQ=');

@$core.Deprecated('Use getSidechainWealthRequestDescriptor instead')
const GetSidechainWealthRequest$json = {
  '1': 'GetSidechainWealthRequest',
};

/// Descriptor for `GetSidechainWealthRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSidechainWealthRequestDescriptor =
    $convert.base64Decode('ChlHZXRTaWRlY2hhaW5XZWFsdGhSZXF1ZXN0');

@$core.Deprecated('Use getSidechainWealthResponseDescriptor instead')
const GetSidechainWealthResponse$json = {
  '1': 'GetSidechainWealthResponse',
  '2': [
    {'1': 'sats', '3': 1, '4': 1, '5': 3, '10': 'sats'},
  ],
};

/// Descriptor for `GetSidechainWealthResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSidechainWealthResponseDescriptor =
    $convert.base64Decode('ChpHZXRTaWRlY2hhaW5XZWFsdGhSZXNwb25zZRISCgRzYXRzGAEgASgDUgRzYXRz');

@$core.Deprecated('Use createDepositRequestDescriptor instead')
const CreateDepositRequest$json = {
  '1': 'CreateDepositRequest',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
    {'1': 'value_sats', '3': 2, '4': 1, '5': 3, '10': 'valueSats'},
    {'1': 'fee_sats', '3': 3, '4': 1, '5': 3, '10': 'feeSats'},
  ],
};

/// Descriptor for `CreateDepositRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createDepositRequestDescriptor =
    $convert.base64Decode('ChRDcmVhdGVEZXBvc2l0UmVxdWVzdBIYCgdhZGRyZXNzGAEgASgJUgdhZGRyZXNzEh0KCnZhbH'
        'VlX3NhdHMYAiABKANSCXZhbHVlU2F0cxIZCghmZWVfc2F0cxgDIAEoA1IHZmVlU2F0cw==');

@$core.Deprecated('Use createDepositResponseDescriptor instead')
const CreateDepositResponse$json = {
  '1': 'CreateDepositResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `CreateDepositResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createDepositResponseDescriptor =
    $convert.base64Decode('ChVDcmVhdGVEZXBvc2l0UmVzcG9uc2USEgoEdHhpZBgBIAEoCVIEdHhpZA==');

@$core.Deprecated('Use getPendingWithdrawalBundleRequestDescriptor instead')
const GetPendingWithdrawalBundleRequest$json = {
  '1': 'GetPendingWithdrawalBundleRequest',
};

/// Descriptor for `GetPendingWithdrawalBundleRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getPendingWithdrawalBundleRequestDescriptor =
    $convert.base64Decode('CiFHZXRQZW5kaW5nV2l0aGRyYXdhbEJ1bmRsZVJlcXVlc3Q=');

@$core.Deprecated('Use getPendingWithdrawalBundleResponseDescriptor instead')
const GetPendingWithdrawalBundleResponse$json = {
  '1': 'GetPendingWithdrawalBundleResponse',
  '2': [
    {'1': 'bundle_json', '3': 1, '4': 1, '5': 9, '10': 'bundleJson'},
  ],
};

/// Descriptor for `GetPendingWithdrawalBundleResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getPendingWithdrawalBundleResponseDescriptor =
    $convert.base64Decode('CiJHZXRQZW5kaW5nV2l0aGRyYXdhbEJ1bmRsZVJlc3BvbnNlEh8KC2J1bmRsZV9qc29uGAEgAS'
        'gJUgpidW5kbGVKc29u');

@$core.Deprecated('Use connectPeerRequestDescriptor instead')
const ConnectPeerRequest$json = {
  '1': 'ConnectPeerRequest',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
  ],
};

/// Descriptor for `ConnectPeerRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List connectPeerRequestDescriptor =
    $convert.base64Decode('ChJDb25uZWN0UGVlclJlcXVlc3QSGAoHYWRkcmVzcxgBIAEoCVIHYWRkcmVzcw==');

@$core.Deprecated('Use connectPeerResponseDescriptor instead')
const ConnectPeerResponse$json = {
  '1': 'ConnectPeerResponse',
};

/// Descriptor for `ConnectPeerResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List connectPeerResponseDescriptor = $convert.base64Decode('ChNDb25uZWN0UGVlclJlc3BvbnNl');

@$core.Deprecated('Use listPeersRequestDescriptor instead')
const ListPeersRequest$json = {
  '1': 'ListPeersRequest',
};

/// Descriptor for `ListPeersRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listPeersRequestDescriptor = $convert.base64Decode('ChBMaXN0UGVlcnNSZXF1ZXN0');

@$core.Deprecated('Use listPeersResponseDescriptor instead')
const ListPeersResponse$json = {
  '1': 'ListPeersResponse',
  '2': [
    {'1': 'peers_json', '3': 1, '4': 1, '5': 9, '10': 'peersJson'},
  ],
};

/// Descriptor for `ListPeersResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listPeersResponseDescriptor =
    $convert.base64Decode('ChFMaXN0UGVlcnNSZXNwb25zZRIdCgpwZWVyc19qc29uGAEgASgJUglwZWVyc0pzb24=');

@$core.Deprecated('Use mineRequestDescriptor instead')
const MineRequest$json = {
  '1': 'MineRequest',
  '2': [
    {'1': 'fee_sats', '3': 1, '4': 1, '5': 3, '10': 'feeSats'},
  ],
};

/// Descriptor for `MineRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List mineRequestDescriptor =
    $convert.base64Decode('CgtNaW5lUmVxdWVzdBIZCghmZWVfc2F0cxgBIAEoA1IHZmVlU2F0cw==');

@$core.Deprecated('Use mineResponseDescriptor instead')
const MineResponse$json = {
  '1': 'MineResponse',
  '2': [
    {'1': 'bmm_result_json', '3': 1, '4': 1, '5': 9, '10': 'bmmResultJson'},
  ],
};

/// Descriptor for `MineResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List mineResponseDescriptor =
    $convert.base64Decode('CgxNaW5lUmVzcG9uc2USJgoPYm1tX3Jlc3VsdF9qc29uGAEgASgJUg1ibW1SZXN1bHRKc29u');

@$core.Deprecated('Use getBlockRequestDescriptor instead')
const GetBlockRequest$json = {
  '1': 'GetBlockRequest',
  '2': [
    {'1': 'hash', '3': 1, '4': 1, '5': 9, '10': 'hash'},
  ],
};

/// Descriptor for `GetBlockRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBlockRequestDescriptor =
    $convert.base64Decode('Cg9HZXRCbG9ja1JlcXVlc3QSEgoEaGFzaBgBIAEoCVIEaGFzaA==');

@$core.Deprecated('Use getBlockResponseDescriptor instead')
const GetBlockResponse$json = {
  '1': 'GetBlockResponse',
  '2': [
    {'1': 'block_json', '3': 1, '4': 1, '5': 9, '10': 'blockJson'},
  ],
};

/// Descriptor for `GetBlockResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBlockResponseDescriptor =
    $convert.base64Decode('ChBHZXRCbG9ja1Jlc3BvbnNlEh0KCmJsb2NrX2pzb24YASABKAlSCWJsb2NrSnNvbg==');

@$core.Deprecated('Use getBestMainchainBlockHashRequestDescriptor instead')
const GetBestMainchainBlockHashRequest$json = {
  '1': 'GetBestMainchainBlockHashRequest',
};

/// Descriptor for `GetBestMainchainBlockHashRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBestMainchainBlockHashRequestDescriptor =
    $convert.base64Decode('CiBHZXRCZXN0TWFpbmNoYWluQmxvY2tIYXNoUmVxdWVzdA==');

@$core.Deprecated('Use getBestMainchainBlockHashResponseDescriptor instead')
const GetBestMainchainBlockHashResponse$json = {
  '1': 'GetBestMainchainBlockHashResponse',
  '2': [
    {'1': 'hash', '3': 1, '4': 1, '5': 9, '10': 'hash'},
  ],
};

/// Descriptor for `GetBestMainchainBlockHashResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBestMainchainBlockHashResponseDescriptor =
    $convert.base64Decode('CiFHZXRCZXN0TWFpbmNoYWluQmxvY2tIYXNoUmVzcG9uc2USEgoEaGFzaBgBIAEoCVIEaGFzaA'
        '==');

@$core.Deprecated('Use getBestSidechainBlockHashRequestDescriptor instead')
const GetBestSidechainBlockHashRequest$json = {
  '1': 'GetBestSidechainBlockHashRequest',
};

/// Descriptor for `GetBestSidechainBlockHashRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBestSidechainBlockHashRequestDescriptor =
    $convert.base64Decode('CiBHZXRCZXN0U2lkZWNoYWluQmxvY2tIYXNoUmVxdWVzdA==');

@$core.Deprecated('Use getBestSidechainBlockHashResponseDescriptor instead')
const GetBestSidechainBlockHashResponse$json = {
  '1': 'GetBestSidechainBlockHashResponse',
  '2': [
    {'1': 'hash', '3': 1, '4': 1, '5': 9, '10': 'hash'},
  ],
};

/// Descriptor for `GetBestSidechainBlockHashResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBestSidechainBlockHashResponseDescriptor =
    $convert.base64Decode('CiFHZXRCZXN0U2lkZWNoYWluQmxvY2tIYXNoUmVzcG9uc2USEgoEaGFzaBgBIAEoCVIEaGFzaA'
        '==');

@$core.Deprecated('Use getBmmInclusionsRequestDescriptor instead')
const GetBmmInclusionsRequest$json = {
  '1': 'GetBmmInclusionsRequest',
  '2': [
    {'1': 'block_hash', '3': 1, '4': 1, '5': 9, '10': 'blockHash'},
  ],
};

/// Descriptor for `GetBmmInclusionsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBmmInclusionsRequestDescriptor =
    $convert.base64Decode('ChdHZXRCbW1JbmNsdXNpb25zUmVxdWVzdBIdCgpibG9ja19oYXNoGAEgASgJUglibG9ja0hhc2'
        'g=');

@$core.Deprecated('Use getBmmInclusionsResponseDescriptor instead')
const GetBmmInclusionsResponse$json = {
  '1': 'GetBmmInclusionsResponse',
  '2': [
    {'1': 'inclusions', '3': 1, '4': 1, '5': 9, '10': 'inclusions'},
  ],
};

/// Descriptor for `GetBmmInclusionsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBmmInclusionsResponseDescriptor =
    $convert.base64Decode('ChhHZXRCbW1JbmNsdXNpb25zUmVzcG9uc2USHgoKaW5jbHVzaW9ucxgBIAEoCVIKaW5jbHVzaW'
        '9ucw==');

@$core.Deprecated('Use getWalletUtxosRequestDescriptor instead')
const GetWalletUtxosRequest$json = {
  '1': 'GetWalletUtxosRequest',
};

/// Descriptor for `GetWalletUtxosRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getWalletUtxosRequestDescriptor = $convert.base64Decode('ChVHZXRXYWxsZXRVdHhvc1JlcXVlc3Q=');

@$core.Deprecated('Use getWalletUtxosResponseDescriptor instead')
const GetWalletUtxosResponse$json = {
  '1': 'GetWalletUtxosResponse',
  '2': [
    {'1': 'utxos_json', '3': 1, '4': 1, '5': 9, '10': 'utxosJson'},
  ],
};

/// Descriptor for `GetWalletUtxosResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getWalletUtxosResponseDescriptor =
    $convert.base64Decode('ChZHZXRXYWxsZXRVdHhvc1Jlc3BvbnNlEh0KCnV0eG9zX2pzb24YASABKAlSCXV0eG9zSnNvbg'
        '==');

@$core.Deprecated('Use getWalletStxosRequestDescriptor instead')
const GetWalletStxosRequest$json = {
  '1': 'GetWalletStxosRequest',
};

/// Descriptor for `GetWalletStxosRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getWalletStxosRequestDescriptor = $convert.base64Decode('ChVHZXRXYWxsZXRTdHhvc1JlcXVlc3Q=');

@$core.Deprecated('Use getWalletStxosResponseDescriptor instead')
const GetWalletStxosResponse$json = {
  '1': 'GetWalletStxosResponse',
  '2': [
    {'1': 'stxos_json', '3': 1, '4': 1, '5': 9, '10': 'stxosJson'},
  ],
};

/// Descriptor for `GetWalletStxosResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getWalletStxosResponseDescriptor =
    $convert.base64Decode('ChZHZXRXYWxsZXRTdHhvc1Jlc3BvbnNlEh0KCnN0eG9zX2pzb24YASABKAlSCXN0eG9zSnNvbg'
        '==');

@$core.Deprecated('Use listUtxosRequestDescriptor instead')
const ListUtxosRequest$json = {
  '1': 'ListUtxosRequest',
};

/// Descriptor for `ListUtxosRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listUtxosRequestDescriptor = $convert.base64Decode('ChBMaXN0VXR4b3NSZXF1ZXN0');

@$core.Deprecated('Use listUtxosResponseDescriptor instead')
const ListUtxosResponse$json = {
  '1': 'ListUtxosResponse',
  '2': [
    {'1': 'utxos_json', '3': 1, '4': 1, '5': 9, '10': 'utxosJson'},
  ],
};

/// Descriptor for `ListUtxosResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listUtxosResponseDescriptor =
    $convert.base64Decode('ChFMaXN0VXR4b3NSZXNwb25zZRIdCgp1dHhvc19qc29uGAEgASgJUgl1dHhvc0pzb24=');

@$core.Deprecated('Use removeFromMempoolRequestDescriptor instead')
const RemoveFromMempoolRequest$json = {
  '1': 'RemoveFromMempoolRequest',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `RemoveFromMempoolRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List removeFromMempoolRequestDescriptor =
    $convert.base64Decode('ChhSZW1vdmVGcm9tTWVtcG9vbFJlcXVlc3QSEgoEdHhpZBgBIAEoCVIEdHhpZA==');

@$core.Deprecated('Use removeFromMempoolResponseDescriptor instead')
const RemoveFromMempoolResponse$json = {
  '1': 'RemoveFromMempoolResponse',
};

/// Descriptor for `RemoveFromMempoolResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List removeFromMempoolResponseDescriptor =
    $convert.base64Decode('ChlSZW1vdmVGcm9tTWVtcG9vbFJlc3BvbnNl');

@$core.Deprecated('Use getLatestFailedWithdrawalBundleHeightRequestDescriptor instead')
const GetLatestFailedWithdrawalBundleHeightRequest$json = {
  '1': 'GetLatestFailedWithdrawalBundleHeightRequest',
};

/// Descriptor for `GetLatestFailedWithdrawalBundleHeightRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getLatestFailedWithdrawalBundleHeightRequestDescriptor =
    $convert.base64Decode('CixHZXRMYXRlc3RGYWlsZWRXaXRoZHJhd2FsQnVuZGxlSGVpZ2h0UmVxdWVzdA==');

@$core.Deprecated('Use getLatestFailedWithdrawalBundleHeightResponseDescriptor instead')
const GetLatestFailedWithdrawalBundleHeightResponse$json = {
  '1': 'GetLatestFailedWithdrawalBundleHeightResponse',
  '2': [
    {'1': 'height', '3': 1, '4': 1, '5': 3, '10': 'height'},
  ],
};

/// Descriptor for `GetLatestFailedWithdrawalBundleHeightResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getLatestFailedWithdrawalBundleHeightResponseDescriptor =
    $convert.base64Decode('Ci1HZXRMYXRlc3RGYWlsZWRXaXRoZHJhd2FsQnVuZGxlSGVpZ2h0UmVzcG9uc2USFgoGaGVpZ2'
        'h0GAEgASgDUgZoZWlnaHQ=');

@$core.Deprecated('Use generateMnemonicRequestDescriptor instead')
const GenerateMnemonicRequest$json = {
  '1': 'GenerateMnemonicRequest',
};

/// Descriptor for `GenerateMnemonicRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List generateMnemonicRequestDescriptor =
    $convert.base64Decode('ChdHZW5lcmF0ZU1uZW1vbmljUmVxdWVzdA==');

@$core.Deprecated('Use generateMnemonicResponseDescriptor instead')
const GenerateMnemonicResponse$json = {
  '1': 'GenerateMnemonicResponse',
  '2': [
    {'1': 'mnemonic', '3': 1, '4': 1, '5': 9, '10': 'mnemonic'},
  ],
};

/// Descriptor for `GenerateMnemonicResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List generateMnemonicResponseDescriptor =
    $convert.base64Decode('ChhHZW5lcmF0ZU1uZW1vbmljUmVzcG9uc2USGgoIbW5lbW9uaWMYASABKAlSCG1uZW1vbmlj');

@$core.Deprecated('Use setSeedFromMnemonicRequestDescriptor instead')
const SetSeedFromMnemonicRequest$json = {
  '1': 'SetSeedFromMnemonicRequest',
  '2': [
    {'1': 'mnemonic', '3': 1, '4': 1, '5': 9, '10': 'mnemonic'},
  ],
};

/// Descriptor for `SetSeedFromMnemonicRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setSeedFromMnemonicRequestDescriptor =
    $convert.base64Decode('ChpTZXRTZWVkRnJvbU1uZW1vbmljUmVxdWVzdBIaCghtbmVtb25pYxgBIAEoCVIIbW5lbW9uaW'
        'M=');

@$core.Deprecated('Use setSeedFromMnemonicResponseDescriptor instead')
const SetSeedFromMnemonicResponse$json = {
  '1': 'SetSeedFromMnemonicResponse',
};

/// Descriptor for `SetSeedFromMnemonicResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setSeedFromMnemonicResponseDescriptor =
    $convert.base64Decode('ChtTZXRTZWVkRnJvbU1uZW1vbmljUmVzcG9uc2U=');

@$core.Deprecated('Use callRawRequestDescriptor instead')
const CallRawRequest$json = {
  '1': 'CallRawRequest',
  '2': [
    {'1': 'method', '3': 1, '4': 1, '5': 9, '10': 'method'},
    {'1': 'params_json', '3': 2, '4': 1, '5': 9, '10': 'paramsJson'},
  ],
};

/// Descriptor for `CallRawRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List callRawRequestDescriptor =
    $convert.base64Decode('Cg5DYWxsUmF3UmVxdWVzdBIWCgZtZXRob2QYASABKAlSBm1ldGhvZBIfCgtwYXJhbXNfanNvbh'
        'gCIAEoCVIKcGFyYW1zSnNvbg==');

@$core.Deprecated('Use callRawResponseDescriptor instead')
const CallRawResponse$json = {
  '1': 'CallRawResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `CallRawResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List callRawResponseDescriptor =
    $convert.base64Decode('Cg9DYWxsUmF3UmVzcG9uc2USHwoLcmVzdWx0X2pzb24YASABKAlSCnJlc3VsdEpzb24=');

@$core.Deprecated('Use refreshWalletRequestDescriptor instead')
const RefreshWalletRequest$json = {
  '1': 'RefreshWalletRequest',
};

/// Descriptor for `RefreshWalletRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List refreshWalletRequestDescriptor = $convert.base64Decode('ChRSZWZyZXNoV2FsbGV0UmVxdWVzdA==');

@$core.Deprecated('Use refreshWalletResponseDescriptor instead')
const RefreshWalletResponse$json = {
  '1': 'RefreshWalletResponse',
};

/// Descriptor for `RefreshWalletResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List refreshWalletResponseDescriptor = $convert.base64Decode('ChVSZWZyZXNoV2FsbGV0UmVzcG9uc2U=');

@$core.Deprecated('Use getTransactionRequestDescriptor instead')
const GetTransactionRequest$json = {
  '1': 'GetTransactionRequest',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `GetTransactionRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getTransactionRequestDescriptor =
    $convert.base64Decode('ChVHZXRUcmFuc2FjdGlvblJlcXVlc3QSEgoEdHhpZBgBIAEoCVIEdHhpZA==');

@$core.Deprecated('Use getTransactionResponseDescriptor instead')
const GetTransactionResponse$json = {
  '1': 'GetTransactionResponse',
  '2': [
    {'1': 'transaction_json', '3': 1, '4': 1, '5': 9, '10': 'transactionJson'},
  ],
};

/// Descriptor for `GetTransactionResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getTransactionResponseDescriptor =
    $convert.base64Decode('ChZHZXRUcmFuc2FjdGlvblJlc3BvbnNlEikKEHRyYW5zYWN0aW9uX2pzb24YASABKAlSD3RyYW'
        '5zYWN0aW9uSnNvbg==');

@$core.Deprecated('Use getTransactionInfoRequestDescriptor instead')
const GetTransactionInfoRequest$json = {
  '1': 'GetTransactionInfoRequest',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `GetTransactionInfoRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getTransactionInfoRequestDescriptor =
    $convert.base64Decode('ChlHZXRUcmFuc2FjdGlvbkluZm9SZXF1ZXN0EhIKBHR4aWQYASABKAlSBHR4aWQ=');

@$core.Deprecated('Use getTransactionInfoResponseDescriptor instead')
const GetTransactionInfoResponse$json = {
  '1': 'GetTransactionInfoResponse',
  '2': [
    {'1': 'transaction_info_json', '3': 1, '4': 1, '5': 9, '10': 'transactionInfoJson'},
  ],
};

/// Descriptor for `GetTransactionInfoResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getTransactionInfoResponseDescriptor =
    $convert.base64Decode('ChpHZXRUcmFuc2FjdGlvbkluZm9SZXNwb25zZRIyChV0cmFuc2FjdGlvbl9pbmZvX2pzb24YAS'
        'ABKAlSE3RyYW5zYWN0aW9uSW5mb0pzb24=');

@$core.Deprecated('Use getWalletAddressesRequestDescriptor instead')
const GetWalletAddressesRequest$json = {
  '1': 'GetWalletAddressesRequest',
};

/// Descriptor for `GetWalletAddressesRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getWalletAddressesRequestDescriptor =
    $convert.base64Decode('ChlHZXRXYWxsZXRBZGRyZXNzZXNSZXF1ZXN0');

@$core.Deprecated('Use getWalletAddressesResponseDescriptor instead')
const GetWalletAddressesResponse$json = {
  '1': 'GetWalletAddressesResponse',
  '2': [
    {'1': 'addresses', '3': 1, '4': 3, '5': 9, '10': 'addresses'},
  ],
};

/// Descriptor for `GetWalletAddressesResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getWalletAddressesResponseDescriptor =
    $convert.base64Decode('ChpHZXRXYWxsZXRBZGRyZXNzZXNSZXNwb25zZRIcCglhZGRyZXNzZXMYASADKAlSCWFkZHJlc3'
        'Nlcw==');

@$core.Deprecated('Use myUtxosRequestDescriptor instead')
const MyUtxosRequest$json = {
  '1': 'MyUtxosRequest',
};

/// Descriptor for `MyUtxosRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List myUtxosRequestDescriptor = $convert.base64Decode('Cg5NeVV0eG9zUmVxdWVzdA==');

@$core.Deprecated('Use myUtxosResponseDescriptor instead')
const MyUtxosResponse$json = {
  '1': 'MyUtxosResponse',
  '2': [
    {'1': 'utxos_json', '3': 1, '4': 1, '5': 9, '10': 'utxosJson'},
  ],
};

/// Descriptor for `MyUtxosResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List myUtxosResponseDescriptor =
    $convert.base64Decode('Cg9NeVV0eG9zUmVzcG9uc2USHQoKdXR4b3NfanNvbhgBIAEoCVIJdXR4b3NKc29u');

@$core.Deprecated('Use myUnconfirmedUtxosRequestDescriptor instead')
const MyUnconfirmedUtxosRequest$json = {
  '1': 'MyUnconfirmedUtxosRequest',
};

/// Descriptor for `MyUnconfirmedUtxosRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List myUnconfirmedUtxosRequestDescriptor =
    $convert.base64Decode('ChlNeVVuY29uZmlybWVkVXR4b3NSZXF1ZXN0');

@$core.Deprecated('Use myUnconfirmedUtxosResponseDescriptor instead')
const MyUnconfirmedUtxosResponse$json = {
  '1': 'MyUnconfirmedUtxosResponse',
  '2': [
    {'1': 'utxos_json', '3': 1, '4': 1, '5': 9, '10': 'utxosJson'},
  ],
};

/// Descriptor for `MyUnconfirmedUtxosResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List myUnconfirmedUtxosResponseDescriptor =
    $convert.base64Decode('ChpNeVVuY29uZmlybWVkVXR4b3NSZXNwb25zZRIdCgp1dHhvc19qc29uGAEgASgJUgl1dHhvc0'
        'pzb24=');

@$core.Deprecated('Use calculateInitialLiquidityRequestDescriptor instead')
const CalculateInitialLiquidityRequest$json = {
  '1': 'CalculateInitialLiquidityRequest',
  '2': [
    {'1': 'beta', '3': 1, '4': 1, '5': 1, '10': 'beta'},
    {'1': 'num_outcomes', '3': 2, '4': 1, '5': 5, '9': 0, '10': 'numOutcomes', '17': true},
    {'1': 'dimensions', '3': 3, '4': 1, '5': 9, '9': 1, '10': 'dimensions', '17': true},
  ],
  '8': [
    {'1': '_num_outcomes'},
    {'1': '_dimensions'},
  ],
};

/// Descriptor for `CalculateInitialLiquidityRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List calculateInitialLiquidityRequestDescriptor =
    $convert.base64Decode('CiBDYWxjdWxhdGVJbml0aWFsTGlxdWlkaXR5UmVxdWVzdBISCgRiZXRhGAEgASgBUgRiZXRhEi'
        'YKDG51bV9vdXRjb21lcxgCIAEoBUgAUgtudW1PdXRjb21lc4gBARIjCgpkaW1lbnNpb25zGAMg'
        'ASgJSAFSCmRpbWVuc2lvbnOIAQFCDwoNX251bV9vdXRjb21lc0INCgtfZGltZW5zaW9ucw==');

@$core.Deprecated('Use calculateInitialLiquidityResponseDescriptor instead')
const CalculateInitialLiquidityResponse$json = {
  '1': 'CalculateInitialLiquidityResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `CalculateInitialLiquidityResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List calculateInitialLiquidityResponseDescriptor =
    $convert.base64Decode('CiFDYWxjdWxhdGVJbml0aWFsTGlxdWlkaXR5UmVzcG9uc2USHwoLcmVzdWx0X2pzb24YASABKA'
        'lSCnJlc3VsdEpzb24=');

@$core.Deprecated('Use marketCreateRequestDescriptor instead')
const MarketCreateRequest$json = {
  '1': 'MarketCreateRequest',
  '2': [
    {'1': 'title', '3': 1, '4': 1, '5': 9, '10': 'title'},
    {'1': 'description', '3': 2, '4': 1, '5': 9, '10': 'description'},
    {'1': 'dimensions', '3': 3, '4': 1, '5': 9, '10': 'dimensions'},
    {'1': 'beta', '3': 5, '4': 1, '5': 1, '9': 0, '10': 'beta', '17': true},
    {'1': 'initial_liquidity', '3': 6, '4': 1, '5': 3, '9': 1, '10': 'initialLiquidity', '17': true},
    {'1': 'trading_fee', '3': 7, '4': 1, '5': 1, '9': 2, '10': 'tradingFee', '17': true},
    {'1': 'tags', '3': 8, '4': 3, '5': 9, '10': 'tags'},
    {'1': 'category_txids', '3': 9, '4': 3, '5': 9, '10': 'categoryTxids'},
    {'1': 'residual_names', '3': 10, '4': 3, '5': 9, '10': 'residualNames'},
    {'1': 'max_listing_fee_sats', '3': 11, '4': 1, '5': 3, '9': 3, '10': 'maxListingFeeSats', '17': true},
    {'1': 'fee_rate', '3': 12, '4': 1, '5': 3, '9': 4, '10': 'feeRate', '17': true},
  ],
  '8': [
    {'1': '_beta'},
    {'1': '_initial_liquidity'},
    {'1': '_trading_fee'},
    {'1': '_max_listing_fee_sats'},
    {'1': '_fee_rate'},
  ],
  '9': [
    {'1': 4, '2': 5},
  ],
};

/// Descriptor for `MarketCreateRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketCreateRequestDescriptor =
    $convert.base64Decode('ChNNYXJrZXRDcmVhdGVSZXF1ZXN0EhQKBXRpdGxlGAEgASgJUgV0aXRsZRIgCgtkZXNjcmlwdG'
        'lvbhgCIAEoCVILZGVzY3JpcHRpb24SHgoKZGltZW5zaW9ucxgDIAEoCVIKZGltZW5zaW9ucxIX'
        'CgRiZXRhGAUgASgBSABSBGJldGGIAQESMAoRaW5pdGlhbF9saXF1aWRpdHkYBiABKANIAVIQaW'
        '5pdGlhbExpcXVpZGl0eYgBARIkCgt0cmFkaW5nX2ZlZRgHIAEoAUgCUgp0cmFkaW5nRmVliAEB'
        'EhIKBHRhZ3MYCCADKAlSBHRhZ3MSJQoOY2F0ZWdvcnlfdHhpZHMYCSADKAlSDWNhdGVnb3J5VH'
        'hpZHMSJQoOcmVzaWR1YWxfbmFtZXMYCiADKAlSDXJlc2lkdWFsTmFtZXMSNAoUbWF4X2xpc3Rp'
        'bmdfZmVlX3NhdHMYCyABKANIA1IRbWF4TGlzdGluZ0ZlZVNhdHOIAQESHgoIZmVlX3JhdGUYDC'
        'ABKANIBFIHZmVlUmF0ZYgBAUIHCgVfYmV0YUIUChJfaW5pdGlhbF9saXF1aWRpdHlCDgoMX3Ry'
        'YWRpbmdfZmVlQhcKFV9tYXhfbGlzdGluZ19mZWVfc2F0c0ILCglfZmVlX3JhdGVKBAgEEAU=');

@$core.Deprecated('Use marketCreateResponseDescriptor instead')
const MarketCreateResponse$json = {
  '1': 'MarketCreateResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `MarketCreateResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketCreateResponseDescriptor =
    $convert.base64Decode('ChRNYXJrZXRDcmVhdGVSZXNwb25zZRISCgR0eGlkGAEgASgJUgR0eGlk');

@$core.Deprecated('Use marketListRequestDescriptor instead')
const MarketListRequest$json = {
  '1': 'MarketListRequest',
};

/// Descriptor for `MarketListRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketListRequestDescriptor = $convert.base64Decode('ChFNYXJrZXRMaXN0UmVxdWVzdA==');

@$core.Deprecated('Use marketListResponseDescriptor instead')
const MarketListResponse$json = {
  '1': 'MarketListResponse',
  '2': [
    {'1': 'markets_json', '3': 1, '4': 1, '5': 9, '10': 'marketsJson'},
  ],
};

/// Descriptor for `MarketListResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketListResponseDescriptor =
    $convert.base64Decode('ChJNYXJrZXRMaXN0UmVzcG9uc2USIQoMbWFya2V0c19qc29uGAEgASgJUgttYXJrZXRzSnNvbg'
        '==');

@$core.Deprecated('Use marketGetRequestDescriptor instead')
const MarketGetRequest$json = {
  '1': 'MarketGetRequest',
  '2': [
    {'1': 'market_id', '3': 1, '4': 1, '5': 9, '10': 'marketId'},
  ],
};

/// Descriptor for `MarketGetRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketGetRequestDescriptor =
    $convert.base64Decode('ChBNYXJrZXRHZXRSZXF1ZXN0EhsKCW1hcmtldF9pZBgBIAEoCVIIbWFya2V0SWQ=');

@$core.Deprecated('Use marketGetResponseDescriptor instead')
const MarketGetResponse$json = {
  '1': 'MarketGetResponse',
  '2': [
    {'1': 'market_json', '3': 1, '4': 1, '5': 9, '10': 'marketJson'},
  ],
};

/// Descriptor for `MarketGetResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketGetResponseDescriptor =
    $convert.base64Decode('ChFNYXJrZXRHZXRSZXNwb25zZRIfCgttYXJrZXRfanNvbhgBIAEoCVIKbWFya2V0SnNvbg==');

@$core.Deprecated('Use marketBuyRequestDescriptor instead')
const MarketBuyRequest$json = {
  '1': 'MarketBuyRequest',
  '2': [
    {'1': 'market_id', '3': 1, '4': 1, '5': 9, '10': 'marketId'},
    {'1': 'outcome_index', '3': 2, '4': 1, '5': 5, '10': 'outcomeIndex'},
    {'1': 'shares_amount', '3': 3, '4': 1, '5': 1, '10': 'sharesAmount'},
    {'1': 'dry_run', '3': 4, '4': 1, '5': 8, '9': 0, '10': 'dryRun', '17': true},
    {'1': 'max_cost', '3': 6, '4': 1, '5': 3, '9': 1, '10': 'maxCost', '17': true},
  ],
  '8': [
    {'1': '_dry_run'},
    {'1': '_max_cost'},
  ],
  '9': [
    {'1': 5, '2': 6},
  ],
};

/// Descriptor for `MarketBuyRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketBuyRequestDescriptor =
    $convert.base64Decode('ChBNYXJrZXRCdXlSZXF1ZXN0EhsKCW1hcmtldF9pZBgBIAEoCVIIbWFya2V0SWQSIwoNb3V0Y2'
        '9tZV9pbmRleBgCIAEoBVIMb3V0Y29tZUluZGV4EiMKDXNoYXJlc19hbW91bnQYAyABKAFSDHNo'
        'YXJlc0Ftb3VudBIcCgdkcnlfcnVuGAQgASgISABSBmRyeVJ1bogBARIeCghtYXhfY29zdBgGIA'
        'EoA0gBUgdtYXhDb3N0iAEBQgoKCF9kcnlfcnVuQgsKCV9tYXhfY29zdEoECAUQBg==');

@$core.Deprecated('Use marketBuyResponseDescriptor instead')
const MarketBuyResponse$json = {
  '1': 'MarketBuyResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `MarketBuyResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketBuyResponseDescriptor =
    $convert.base64Decode('ChFNYXJrZXRCdXlSZXNwb25zZRIfCgtyZXN1bHRfanNvbhgBIAEoCVIKcmVzdWx0SnNvbg==');

@$core.Deprecated('Use marketSellRequestDescriptor instead')
const MarketSellRequest$json = {
  '1': 'MarketSellRequest',
  '2': [
    {'1': 'market_id', '3': 1, '4': 1, '5': 9, '10': 'marketId'},
    {'1': 'outcome_index', '3': 2, '4': 1, '5': 5, '10': 'outcomeIndex'},
    {'1': 'shares_amount', '3': 3, '4': 1, '5': 3, '10': 'sharesAmount'},
    {'1': 'seller_address', '3': 4, '4': 1, '5': 9, '10': 'sellerAddress'},
    {'1': 'dry_run', '3': 5, '4': 1, '5': 8, '9': 0, '10': 'dryRun', '17': true},
    {'1': 'min_proceeds', '3': 7, '4': 1, '5': 3, '9': 1, '10': 'minProceeds', '17': true},
  ],
  '8': [
    {'1': '_dry_run'},
    {'1': '_min_proceeds'},
  ],
  '9': [
    {'1': 6, '2': 7},
  ],
};

/// Descriptor for `MarketSellRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketSellRequestDescriptor =
    $convert.base64Decode('ChFNYXJrZXRTZWxsUmVxdWVzdBIbCgltYXJrZXRfaWQYASABKAlSCG1hcmtldElkEiMKDW91dG'
        'NvbWVfaW5kZXgYAiABKAVSDG91dGNvbWVJbmRleBIjCg1zaGFyZXNfYW1vdW50GAMgASgDUgxz'
        'aGFyZXNBbW91bnQSJQoOc2VsbGVyX2FkZHJlc3MYBCABKAlSDXNlbGxlckFkZHJlc3MSHAoHZH'
        'J5X3J1bhgFIAEoCEgAUgZkcnlSdW6IAQESJgoMbWluX3Byb2NlZWRzGAcgASgDSAFSC21pblBy'
        'b2NlZWRziAEBQgoKCF9kcnlfcnVuQg8KDV9taW5fcHJvY2VlZHNKBAgGEAc=');

@$core.Deprecated('Use marketSellResponseDescriptor instead')
const MarketSellResponse$json = {
  '1': 'MarketSellResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `MarketSellResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketSellResponseDescriptor =
    $convert.base64Decode('ChJNYXJrZXRTZWxsUmVzcG9uc2USHwoLcmVzdWx0X2pzb24YASABKAlSCnJlc3VsdEpzb24=');

@$core.Deprecated('Use marketBuyPreviewRequestDescriptor instead')
const MarketBuyPreviewRequest$json = {
  '1': 'MarketBuyPreviewRequest',
  '2': [
    {'1': 'market_id', '3': 1, '4': 1, '5': 9, '10': 'marketId'},
    {'1': 'outcome_index', '3': 2, '4': 1, '5': 5, '10': 'outcomeIndex'},
    {'1': 'shares_amount', '3': 3, '4': 1, '5': 3, '10': 'sharesAmount'},
  ],
};

/// Descriptor for `MarketBuyPreviewRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketBuyPreviewRequestDescriptor =
    $convert.base64Decode('ChdNYXJrZXRCdXlQcmV2aWV3UmVxdWVzdBIbCgltYXJrZXRfaWQYASABKAlSCG1hcmtldElkEi'
        'MKDW91dGNvbWVfaW5kZXgYAiABKAVSDG91dGNvbWVJbmRleBIjCg1zaGFyZXNfYW1vdW50GAMg'
        'ASgDUgxzaGFyZXNBbW91bnQ=');

@$core.Deprecated('Use marketBuyPreviewResponseDescriptor instead')
const MarketBuyPreviewResponse$json = {
  '1': 'MarketBuyPreviewResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `MarketBuyPreviewResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketBuyPreviewResponseDescriptor =
    $convert.base64Decode('ChhNYXJrZXRCdXlQcmV2aWV3UmVzcG9uc2USHwoLcmVzdWx0X2pzb24YASABKAlSCnJlc3VsdE'
        'pzb24=');

@$core.Deprecated('Use marketSellPreviewRequestDescriptor instead')
const MarketSellPreviewRequest$json = {
  '1': 'MarketSellPreviewRequest',
  '2': [
    {'1': 'market_id', '3': 1, '4': 1, '5': 9, '10': 'marketId'},
    {'1': 'outcome_index', '3': 2, '4': 1, '5': 5, '10': 'outcomeIndex'},
    {'1': 'shares_amount', '3': 3, '4': 1, '5': 3, '10': 'sharesAmount'},
    {'1': 'seller_address', '3': 4, '4': 1, '5': 9, '10': 'sellerAddress'},
  ],
};

/// Descriptor for `MarketSellPreviewRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketSellPreviewRequestDescriptor =
    $convert.base64Decode('ChhNYXJrZXRTZWxsUHJldmlld1JlcXVlc3QSGwoJbWFya2V0X2lkGAEgASgJUghtYXJrZXRJZB'
        'IjCg1vdXRjb21lX2luZGV4GAIgASgFUgxvdXRjb21lSW5kZXgSIwoNc2hhcmVzX2Ftb3VudBgD'
        'IAEoA1IMc2hhcmVzQW1vdW50EiUKDnNlbGxlcl9hZGRyZXNzGAQgASgJUg1zZWxsZXJBZGRyZX'
        'Nz');

@$core.Deprecated('Use marketSellPreviewResponseDescriptor instead')
const MarketSellPreviewResponse$json = {
  '1': 'MarketSellPreviewResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `MarketSellPreviewResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketSellPreviewResponseDescriptor =
    $convert.base64Decode('ChlNYXJrZXRTZWxsUHJldmlld1Jlc3BvbnNlEh8KC3Jlc3VsdF9qc29uGAEgASgJUgpyZXN1bH'
        'RKc29u');

@$core.Deprecated('Use marketPriceHistoryRequestDescriptor instead')
const MarketPriceHistoryRequest$json = {
  '1': 'MarketPriceHistoryRequest',
  '2': [
    {'1': 'market_id', '3': 1, '4': 1, '5': 9, '10': 'marketId'},
  ],
};

/// Descriptor for `MarketPriceHistoryRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketPriceHistoryRequestDescriptor =
    $convert.base64Decode('ChlNYXJrZXRQcmljZUhpc3RvcnlSZXF1ZXN0EhsKCW1hcmtldF9pZBgBIAEoCVIIbWFya2V0SW'
        'Q=');

@$core.Deprecated('Use marketPriceHistoryResponseDescriptor instead')
const MarketPriceHistoryResponse$json = {
  '1': 'MarketPriceHistoryResponse',
  '2': [
    {'1': 'points_json', '3': 1, '4': 1, '5': 9, '10': 'pointsJson'},
  ],
};

/// Descriptor for `MarketPriceHistoryResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketPriceHistoryResponseDescriptor =
    $convert.base64Decode('ChpNYXJrZXRQcmljZUhpc3RvcnlSZXNwb25zZRIfCgtwb2ludHNfanNvbhgBIAEoCVIKcG9pbn'
        'RzSnNvbg==');

@$core.Deprecated('Use marketPositionsRequestDescriptor instead')
const MarketPositionsRequest$json = {
  '1': 'MarketPositionsRequest',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '9': 0, '10': 'address', '17': true},
    {'1': 'market_id', '3': 2, '4': 1, '5': 9, '9': 1, '10': 'marketId', '17': true},
  ],
  '8': [
    {'1': '_address'},
    {'1': '_market_id'},
  ],
};

/// Descriptor for `MarketPositionsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketPositionsRequestDescriptor =
    $convert.base64Decode('ChZNYXJrZXRQb3NpdGlvbnNSZXF1ZXN0Eh0KB2FkZHJlc3MYASABKAlIAFIHYWRkcmVzc4gBAR'
        'IgCgltYXJrZXRfaWQYAiABKAlIAVIIbWFya2V0SWSIAQFCCgoIX2FkZHJlc3NCDAoKX21hcmtl'
        'dF9pZA==');

@$core.Deprecated('Use marketPositionsResponseDescriptor instead')
const MarketPositionsResponse$json = {
  '1': 'MarketPositionsResponse',
  '2': [
    {'1': 'positions_json', '3': 1, '4': 1, '5': 9, '10': 'positionsJson'},
  ],
};

/// Descriptor for `MarketPositionsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketPositionsResponseDescriptor =
    $convert.base64Decode('ChdNYXJrZXRQb3NpdGlvbnNSZXNwb25zZRIlCg5wb3NpdGlvbnNfanNvbhgBIAEoCVINcG9zaX'
        'Rpb25zSnNvbg==');

@$core.Deprecated('Use marketAmplifyBetaRequestDescriptor instead')
const MarketAmplifyBetaRequest$json = {
  '1': 'MarketAmplifyBetaRequest',
  '2': [
    {'1': 'market_id', '3': 1, '4': 1, '5': 9, '10': 'marketId'},
    {'1': 'amount_sats', '3': 2, '4': 1, '5': 3, '10': 'amountSats'},
  ],
};

/// Descriptor for `MarketAmplifyBetaRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketAmplifyBetaRequestDescriptor =
    $convert.base64Decode('ChhNYXJrZXRBbXBsaWZ5QmV0YVJlcXVlc3QSGwoJbWFya2V0X2lkGAEgASgJUghtYXJrZXRJZB'
        'IfCgthbW91bnRfc2F0cxgCIAEoA1IKYW1vdW50U2F0cw==');

@$core.Deprecated('Use marketAmplifyBetaResponseDescriptor instead')
const MarketAmplifyBetaResponse$json = {
  '1': 'MarketAmplifyBetaResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `MarketAmplifyBetaResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List marketAmplifyBetaResponseDescriptor =
    $convert.base64Decode('ChlNYXJrZXRBbXBsaWZ5QmV0YVJlc3BvbnNlEhIKBHR4aWQYASABKAlSBHR4aWQ=');

@$core.Deprecated('Use slotStatusRequestDescriptor instead')
const SlotStatusRequest$json = {
  '1': 'SlotStatusRequest',
};

/// Descriptor for `SlotStatusRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List slotStatusRequestDescriptor = $convert.base64Decode('ChFTbG90U3RhdHVzUmVxdWVzdA==');

@$core.Deprecated('Use slotStatusResponseDescriptor instead')
const SlotStatusResponse$json = {
  '1': 'SlotStatusResponse',
  '2': [
    {'1': 'status_json', '3': 1, '4': 1, '5': 9, '10': 'statusJson'},
  ],
};

/// Descriptor for `SlotStatusResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List slotStatusResponseDescriptor =
    $convert.base64Decode('ChJTbG90U3RhdHVzUmVzcG9uc2USHwoLc3RhdHVzX2pzb24YASABKAlSCnN0YXR1c0pzb24=');

@$core.Deprecated('Use slotListRequestDescriptor instead')
const SlotListRequest$json = {
  '1': 'SlotListRequest',
  '2': [
    {'1': 'period', '3': 1, '4': 1, '5': 5, '9': 0, '10': 'period', '17': true},
    {'1': 'status', '3': 2, '4': 1, '5': 9, '9': 1, '10': 'status', '17': true},
  ],
  '8': [
    {'1': '_period'},
    {'1': '_status'},
  ],
};

/// Descriptor for `SlotListRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List slotListRequestDescriptor =
    $convert.base64Decode('Cg9TbG90TGlzdFJlcXVlc3QSGwoGcGVyaW9kGAEgASgFSABSBnBlcmlvZIgBARIbCgZzdGF0dX'
        'MYAiABKAlIAVIGc3RhdHVziAEBQgkKB19wZXJpb2RCCQoHX3N0YXR1cw==');

@$core.Deprecated('Use slotListResponseDescriptor instead')
const SlotListResponse$json = {
  '1': 'SlotListResponse',
  '2': [
    {'1': 'slots_json', '3': 1, '4': 1, '5': 9, '10': 'slotsJson'},
  ],
};

/// Descriptor for `SlotListResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List slotListResponseDescriptor =
    $convert.base64Decode('ChBTbG90TGlzdFJlc3BvbnNlEh0KCnNsb3RzX2pzb24YASABKAlSCXNsb3RzSnNvbg==');

@$core.Deprecated('Use slotGetRequestDescriptor instead')
const SlotGetRequest$json = {
  '1': 'SlotGetRequest',
  '2': [
    {'1': 'slot_id', '3': 1, '4': 1, '5': 9, '10': 'slotId'},
  ],
};

/// Descriptor for `SlotGetRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List slotGetRequestDescriptor =
    $convert.base64Decode('Cg5TbG90R2V0UmVxdWVzdBIXCgdzbG90X2lkGAEgASgJUgZzbG90SWQ=');

@$core.Deprecated('Use slotGetResponseDescriptor instead')
const SlotGetResponse$json = {
  '1': 'SlotGetResponse',
  '2': [
    {'1': 'slot_json', '3': 1, '4': 1, '5': 9, '10': 'slotJson'},
  ],
};

/// Descriptor for `SlotGetResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List slotGetResponseDescriptor =
    $convert.base64Decode('Cg9TbG90R2V0UmVzcG9uc2USGwoJc2xvdF9qc29uGAEgASgJUghzbG90SnNvbg==');

@$core.Deprecated('Use slotClaimRequestDescriptor instead')
const SlotClaimRequest$json = {
  '1': 'SlotClaimRequest',
  '2': [
    {'1': 'period_index', '3': 2, '4': 1, '5': 5, '10': 'periodIndex'},
    {'1': 'slot_index', '3': 3, '4': 1, '5': 5, '10': 'slotIndex'},
    {'1': 'question', '3': 4, '4': 1, '5': 9, '10': 'question'},
    {'1': 'is_standard', '3': 5, '4': 1, '5': 8, '10': 'isStandard'},
    {'1': 'is_scaled', '3': 6, '4': 1, '5': 8, '9': 0, '10': 'isScaled', '17': true},
    {'1': 'min', '3': 7, '4': 1, '5': 5, '9': 1, '10': 'min', '17': true},
    {'1': 'max', '3': 8, '4': 1, '5': 5, '9': 2, '10': 'max', '17': true},
    {'1': 'fee_rate', '3': 9, '4': 1, '5': 3, '9': 3, '10': 'feeRate', '17': true},
  ],
  '8': [
    {'1': '_is_scaled'},
    {'1': '_min'},
    {'1': '_max'},
    {'1': '_fee_rate'},
  ],
  '9': [
    {'1': 1, '2': 2},
  ],
};

/// Descriptor for `SlotClaimRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List slotClaimRequestDescriptor =
    $convert.base64Decode('ChBTbG90Q2xhaW1SZXF1ZXN0EiEKDHBlcmlvZF9pbmRleBgCIAEoBVILcGVyaW9kSW5kZXgSHQ'
        'oKc2xvdF9pbmRleBgDIAEoBVIJc2xvdEluZGV4EhoKCHF1ZXN0aW9uGAQgASgJUghxdWVzdGlv'
        'bhIfCgtpc19zdGFuZGFyZBgFIAEoCFIKaXNTdGFuZGFyZBIgCglpc19zY2FsZWQYBiABKAhIAF'
        'IIaXNTY2FsZWSIAQESFQoDbWluGAcgASgFSAFSA21pbogBARIVCgNtYXgYCCABKAVIAlIDbWF4'
        'iAEBEh4KCGZlZV9yYXRlGAkgASgDSANSB2ZlZVJhdGWIAQFCDAoKX2lzX3NjYWxlZEIGCgRfbW'
        'luQgYKBF9tYXhCCwoJX2ZlZV9yYXRlSgQIARAC');

@$core.Deprecated('Use slotClaimResponseDescriptor instead')
const SlotClaimResponse$json = {
  '1': 'SlotClaimResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `SlotClaimResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List slotClaimResponseDescriptor =
    $convert.base64Decode('ChFTbG90Q2xhaW1SZXNwb25zZRISCgR0eGlkGAEgASgJUgR0eGlk');

@$core.Deprecated('Use slotClaimCategoryRequestDescriptor instead')
const SlotClaimCategoryRequest$json = {
  '1': 'SlotClaimCategoryRequest',
  '2': [
    {'1': 'slots_json', '3': 1, '4': 1, '5': 9, '10': 'slotsJson'},
    {'1': 'is_standard', '3': 2, '4': 1, '5': 8, '10': 'isStandard'},
    {'1': 'fee_rate', '3': 4, '4': 1, '5': 3, '9': 0, '10': 'feeRate', '17': true},
  ],
  '8': [
    {'1': '_fee_rate'},
  ],
  '9': [
    {'1': 3, '2': 4},
  ],
};

/// Descriptor for `SlotClaimCategoryRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List slotClaimCategoryRequestDescriptor =
    $convert.base64Decode('ChhTbG90Q2xhaW1DYXRlZ29yeVJlcXVlc3QSHQoKc2xvdHNfanNvbhgBIAEoCVIJc2xvdHNKc2'
        '9uEh8KC2lzX3N0YW5kYXJkGAIgASgIUgppc1N0YW5kYXJkEh4KCGZlZV9yYXRlGAQgASgDSABS'
        'B2ZlZVJhdGWIAQFCCwoJX2ZlZV9yYXRlSgQIAxAE');

@$core.Deprecated('Use slotClaimCategoryResponseDescriptor instead')
const SlotClaimCategoryResponse$json = {
  '1': 'SlotClaimCategoryResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `SlotClaimCategoryResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List slotClaimCategoryResponseDescriptor =
    $convert.base64Decode('ChlTbG90Q2xhaW1DYXRlZ29yeVJlc3BvbnNlEhIKBHR4aWQYASABKAlSBHR4aWQ=');

@$core.Deprecated('Use getVoterAddressRequestDescriptor instead')
const GetVoterAddressRequest$json = {
  '1': 'GetVoterAddressRequest',
};

/// Descriptor for `GetVoterAddressRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getVoterAddressRequestDescriptor =
    $convert.base64Decode('ChZHZXRWb3RlckFkZHJlc3NSZXF1ZXN0');

@$core.Deprecated('Use getVoterAddressResponseDescriptor instead')
const GetVoterAddressResponse$json = {
  '1': 'GetVoterAddressResponse',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
  ],
};

/// Descriptor for `GetVoterAddressResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getVoterAddressResponseDescriptor =
    $convert.base64Decode('ChdHZXRWb3RlckFkZHJlc3NSZXNwb25zZRIYCgdhZGRyZXNzGAEgASgJUgdhZGRyZXNz');

@$core.Deprecated('Use voteVoterRequestDescriptor instead')
const VoteVoterRequest$json = {
  '1': 'VoteVoterRequest',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
  ],
};

/// Descriptor for `VoteVoterRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voteVoterRequestDescriptor =
    $convert.base64Decode('ChBWb3RlVm90ZXJSZXF1ZXN0EhgKB2FkZHJlc3MYASABKAlSB2FkZHJlc3M=');

@$core.Deprecated('Use voteVoterResponseDescriptor instead')
const VoteVoterResponse$json = {
  '1': 'VoteVoterResponse',
  '2': [
    {'1': 'voter_json', '3': 1, '4': 1, '5': 9, '10': 'voterJson'},
  ],
};

/// Descriptor for `VoteVoterResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voteVoterResponseDescriptor =
    $convert.base64Decode('ChFWb3RlVm90ZXJSZXNwb25zZRIdCgp2b3Rlcl9qc29uGAEgASgJUgl2b3Rlckpzb24=');

@$core.Deprecated('Use voterAddressesRequestDescriptor instead')
const VoterAddressesRequest$json = {
  '1': 'VoterAddressesRequest',
};

/// Descriptor for `VoterAddressesRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voterAddressesRequestDescriptor = $convert.base64Decode('ChVWb3RlckFkZHJlc3Nlc1JlcXVlc3Q=');

@$core.Deprecated('Use voterAddressesResponseDescriptor instead')
const VoterAddressesResponse$json = {
  '1': 'VoterAddressesResponse',
  '2': [
    {'1': 'voters_json', '3': 1, '4': 1, '5': 9, '10': 'votersJson'},
  ],
};

/// Descriptor for `VoterAddressesResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voterAddressesResponseDescriptor =
    $convert.base64Decode('ChZWb3RlckFkZHJlc3Nlc1Jlc3BvbnNlEh8KC3ZvdGVyc19qc29uGAEgASgJUgp2b3RlcnNKc2'
        '9u');

@$core.Deprecated('Use voteVotersRequestDescriptor instead')
const VoteVotersRequest$json = {
  '1': 'VoteVotersRequest',
};

/// Descriptor for `VoteVotersRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voteVotersRequestDescriptor = $convert.base64Decode('ChFWb3RlVm90ZXJzUmVxdWVzdA==');

@$core.Deprecated('Use voteVotersResponseDescriptor instead')
const VoteVotersResponse$json = {
  '1': 'VoteVotersResponse',
  '2': [
    {'1': 'voters_json', '3': 1, '4': 1, '5': 9, '10': 'votersJson'},
  ],
};

/// Descriptor for `VoteVotersResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voteVotersResponseDescriptor =
    $convert.base64Decode('ChJWb3RlVm90ZXJzUmVzcG9uc2USHwoLdm90ZXJzX2pzb24YASABKAlSCnZvdGVyc0pzb24=');

@$core.Deprecated('Use voteSubmitRequestDescriptor instead')
const VoteSubmitRequest$json = {
  '1': 'VoteSubmitRequest',
  '2': [
    {'1': 'votes_json', '3': 1, '4': 1, '5': 9, '10': 'votesJson'},
    {'1': 'fee_rate', '3': 3, '4': 1, '5': 3, '9': 0, '10': 'feeRate', '17': true},
    {'1': 'voter', '3': 4, '4': 1, '5': 9, '9': 1, '10': 'voter', '17': true},
  ],
  '8': [
    {'1': '_fee_rate'},
    {'1': '_voter'},
  ],
  '9': [
    {'1': 2, '2': 3},
  ],
};

/// Descriptor for `VoteSubmitRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voteSubmitRequestDescriptor =
    $convert.base64Decode('ChFWb3RlU3VibWl0UmVxdWVzdBIdCgp2b3Rlc19qc29uGAEgASgJUgl2b3Rlc0pzb24SHgoIZm'
        'VlX3JhdGUYAyABKANIAFIHZmVlUmF0ZYgBARIZCgV2b3RlchgEIAEoCUgBUgV2b3RlcogBAUIL'
        'CglfZmVlX3JhdGVCCAoGX3ZvdGVySgQIAhAD');

@$core.Deprecated('Use voteSubmitResponseDescriptor instead')
const VoteSubmitResponse$json = {
  '1': 'VoteSubmitResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `VoteSubmitResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voteSubmitResponseDescriptor =
    $convert.base64Decode('ChJWb3RlU3VibWl0UmVzcG9uc2USEgoEdHhpZBgBIAEoCVIEdHhpZA==');

@$core.Deprecated('Use voteListRequestDescriptor instead')
const VoteListRequest$json = {
  '1': 'VoteListRequest',
  '2': [
    {'1': 'voter', '3': 1, '4': 1, '5': 9, '9': 0, '10': 'voter', '17': true},
    {'1': 'decision_id', '3': 2, '4': 1, '5': 9, '9': 1, '10': 'decisionId', '17': true},
    {'1': 'period_id', '3': 3, '4': 1, '5': 5, '9': 2, '10': 'periodId', '17': true},
  ],
  '8': [
    {'1': '_voter'},
    {'1': '_decision_id'},
    {'1': '_period_id'},
  ],
};

/// Descriptor for `VoteListRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voteListRequestDescriptor =
    $convert.base64Decode('Cg9Wb3RlTGlzdFJlcXVlc3QSGQoFdm90ZXIYASABKAlIAFIFdm90ZXKIAQESJAoLZGVjaXNpb2'
        '5faWQYAiABKAlIAVIKZGVjaXNpb25JZIgBARIgCglwZXJpb2RfaWQYAyABKAVIAlIIcGVyaW9k'
        'SWSIAQFCCAoGX3ZvdGVyQg4KDF9kZWNpc2lvbl9pZEIMCgpfcGVyaW9kX2lk');

@$core.Deprecated('Use voteListResponseDescriptor instead')
const VoteListResponse$json = {
  '1': 'VoteListResponse',
  '2': [
    {'1': 'votes_json', '3': 1, '4': 1, '5': 9, '10': 'votesJson'},
  ],
};

/// Descriptor for `VoteListResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voteListResponseDescriptor =
    $convert.base64Decode('ChBWb3RlTGlzdFJlc3BvbnNlEh0KCnZvdGVzX2pzb24YASABKAlSCXZvdGVzSnNvbg==');

@$core.Deprecated('Use votePeriodRequestDescriptor instead')
const VotePeriodRequest$json = {
  '1': 'VotePeriodRequest',
  '2': [
    {'1': 'period_id', '3': 1, '4': 1, '5': 5, '9': 0, '10': 'periodId', '17': true},
  ],
  '8': [
    {'1': '_period_id'},
  ],
};

/// Descriptor for `VotePeriodRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List votePeriodRequestDescriptor =
    $convert.base64Decode('ChFWb3RlUGVyaW9kUmVxdWVzdBIgCglwZXJpb2RfaWQYASABKAVIAFIIcGVyaW9kSWSIAQFCDA'
        'oKX3BlcmlvZF9pZA==');

@$core.Deprecated('Use votePeriodResponseDescriptor instead')
const VotePeriodResponse$json = {
  '1': 'VotePeriodResponse',
  '2': [
    {'1': 'period_json', '3': 1, '4': 1, '5': 9, '10': 'periodJson'},
  ],
};

/// Descriptor for `VotePeriodResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List votePeriodResponseDescriptor =
    $convert.base64Decode('ChJWb3RlUGVyaW9kUmVzcG9uc2USHwoLcGVyaW9kX2pzb24YASABKAlSCnBlcmlvZEpzb24=');

@$core.Deprecated('Use votecoinTransferRequestDescriptor instead')
const VotecoinTransferRequest$json = {
  '1': 'VotecoinTransferRequest',
  '2': [
    {'1': 'dest', '3': 1, '4': 1, '5': 9, '10': 'dest'},
    {'1': 'memo', '3': 4, '4': 1, '5': 9, '9': 0, '10': 'memo', '17': true},
    {'1': 'votecoin_units', '3': 6, '4': 1, '5': 3, '10': 'votecoinUnits'},
    {'1': 'fee_rate', '3': 7, '4': 1, '5': 3, '9': 1, '10': 'feeRate', '17': true},
  ],
  '8': [
    {'1': '_memo'},
    {'1': '_fee_rate'},
  ],
  '9': [
    {'1': 2, '2': 3},
    {'1': 3, '2': 4},
    {'1': 5, '2': 6},
  ],
};

/// Descriptor for `VotecoinTransferRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List votecoinTransferRequestDescriptor =
    $convert.base64Decode('ChdWb3RlY29pblRyYW5zZmVyUmVxdWVzdBISCgRkZXN0GAEgASgJUgRkZXN0EhcKBG1lbW8YBC'
        'ABKAlIAFIEbWVtb4gBARIlCg52b3RlY29pbl91bml0cxgGIAEoA1INdm90ZWNvaW5Vbml0cxIe'
        'CghmZWVfcmF0ZRgHIAEoA0gBUgdmZWVSYXRliAEBQgcKBV9tZW1vQgsKCV9mZWVfcmF0ZUoECA'
        'IQA0oECAMQBEoECAUQBg==');

@$core.Deprecated('Use votecoinTransferResponseDescriptor instead')
const VotecoinTransferResponse$json = {
  '1': 'VotecoinTransferResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `VotecoinTransferResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List votecoinTransferResponseDescriptor =
    $convert.base64Decode('ChhWb3RlY29pblRyYW5zZmVyUmVzcG9uc2USEgoEdHhpZBgBIAEoCVIEdHhpZA==');

@$core.Deprecated('Use votecoinBalanceRequestDescriptor instead')
const VotecoinBalanceRequest$json = {
  '1': 'VotecoinBalanceRequest',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
  ],
};

/// Descriptor for `VotecoinBalanceRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List votecoinBalanceRequestDescriptor =
    $convert.base64Decode('ChZWb3RlY29pbkJhbGFuY2VSZXF1ZXN0EhgKB2FkZHJlc3MYASABKAlSB2FkZHJlc3M=');

@$core.Deprecated('Use votecoinBalanceResponseDescriptor instead')
const VotecoinBalanceResponse$json = {
  '1': 'VotecoinBalanceResponse',
  '2': [
    {'1': 'votecoin_units', '3': 3, '4': 1, '5': 3, '10': 'votecoinUnits'},
  ],
  '9': [
    {'1': 1, '2': 2},
    {'1': 2, '2': 3},
  ],
};

/// Descriptor for `VotecoinBalanceResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List votecoinBalanceResponseDescriptor =
    $convert.base64Decode('ChdWb3RlY29pbkJhbGFuY2VSZXNwb25zZRIlCg52b3RlY29pbl91bml0cxgDIAEoA1INdm90ZW'
        'NvaW5Vbml0c0oECAEQAkoECAIQAw==');

@$core.Deprecated('Use transferVotecoinRequestDescriptor instead')
const TransferVotecoinRequest$json = {
  '1': 'TransferVotecoinRequest',
  '2': [
    {'1': 'dest', '3': 1, '4': 1, '5': 9, '10': 'dest'},
    {'1': 'memo', '3': 4, '4': 1, '5': 9, '9': 0, '10': 'memo', '17': true},
    {'1': 'votecoin_units', '3': 6, '4': 1, '5': 3, '10': 'votecoinUnits'},
    {'1': 'fee_rate', '3': 7, '4': 1, '5': 3, '9': 1, '10': 'feeRate', '17': true},
    {'1': 'sender', '3': 8, '4': 1, '5': 9, '9': 2, '10': 'sender', '17': true},
  ],
  '8': [
    {'1': '_memo'},
    {'1': '_fee_rate'},
    {'1': '_sender'},
  ],
  '9': [
    {'1': 2, '2': 3},
    {'1': 3, '2': 4},
    {'1': 5, '2': 6},
  ],
};

/// Descriptor for `TransferVotecoinRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List transferVotecoinRequestDescriptor =
    $convert.base64Decode('ChdUcmFuc2ZlclZvdGVjb2luUmVxdWVzdBISCgRkZXN0GAEgASgJUgRkZXN0EhcKBG1lbW8YBC'
        'ABKAlIAFIEbWVtb4gBARIlCg52b3RlY29pbl91bml0cxgGIAEoA1INdm90ZWNvaW5Vbml0cxIe'
        'CghmZWVfcmF0ZRgHIAEoA0gBUgdmZWVSYXRliAEBEhsKBnNlbmRlchgIIAEoCUgCUgZzZW5kZX'
        'KIAQFCBwoFX21lbW9CCwoJX2ZlZV9yYXRlQgkKB19zZW5kZXJKBAgCEANKBAgDEARKBAgFEAY=');

@$core.Deprecated('Use transferVotecoinResponseDescriptor instead')
const TransferVotecoinResponse$json = {
  '1': 'TransferVotecoinResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `TransferVotecoinResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List transferVotecoinResponseDescriptor =
    $convert.base64Decode('ChhUcmFuc2ZlclZvdGVjb2luUmVzcG9uc2USEgoEdHhpZBgBIAEoCVIEdHhpZA==');

@$core.Deprecated('Use getNewEncryptionKeyRequestDescriptor instead')
const GetNewEncryptionKeyRequest$json = {
  '1': 'GetNewEncryptionKeyRequest',
};

/// Descriptor for `GetNewEncryptionKeyRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getNewEncryptionKeyRequestDescriptor =
    $convert.base64Decode('ChpHZXROZXdFbmNyeXB0aW9uS2V5UmVxdWVzdA==');

@$core.Deprecated('Use getNewEncryptionKeyResponseDescriptor instead')
const GetNewEncryptionKeyResponse$json = {
  '1': 'GetNewEncryptionKeyResponse',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
  ],
};

/// Descriptor for `GetNewEncryptionKeyResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getNewEncryptionKeyResponseDescriptor =
    $convert.base64Decode('ChtHZXROZXdFbmNyeXB0aW9uS2V5UmVzcG9uc2USEAoDa2V5GAEgASgJUgNrZXk=');

@$core.Deprecated('Use getNewVerifyingKeyRequestDescriptor instead')
const GetNewVerifyingKeyRequest$json = {
  '1': 'GetNewVerifyingKeyRequest',
};

/// Descriptor for `GetNewVerifyingKeyRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getNewVerifyingKeyRequestDescriptor =
    $convert.base64Decode('ChlHZXROZXdWZXJpZnlpbmdLZXlSZXF1ZXN0');

@$core.Deprecated('Use getNewVerifyingKeyResponseDescriptor instead')
const GetNewVerifyingKeyResponse$json = {
  '1': 'GetNewVerifyingKeyResponse',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
  ],
};

/// Descriptor for `GetNewVerifyingKeyResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getNewVerifyingKeyResponseDescriptor =
    $convert.base64Decode('ChpHZXROZXdWZXJpZnlpbmdLZXlSZXNwb25zZRIQCgNrZXkYASABKAlSA2tleQ==');

@$core.Deprecated('Use encryptMsgRequestDescriptor instead')
const EncryptMsgRequest$json = {
  '1': 'EncryptMsgRequest',
  '2': [
    {'1': 'msg', '3': 1, '4': 1, '5': 9, '10': 'msg'},
    {'1': 'encryption_pubkey', '3': 2, '4': 1, '5': 9, '10': 'encryptionPubkey'},
  ],
};

/// Descriptor for `EncryptMsgRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List encryptMsgRequestDescriptor =
    $convert.base64Decode('ChFFbmNyeXB0TXNnUmVxdWVzdBIQCgNtc2cYASABKAlSA21zZxIrChFlbmNyeXB0aW9uX3B1Ym'
        'tleRgCIAEoCVIQZW5jcnlwdGlvblB1YmtleQ==');

@$core.Deprecated('Use encryptMsgResponseDescriptor instead')
const EncryptMsgResponse$json = {
  '1': 'EncryptMsgResponse',
  '2': [
    {'1': 'ciphertext', '3': 1, '4': 1, '5': 9, '10': 'ciphertext'},
  ],
};

/// Descriptor for `EncryptMsgResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List encryptMsgResponseDescriptor =
    $convert.base64Decode('ChJFbmNyeXB0TXNnUmVzcG9uc2USHgoKY2lwaGVydGV4dBgBIAEoCVIKY2lwaGVydGV4dA==');

@$core.Deprecated('Use decryptMsgRequestDescriptor instead')
const DecryptMsgRequest$json = {
  '1': 'DecryptMsgRequest',
  '2': [
    {'1': 'ciphertext', '3': 1, '4': 1, '5': 9, '10': 'ciphertext'},
    {'1': 'encryption_pubkey', '3': 2, '4': 1, '5': 9, '10': 'encryptionPubkey'},
  ],
};

/// Descriptor for `DecryptMsgRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List decryptMsgRequestDescriptor =
    $convert.base64Decode('ChFEZWNyeXB0TXNnUmVxdWVzdBIeCgpjaXBoZXJ0ZXh0GAEgASgJUgpjaXBoZXJ0ZXh0EisKEW'
        'VuY3J5cHRpb25fcHVia2V5GAIgASgJUhBlbmNyeXB0aW9uUHVia2V5');

@$core.Deprecated('Use decryptMsgResponseDescriptor instead')
const DecryptMsgResponse$json = {
  '1': 'DecryptMsgResponse',
  '2': [
    {'1': 'plaintext', '3': 1, '4': 1, '5': 9, '10': 'plaintext'},
  ],
};

/// Descriptor for `DecryptMsgResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List decryptMsgResponseDescriptor =
    $convert.base64Decode('ChJEZWNyeXB0TXNnUmVzcG9uc2USHAoJcGxhaW50ZXh0GAEgASgJUglwbGFpbnRleHQ=');

@$core.Deprecated('Use signArbitraryMsgRequestDescriptor instead')
const SignArbitraryMsgRequest$json = {
  '1': 'SignArbitraryMsgRequest',
  '2': [
    {'1': 'msg', '3': 1, '4': 1, '5': 9, '10': 'msg'},
    {'1': 'verifying_key', '3': 2, '4': 1, '5': 9, '10': 'verifyingKey'},
  ],
};

/// Descriptor for `SignArbitraryMsgRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List signArbitraryMsgRequestDescriptor =
    $convert.base64Decode('ChdTaWduQXJiaXRyYXJ5TXNnUmVxdWVzdBIQCgNtc2cYASABKAlSA21zZxIjCg12ZXJpZnlpbm'
        'dfa2V5GAIgASgJUgx2ZXJpZnlpbmdLZXk=');

@$core.Deprecated('Use signArbitraryMsgResponseDescriptor instead')
const SignArbitraryMsgResponse$json = {
  '1': 'SignArbitraryMsgResponse',
  '2': [
    {'1': 'signature', '3': 1, '4': 1, '5': 9, '10': 'signature'},
  ],
};

/// Descriptor for `SignArbitraryMsgResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List signArbitraryMsgResponseDescriptor =
    $convert.base64Decode('ChhTaWduQXJiaXRyYXJ5TXNnUmVzcG9uc2USHAoJc2lnbmF0dXJlGAEgASgJUglzaWduYXR1cm'
        'U=');

@$core.Deprecated('Use signArbitraryMsgAsAddrRequestDescriptor instead')
const SignArbitraryMsgAsAddrRequest$json = {
  '1': 'SignArbitraryMsgAsAddrRequest',
  '2': [
    {'1': 'msg', '3': 1, '4': 1, '5': 9, '10': 'msg'},
    {'1': 'address', '3': 2, '4': 1, '5': 9, '10': 'address'},
  ],
};

/// Descriptor for `SignArbitraryMsgAsAddrRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List signArbitraryMsgAsAddrRequestDescriptor =
    $convert.base64Decode('Ch1TaWduQXJiaXRyYXJ5TXNnQXNBZGRyUmVxdWVzdBIQCgNtc2cYASABKAlSA21zZxIYCgdhZG'
        'RyZXNzGAIgASgJUgdhZGRyZXNz');

@$core.Deprecated('Use signArbitraryMsgAsAddrResponseDescriptor instead')
const SignArbitraryMsgAsAddrResponse$json = {
  '1': 'SignArbitraryMsgAsAddrResponse',
  '2': [
    {'1': 'verifying_key', '3': 1, '4': 1, '5': 9, '10': 'verifyingKey'},
    {'1': 'signature', '3': 2, '4': 1, '5': 9, '10': 'signature'},
  ],
};

/// Descriptor for `SignArbitraryMsgAsAddrResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List signArbitraryMsgAsAddrResponseDescriptor =
    $convert.base64Decode('Ch5TaWduQXJiaXRyYXJ5TXNnQXNBZGRyUmVzcG9uc2USIwoNdmVyaWZ5aW5nX2tleRgBIAEoCV'
        'IMdmVyaWZ5aW5nS2V5EhwKCXNpZ25hdHVyZRgCIAEoCVIJc2lnbmF0dXJl');

@$core.Deprecated('Use verifySignatureRequestDescriptor instead')
const VerifySignatureRequest$json = {
  '1': 'VerifySignatureRequest',
  '2': [
    {'1': 'msg', '3': 1, '4': 1, '5': 9, '10': 'msg'},
    {'1': 'signature', '3': 2, '4': 1, '5': 9, '10': 'signature'},
    {'1': 'verifying_key', '3': 3, '4': 1, '5': 9, '10': 'verifyingKey'},
    {'1': 'dst', '3': 4, '4': 1, '5': 9, '10': 'dst'},
  ],
};

/// Descriptor for `VerifySignatureRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List verifySignatureRequestDescriptor =
    $convert.base64Decode('ChZWZXJpZnlTaWduYXR1cmVSZXF1ZXN0EhAKA21zZxgBIAEoCVIDbXNnEhwKCXNpZ25hdHVyZR'
        'gCIAEoCVIJc2lnbmF0dXJlEiMKDXZlcmlmeWluZ19rZXkYAyABKAlSDHZlcmlmeWluZ0tleRIQ'
        'CgNkc3QYBCABKAlSA2RzdA==');

@$core.Deprecated('Use verifySignatureResponseDescriptor instead')
const VerifySignatureResponse$json = {
  '1': 'VerifySignatureResponse',
  '2': [
    {'1': 'valid', '3': 1, '4': 1, '5': 8, '10': 'valid'},
  ],
};

/// Descriptor for `VerifySignatureResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List verifySignatureResponseDescriptor =
    $convert.base64Decode('ChdWZXJpZnlTaWduYXR1cmVSZXNwb25zZRIUCgV2YWxpZBgBIAEoCFIFdmFsaWQ=');

@$core.Deprecated('Use importPrivateKeyRequestDescriptor instead')
const ImportPrivateKeyRequest$json = {
  '1': 'ImportPrivateKeyRequest',
  '2': [
    {'1': 'private_key', '3': 1, '4': 1, '5': 9, '10': 'privateKey'},
  ],
};

/// Descriptor for `ImportPrivateKeyRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List importPrivateKeyRequestDescriptor =
    $convert.base64Decode('ChdJbXBvcnRQcml2YXRlS2V5UmVxdWVzdBIfCgtwcml2YXRlX2tleRgBIAEoCVIKcHJpdmF0ZU'
        'tleQ==');

@$core.Deprecated('Use importPrivateKeyResponseDescriptor instead')
const ImportPrivateKeyResponse$json = {
  '1': 'ImportPrivateKeyResponse',
  '2': [
    {'1': 'address', '3': 1, '4': 1, '5': 9, '10': 'address'},
  ],
};

/// Descriptor for `ImportPrivateKeyResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List importPrivateKeyResponseDescriptor =
    $convert.base64Decode('ChhJbXBvcnRQcml2YXRlS2V5UmVzcG9uc2USGAoHYWRkcmVzcxgBIAEoCVIHYWRkcmVzcw==');

@$core.Deprecated('Use listOpenPeriodsRequestDescriptor instead')
const ListOpenPeriodsRequest$json = {
  '1': 'ListOpenPeriodsRequest',
};

/// Descriptor for `ListOpenPeriodsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listOpenPeriodsRequestDescriptor =
    $convert.base64Decode('ChZMaXN0T3BlblBlcmlvZHNSZXF1ZXN0');

@$core.Deprecated('Use listOpenPeriodsResponseDescriptor instead')
const ListOpenPeriodsResponse$json = {
  '1': 'ListOpenPeriodsResponse',
  '2': [
    {'1': 'periods_json', '3': 1, '4': 1, '5': 9, '10': 'periodsJson'},
  ],
};

/// Descriptor for `ListOpenPeriodsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listOpenPeriodsResponseDescriptor =
    $convert.base64Decode('ChdMaXN0T3BlblBlcmlvZHNSZXNwb25zZRIhCgxwZXJpb2RzX2pzb24YASABKAlSC3BlcmlvZH'
        'NKc29u');

@$core.Deprecated('Use voteRevealRequestDescriptor instead')
const VoteRevealRequest$json = {
  '1': 'VoteRevealRequest',
  '2': [
    {'1': 'voting_period', '3': 1, '4': 1, '5': 13, '10': 'votingPeriod'},
    {'1': 'voter', '3': 2, '4': 1, '5': 9, '9': 0, '10': 'voter', '17': true},
    {'1': 'fee_rate', '3': 3, '4': 1, '5': 3, '9': 1, '10': 'feeRate', '17': true},
  ],
  '8': [
    {'1': '_voter'},
    {'1': '_fee_rate'},
  ],
};

/// Descriptor for `VoteRevealRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voteRevealRequestDescriptor =
    $convert.base64Decode('ChFWb3RlUmV2ZWFsUmVxdWVzdBIjCg12b3RpbmdfcGVyaW9kGAEgASgNUgx2b3RpbmdQZXJpb2'
        'QSGQoFdm90ZXIYAiABKAlIAFIFdm90ZXKIAQESHgoIZmVlX3JhdGUYAyABKANIAVIHZmVlUmF0'
        'ZYgBAUIICgZfdm90ZXJCCwoJX2ZlZV9yYXRl');

@$core.Deprecated('Use voteRevealResponseDescriptor instead')
const VoteRevealResponse$json = {
  '1': 'VoteRevealResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `VoteRevealResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List voteRevealResponseDescriptor =
    $convert.base64Decode('ChJWb3RlUmV2ZWFsUmVzcG9uc2USEgoEdHhpZBgBIAEoCVIEdHhpZA==');

@$core.Deprecated('Use channelListMineRequestDescriptor instead')
const ChannelListMineRequest$json = {
  '1': 'ChannelListMineRequest',
};

/// Descriptor for `ChannelListMineRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelListMineRequestDescriptor =
    $convert.base64Decode('ChZDaGFubmVsTGlzdE1pbmVSZXF1ZXN0');

@$core.Deprecated('Use channelListMineResponseDescriptor instead')
const ChannelListMineResponse$json = {
  '1': 'ChannelListMineResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `ChannelListMineResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelListMineResponseDescriptor =
    $convert.base64Decode('ChdDaGFubmVsTGlzdE1pbmVSZXNwb25zZRIfCgtyZXN1bHRfanNvbhgBIAEoCVIKcmVzdWx0Sn'
        'Nvbg==');

@$core.Deprecated('Use channelOpenRequestDescriptor instead')
const ChannelOpenRequest$json = {
  '1': 'ChannelOpenRequest',
  '2': [
    {'1': 'market_id', '3': 1, '4': 1, '5': 9, '10': 'marketId'},
    {'1': 'parties', '3': 2, '4': 3, '5': 9, '10': 'parties'},
    {'1': 'opening_json', '3': 3, '4': 1, '5': 9, '10': 'openingJson'},
    {'1': 'window', '3': 4, '4': 1, '5': 13, '10': 'window'},
    {'1': 'fee_rate', '3': 5, '4': 1, '5': 3, '9': 0, '10': 'feeRate', '17': true},
  ],
  '8': [
    {'1': '_fee_rate'},
  ],
};

/// Descriptor for `ChannelOpenRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelOpenRequestDescriptor =
    $convert.base64Decode('ChJDaGFubmVsT3BlblJlcXVlc3QSGwoJbWFya2V0X2lkGAEgASgJUghtYXJrZXRJZBIYCgdwYX'
        'J0aWVzGAIgAygJUgdwYXJ0aWVzEiEKDG9wZW5pbmdfanNvbhgDIAEoCVILb3BlbmluZ0pzb24S'
        'FgoGd2luZG93GAQgASgNUgZ3aW5kb3cSHgoIZmVlX3JhdGUYBSABKANIAFIHZmVlUmF0ZYgBAU'
        'ILCglfZmVlX3JhdGU=');

@$core.Deprecated('Use channelOpenResponseDescriptor instead')
const ChannelOpenResponse$json = {
  '1': 'ChannelOpenResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `ChannelOpenResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelOpenResponseDescriptor =
    $convert.base64Decode('ChNDaGFubmVsT3BlblJlc3BvbnNlEh8KC3Jlc3VsdF9qc29uGAEgASgJUgpyZXN1bHRKc29u');

@$core.Deprecated('Use channelSignActorRequestDescriptor instead')
const ChannelSignActorRequest$json = {
  '1': 'ChannelSignActorRequest',
  '2': [
    {'1': 'transaction_json', '3': 1, '4': 1, '5': 9, '10': 'transactionJson'},
    {'1': 'party', '3': 2, '4': 1, '5': 9, '10': 'party'},
    {'1': 'balance_json', '3': 3, '4': 1, '5': 9, '10': 'balanceJson'},
  ],
};

/// Descriptor for `ChannelSignActorRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelSignActorRequestDescriptor =
    $convert.base64Decode('ChdDaGFubmVsU2lnbkFjdG9yUmVxdWVzdBIpChB0cmFuc2FjdGlvbl9qc29uGAEgASgJUg90cm'
        'Fuc2FjdGlvbkpzb24SFAoFcGFydHkYAiABKAlSBXBhcnR5EiEKDGJhbGFuY2VfanNvbhgDIAEo'
        'CVILYmFsYW5jZUpzb24=');

@$core.Deprecated('Use channelSignActorResponseDescriptor instead')
const ChannelSignActorResponse$json = {
  '1': 'ChannelSignActorResponse',
  '2': [
    {'1': 'proof_json', '3': 1, '4': 1, '5': 9, '10': 'proofJson'},
  ],
};

/// Descriptor for `ChannelSignActorResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelSignActorResponseDescriptor =
    $convert.base64Decode('ChhDaGFubmVsU2lnbkFjdG9yUmVzcG9uc2USHQoKcHJvb2ZfanNvbhgBIAEoCVIJcHJvb2ZKc2'
        '9u');

@$core.Deprecated('Use channelSendOpenRequestDescriptor instead')
const ChannelSendOpenRequest$json = {
  '1': 'ChannelSendOpenRequest',
  '2': [
    {'1': 'channel_id', '3': 1, '4': 1, '5': 9, '10': 'channelId'},
    {'1': 'proof_json', '3': 2, '4': 1, '5': 9, '10': 'proofJson'},
  ],
};

/// Descriptor for `ChannelSendOpenRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelSendOpenRequestDescriptor =
    $convert.base64Decode('ChZDaGFubmVsU2VuZE9wZW5SZXF1ZXN0Eh0KCmNoYW5uZWxfaWQYASABKAlSCWNoYW5uZWxJZB'
        'IdCgpwcm9vZl9qc29uGAIgASgJUglwcm9vZkpzb24=');

@$core.Deprecated('Use channelSendOpenResponseDescriptor instead')
const ChannelSendOpenResponse$json = {
  '1': 'ChannelSendOpenResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `ChannelSendOpenResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelSendOpenResponseDescriptor =
    $convert.base64Decode('ChdDaGFubmVsU2VuZE9wZW5SZXNwb25zZRISCgR0eGlkGAEgASgJUgR0eGlk');

@$core.Deprecated('Use channelForgetRequestDescriptor instead')
const ChannelForgetRequest$json = {
  '1': 'ChannelForgetRequest',
  '2': [
    {'1': 'channel_id', '3': 1, '4': 1, '5': 9, '10': 'channelId'},
  ],
};

/// Descriptor for `ChannelForgetRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelForgetRequestDescriptor =
    $convert.base64Decode('ChRDaGFubmVsRm9yZ2V0UmVxdWVzdBIdCgpjaGFubmVsX2lkGAEgASgJUgljaGFubmVsSWQ=');

@$core.Deprecated('Use channelForgetResponseDescriptor instead')
const ChannelForgetResponse$json = {
  '1': 'ChannelForgetResponse',
};

/// Descriptor for `ChannelForgetResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelForgetResponseDescriptor = $convert.base64Decode('ChVDaGFubmVsRm9yZ2V0UmVzcG9uc2U=');

@$core.Deprecated('Use channelExportRequestDescriptor instead')
const ChannelExportRequest$json = {
  '1': 'ChannelExportRequest',
};

/// Descriptor for `ChannelExportRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelExportRequestDescriptor = $convert.base64Decode('ChRDaGFubmVsRXhwb3J0UmVxdWVzdA==');

@$core.Deprecated('Use channelExportResponseDescriptor instead')
const ChannelExportResponse$json = {
  '1': 'ChannelExportResponse',
  '2': [
    {'1': 'records_json', '3': 1, '4': 1, '5': 9, '10': 'recordsJson'},
  ],
};

/// Descriptor for `ChannelExportResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelExportResponseDescriptor =
    $convert.base64Decode('ChVDaGFubmVsRXhwb3J0UmVzcG9uc2USIQoMcmVjb3Jkc19qc29uGAEgASgJUgtyZWNvcmRzSn'
        'Nvbg==');

@$core.Deprecated('Use channelImportRequestDescriptor instead')
const ChannelImportRequest$json = {
  '1': 'ChannelImportRequest',
  '2': [
    {'1': 'records_json', '3': 1, '4': 1, '5': 9, '10': 'recordsJson'},
  ],
};

/// Descriptor for `ChannelImportRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelImportRequestDescriptor =
    $convert.base64Decode('ChRDaGFubmVsSW1wb3J0UmVxdWVzdBIhCgxyZWNvcmRzX2pzb24YASABKAlSC3JlY29yZHNKc2'
        '9u');

@$core.Deprecated('Use channelImportResponseDescriptor instead')
const ChannelImportResponse$json = {
  '1': 'ChannelImportResponse',
  '2': [
    {'1': 'imported', '3': 1, '4': 1, '5': 3, '10': 'imported'},
  ],
};

/// Descriptor for `ChannelImportResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelImportResponseDescriptor =
    $convert.base64Decode('ChVDaGFubmVsSW1wb3J0UmVzcG9uc2USGgoIaW1wb3J0ZWQYASABKANSCGltcG9ydGVk');

@$core.Deprecated('Use channelProposeRequestDescriptor instead')
const ChannelProposeRequest$json = {
  '1': 'ChannelProposeRequest',
  '2': [
    {'1': 'channel_id', '3': 1, '4': 1, '5': 9, '10': 'channelId'},
    {'1': 'party', '3': 2, '4': 1, '5': 9, '10': 'party'},
    {'1': 'trade_json', '3': 3, '4': 1, '5': 9, '10': 'tradeJson'},
  ],
};

/// Descriptor for `ChannelProposeRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelProposeRequestDescriptor =
    $convert.base64Decode('ChVDaGFubmVsUHJvcG9zZVJlcXVlc3QSHQoKY2hhbm5lbF9pZBgBIAEoCVIJY2hhbm5lbElkEh'
        'QKBXBhcnR5GAIgASgJUgVwYXJ0eRIdCgp0cmFkZV9qc29uGAMgASgJUgl0cmFkZUpzb24=');

@$core.Deprecated('Use channelProposeResponseDescriptor instead')
const ChannelProposeResponse$json = {
  '1': 'ChannelProposeResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `ChannelProposeResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelProposeResponseDescriptor =
    $convert.base64Decode('ChZDaGFubmVsUHJvcG9zZVJlc3BvbnNlEh8KC3Jlc3VsdF9qc29uGAEgASgJUgpyZXN1bHRKc2'
        '9u');

@$core.Deprecated('Use channelSignRequestDescriptor instead')
const ChannelSignRequest$json = {
  '1': 'ChannelSignRequest',
  '2': [
    {'1': 'state_json', '3': 1, '4': 1, '5': 9, '10': 'stateJson'},
    {'1': 'signer', '3': 2, '4': 1, '5': 9, '10': 'signer'},
  ],
};

/// Descriptor for `ChannelSignRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelSignRequestDescriptor =
    $convert.base64Decode('ChJDaGFubmVsU2lnblJlcXVlc3QSHQoKc3RhdGVfanNvbhgBIAEoCVIJc3RhdGVKc29uEhYKBn'
        'NpZ25lchgCIAEoCVIGc2lnbmVy');

@$core.Deprecated('Use channelSignResponseDescriptor instead')
const ChannelSignResponse$json = {
  '1': 'ChannelSignResponse',
  '2': [
    {'1': 'signed_json', '3': 1, '4': 1, '5': 9, '10': 'signedJson'},
  ],
};

/// Descriptor for `ChannelSignResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelSignResponseDescriptor =
    $convert.base64Decode('ChNDaGFubmVsU2lnblJlc3BvbnNlEh8KC3NpZ25lZF9qc29uGAEgASgJUgpzaWduZWRKc29u');

@$core.Deprecated('Use channelStoreRequestDescriptor instead')
const ChannelStoreRequest$json = {
  '1': 'ChannelStoreRequest',
  '2': [
    {'1': 'signed_state_json', '3': 1, '4': 1, '5': 9, '10': 'signedStateJson'},
  ],
};

/// Descriptor for `ChannelStoreRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelStoreRequestDescriptor =
    $convert.base64Decode('ChNDaGFubmVsU3RvcmVSZXF1ZXN0EioKEXNpZ25lZF9zdGF0ZV9qc29uGAEgASgJUg9zaWduZW'
        'RTdGF0ZUpzb24=');

@$core.Deprecated('Use channelStoreResponseDescriptor instead')
const ChannelStoreResponse$json = {
  '1': 'ChannelStoreResponse',
  '2': [
    {'1': 'guilty', '3': 1, '4': 1, '5': 8, '10': 'guilty'},
  ],
};

/// Descriptor for `ChannelStoreResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelStoreResponseDescriptor =
    $convert.base64Decode('ChRDaGFubmVsU3RvcmVSZXNwb25zZRIWCgZndWlsdHkYASABKAhSBmd1aWx0eQ==');

@$core.Deprecated('Use channelCloseRequestDescriptor instead')
const ChannelCloseRequest$json = {
  '1': 'ChannelCloseRequest',
  '2': [
    {'1': 'channel_id', '3': 1, '4': 1, '5': 9, '10': 'channelId'},
    {'1': 'closer', '3': 2, '4': 1, '5': 9, '10': 'closer'},
    {'1': 'state_json', '3': 3, '4': 1, '5': 9, '9': 0, '10': 'stateJson', '17': true},
    {'1': 'accept', '3': 4, '4': 1, '5': 8, '10': 'accept'},
    {'1': 'fee_rate', '3': 5, '4': 1, '5': 3, '9': 1, '10': 'feeRate', '17': true},
  ],
  '8': [
    {'1': '_state_json'},
    {'1': '_fee_rate'},
  ],
};

/// Descriptor for `ChannelCloseRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelCloseRequestDescriptor =
    $convert.base64Decode('ChNDaGFubmVsQ2xvc2VSZXF1ZXN0Eh0KCmNoYW5uZWxfaWQYASABKAlSCWNoYW5uZWxJZBIWCg'
        'ZjbG9zZXIYAiABKAlSBmNsb3NlchIiCgpzdGF0ZV9qc29uGAMgASgJSABSCXN0YXRlSnNvbogB'
        'ARIWCgZhY2NlcHQYBCABKAhSBmFjY2VwdBIeCghmZWVfcmF0ZRgFIAEoA0gBUgdmZWVSYXRliA'
        'EBQg0KC19zdGF0ZV9qc29uQgsKCV9mZWVfcmF0ZQ==');

@$core.Deprecated('Use channelCloseResponseDescriptor instead')
const ChannelCloseResponse$json = {
  '1': 'ChannelCloseResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `ChannelCloseResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List channelCloseResponseDescriptor =
    $convert.base64Decode('ChRDaGFubmVsQ2xvc2VSZXNwb25zZRISCgR0eGlkGAEgASgJUgR0eGlk');

const $core.Map<$core.String, $core.dynamic> TruthcoinServiceBase$json = {
  '1': 'TruthcoinService',
  '2': [
    {'1': 'GetBalance', '2': '.truthcoin.v1.GetBalanceRequest', '3': '.truthcoin.v1.GetBalanceResponse'},
    {'1': 'GetBlockCount', '2': '.truthcoin.v1.GetBlockCountRequest', '3': '.truthcoin.v1.GetBlockCountResponse'},
    {'1': 'Stop', '2': '.truthcoin.v1.StopRequest', '3': '.truthcoin.v1.StopResponse'},
    {'1': 'GetNewAddress', '2': '.truthcoin.v1.GetNewAddressRequest', '3': '.truthcoin.v1.GetNewAddressResponse'},
    {'1': 'Withdraw', '2': '.truthcoin.v1.WithdrawRequest', '3': '.truthcoin.v1.WithdrawResponse'},
    {'1': 'Transfer', '2': '.truthcoin.v1.TransferRequest', '3': '.truthcoin.v1.TransferResponse'},
    {
      '1': 'GetSidechainWealth',
      '2': '.truthcoin.v1.GetSidechainWealthRequest',
      '3': '.truthcoin.v1.GetSidechainWealthResponse'
    },
    {'1': 'CreateDeposit', '2': '.truthcoin.v1.CreateDepositRequest', '3': '.truthcoin.v1.CreateDepositResponse'},
    {
      '1': 'GetPendingWithdrawalBundle',
      '2': '.truthcoin.v1.GetPendingWithdrawalBundleRequest',
      '3': '.truthcoin.v1.GetPendingWithdrawalBundleResponse'
    },
    {'1': 'ConnectPeer', '2': '.truthcoin.v1.ConnectPeerRequest', '3': '.truthcoin.v1.ConnectPeerResponse'},
    {'1': 'ListPeers', '2': '.truthcoin.v1.ListPeersRequest', '3': '.truthcoin.v1.ListPeersResponse'},
    {'1': 'Mine', '2': '.truthcoin.v1.MineRequest', '3': '.truthcoin.v1.MineResponse'},
    {'1': 'GetBlock', '2': '.truthcoin.v1.GetBlockRequest', '3': '.truthcoin.v1.GetBlockResponse'},
    {
      '1': 'GetBestMainchainBlockHash',
      '2': '.truthcoin.v1.GetBestMainchainBlockHashRequest',
      '3': '.truthcoin.v1.GetBestMainchainBlockHashResponse'
    },
    {
      '1': 'GetBestSidechainBlockHash',
      '2': '.truthcoin.v1.GetBestSidechainBlockHashRequest',
      '3': '.truthcoin.v1.GetBestSidechainBlockHashResponse'
    },
    {
      '1': 'GetBmmInclusions',
      '2': '.truthcoin.v1.GetBmmInclusionsRequest',
      '3': '.truthcoin.v1.GetBmmInclusionsResponse'
    },
    {'1': 'GetWalletUtxos', '2': '.truthcoin.v1.GetWalletUtxosRequest', '3': '.truthcoin.v1.GetWalletUtxosResponse'},
    {'1': 'GetWalletStxos', '2': '.truthcoin.v1.GetWalletStxosRequest', '3': '.truthcoin.v1.GetWalletStxosResponse'},
    {'1': 'ListUtxos', '2': '.truthcoin.v1.ListUtxosRequest', '3': '.truthcoin.v1.ListUtxosResponse'},
    {
      '1': 'RemoveFromMempool',
      '2': '.truthcoin.v1.RemoveFromMempoolRequest',
      '3': '.truthcoin.v1.RemoveFromMempoolResponse'
    },
    {
      '1': 'GetLatestFailedWithdrawalBundleHeight',
      '2': '.truthcoin.v1.GetLatestFailedWithdrawalBundleHeightRequest',
      '3': '.truthcoin.v1.GetLatestFailedWithdrawalBundleHeightResponse'
    },
    {
      '1': 'GenerateMnemonic',
      '2': '.truthcoin.v1.GenerateMnemonicRequest',
      '3': '.truthcoin.v1.GenerateMnemonicResponse'
    },
    {
      '1': 'SetSeedFromMnemonic',
      '2': '.truthcoin.v1.SetSeedFromMnemonicRequest',
      '3': '.truthcoin.v1.SetSeedFromMnemonicResponse'
    },
    {'1': 'CallRaw', '2': '.truthcoin.v1.CallRawRequest', '3': '.truthcoin.v1.CallRawResponse'},
    {'1': 'RefreshWallet', '2': '.truthcoin.v1.RefreshWalletRequest', '3': '.truthcoin.v1.RefreshWalletResponse'},
    {'1': 'GetTransaction', '2': '.truthcoin.v1.GetTransactionRequest', '3': '.truthcoin.v1.GetTransactionResponse'},
    {
      '1': 'GetTransactionInfo',
      '2': '.truthcoin.v1.GetTransactionInfoRequest',
      '3': '.truthcoin.v1.GetTransactionInfoResponse'
    },
    {
      '1': 'GetWalletAddresses',
      '2': '.truthcoin.v1.GetWalletAddressesRequest',
      '3': '.truthcoin.v1.GetWalletAddressesResponse'
    },
    {'1': 'MyUtxos', '2': '.truthcoin.v1.MyUtxosRequest', '3': '.truthcoin.v1.MyUtxosResponse'},
    {
      '1': 'MyUnconfirmedUtxos',
      '2': '.truthcoin.v1.MyUnconfirmedUtxosRequest',
      '3': '.truthcoin.v1.MyUnconfirmedUtxosResponse'
    },
    {
      '1': 'ImportPrivateKey',
      '2': '.truthcoin.v1.ImportPrivateKeyRequest',
      '3': '.truthcoin.v1.ImportPrivateKeyResponse'
    },
    {
      '1': 'CalculateInitialLiquidity',
      '2': '.truthcoin.v1.CalculateInitialLiquidityRequest',
      '3': '.truthcoin.v1.CalculateInitialLiquidityResponse'
    },
    {'1': 'MarketCreate', '2': '.truthcoin.v1.MarketCreateRequest', '3': '.truthcoin.v1.MarketCreateResponse'},
    {'1': 'ListOpenPeriods', '2': '.truthcoin.v1.ListOpenPeriodsRequest', '3': '.truthcoin.v1.ListOpenPeriodsResponse'},
    {'1': 'MarketList', '2': '.truthcoin.v1.MarketListRequest', '3': '.truthcoin.v1.MarketListResponse'},
    {'1': 'MarketGet', '2': '.truthcoin.v1.MarketGetRequest', '3': '.truthcoin.v1.MarketGetResponse'},
    {'1': 'MarketBuy', '2': '.truthcoin.v1.MarketBuyRequest', '3': '.truthcoin.v1.MarketBuyResponse'},
    {'1': 'MarketSell', '2': '.truthcoin.v1.MarketSellRequest', '3': '.truthcoin.v1.MarketSellResponse'},
    {
      '1': 'MarketBuyPreview',
      '2': '.truthcoin.v1.MarketBuyPreviewRequest',
      '3': '.truthcoin.v1.MarketBuyPreviewResponse'
    },
    {
      '1': 'MarketSellPreview',
      '2': '.truthcoin.v1.MarketSellPreviewRequest',
      '3': '.truthcoin.v1.MarketSellPreviewResponse'
    },
    {
      '1': 'MarketPriceHistory',
      '2': '.truthcoin.v1.MarketPriceHistoryRequest',
      '3': '.truthcoin.v1.MarketPriceHistoryResponse'
    },
    {'1': 'MarketPositions', '2': '.truthcoin.v1.MarketPositionsRequest', '3': '.truthcoin.v1.MarketPositionsResponse'},
    {
      '1': 'MarketAmplifyBeta',
      '2': '.truthcoin.v1.MarketAmplifyBetaRequest',
      '3': '.truthcoin.v1.MarketAmplifyBetaResponse'
    },
    {'1': 'SlotStatus', '2': '.truthcoin.v1.SlotStatusRequest', '3': '.truthcoin.v1.SlotStatusResponse'},
    {'1': 'SlotList', '2': '.truthcoin.v1.SlotListRequest', '3': '.truthcoin.v1.SlotListResponse'},
    {'1': 'SlotGet', '2': '.truthcoin.v1.SlotGetRequest', '3': '.truthcoin.v1.SlotGetResponse'},
    {'1': 'SlotClaim', '2': '.truthcoin.v1.SlotClaimRequest', '3': '.truthcoin.v1.SlotClaimResponse'},
    {
      '1': 'SlotClaimCategory',
      '2': '.truthcoin.v1.SlotClaimCategoryRequest',
      '3': '.truthcoin.v1.SlotClaimCategoryResponse'
    },
    {'1': 'GetVoterAddress', '2': '.truthcoin.v1.GetVoterAddressRequest', '3': '.truthcoin.v1.GetVoterAddressResponse'},
    {'1': 'VoteVoter', '2': '.truthcoin.v1.VoteVoterRequest', '3': '.truthcoin.v1.VoteVoterResponse'},
    {'1': 'VoterAddresses', '2': '.truthcoin.v1.VoterAddressesRequest', '3': '.truthcoin.v1.VoterAddressesResponse'},
    {'1': 'VoteVoters', '2': '.truthcoin.v1.VoteVotersRequest', '3': '.truthcoin.v1.VoteVotersResponse'},
    {'1': 'VoteSubmit', '2': '.truthcoin.v1.VoteSubmitRequest', '3': '.truthcoin.v1.VoteSubmitResponse'},
    {'1': 'VoteList', '2': '.truthcoin.v1.VoteListRequest', '3': '.truthcoin.v1.VoteListResponse'},
    {'1': 'VotePeriod', '2': '.truthcoin.v1.VotePeriodRequest', '3': '.truthcoin.v1.VotePeriodResponse'},
    {'1': 'VoteReveal', '2': '.truthcoin.v1.VoteRevealRequest', '3': '.truthcoin.v1.VoteRevealResponse'},
    {
      '1': 'VotecoinTransfer',
      '2': '.truthcoin.v1.VotecoinTransferRequest',
      '3': '.truthcoin.v1.VotecoinTransferResponse'
    },
    {'1': 'VotecoinBalance', '2': '.truthcoin.v1.VotecoinBalanceRequest', '3': '.truthcoin.v1.VotecoinBalanceResponse'},
    {
      '1': 'TransferVotecoin',
      '2': '.truthcoin.v1.TransferVotecoinRequest',
      '3': '.truthcoin.v1.TransferVotecoinResponse'
    },
    {'1': 'ChannelListMine', '2': '.truthcoin.v1.ChannelListMineRequest', '3': '.truthcoin.v1.ChannelListMineResponse'},
    {'1': 'ChannelOpen', '2': '.truthcoin.v1.ChannelOpenRequest', '3': '.truthcoin.v1.ChannelOpenResponse'},
    {
      '1': 'ChannelSignActor',
      '2': '.truthcoin.v1.ChannelSignActorRequest',
      '3': '.truthcoin.v1.ChannelSignActorResponse'
    },
    {'1': 'ChannelSendOpen', '2': '.truthcoin.v1.ChannelSendOpenRequest', '3': '.truthcoin.v1.ChannelSendOpenResponse'},
    {'1': 'ChannelForget', '2': '.truthcoin.v1.ChannelForgetRequest', '3': '.truthcoin.v1.ChannelForgetResponse'},
    {'1': 'ChannelExport', '2': '.truthcoin.v1.ChannelExportRequest', '3': '.truthcoin.v1.ChannelExportResponse'},
    {'1': 'ChannelImport', '2': '.truthcoin.v1.ChannelImportRequest', '3': '.truthcoin.v1.ChannelImportResponse'},
    {'1': 'ChannelPropose', '2': '.truthcoin.v1.ChannelProposeRequest', '3': '.truthcoin.v1.ChannelProposeResponse'},
    {'1': 'ChannelSign', '2': '.truthcoin.v1.ChannelSignRequest', '3': '.truthcoin.v1.ChannelSignResponse'},
    {'1': 'ChannelStore', '2': '.truthcoin.v1.ChannelStoreRequest', '3': '.truthcoin.v1.ChannelStoreResponse'},
    {'1': 'ChannelClose', '2': '.truthcoin.v1.ChannelCloseRequest', '3': '.truthcoin.v1.ChannelCloseResponse'},
    {
      '1': 'GetNewEncryptionKey',
      '2': '.truthcoin.v1.GetNewEncryptionKeyRequest',
      '3': '.truthcoin.v1.GetNewEncryptionKeyResponse'
    },
    {
      '1': 'GetNewVerifyingKey',
      '2': '.truthcoin.v1.GetNewVerifyingKeyRequest',
      '3': '.truthcoin.v1.GetNewVerifyingKeyResponse'
    },
    {'1': 'EncryptMsg', '2': '.truthcoin.v1.EncryptMsgRequest', '3': '.truthcoin.v1.EncryptMsgResponse'},
    {'1': 'DecryptMsg', '2': '.truthcoin.v1.DecryptMsgRequest', '3': '.truthcoin.v1.DecryptMsgResponse'},
    {
      '1': 'SignArbitraryMsg',
      '2': '.truthcoin.v1.SignArbitraryMsgRequest',
      '3': '.truthcoin.v1.SignArbitraryMsgResponse'
    },
    {
      '1': 'SignArbitraryMsgAsAddr',
      '2': '.truthcoin.v1.SignArbitraryMsgAsAddrRequest',
      '3': '.truthcoin.v1.SignArbitraryMsgAsAddrResponse'
    },
    {'1': 'VerifySignature', '2': '.truthcoin.v1.VerifySignatureRequest', '3': '.truthcoin.v1.VerifySignatureResponse'},
  ],
};

@$core.Deprecated('Use truthcoinServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> TruthcoinServiceBase$messageJson = {
  '.truthcoin.v1.GetBalanceRequest': GetBalanceRequest$json,
  '.truthcoin.v1.GetBalanceResponse': GetBalanceResponse$json,
  '.truthcoin.v1.GetBlockCountRequest': GetBlockCountRequest$json,
  '.truthcoin.v1.GetBlockCountResponse': GetBlockCountResponse$json,
  '.truthcoin.v1.StopRequest': StopRequest$json,
  '.truthcoin.v1.StopResponse': StopResponse$json,
  '.truthcoin.v1.GetNewAddressRequest': GetNewAddressRequest$json,
  '.truthcoin.v1.GetNewAddressResponse': GetNewAddressResponse$json,
  '.truthcoin.v1.WithdrawRequest': WithdrawRequest$json,
  '.truthcoin.v1.WithdrawResponse': WithdrawResponse$json,
  '.truthcoin.v1.TransferRequest': TransferRequest$json,
  '.truthcoin.v1.TransferResponse': TransferResponse$json,
  '.truthcoin.v1.GetSidechainWealthRequest': GetSidechainWealthRequest$json,
  '.truthcoin.v1.GetSidechainWealthResponse': GetSidechainWealthResponse$json,
  '.truthcoin.v1.CreateDepositRequest': CreateDepositRequest$json,
  '.truthcoin.v1.CreateDepositResponse': CreateDepositResponse$json,
  '.truthcoin.v1.GetPendingWithdrawalBundleRequest': GetPendingWithdrawalBundleRequest$json,
  '.truthcoin.v1.GetPendingWithdrawalBundleResponse': GetPendingWithdrawalBundleResponse$json,
  '.truthcoin.v1.ConnectPeerRequest': ConnectPeerRequest$json,
  '.truthcoin.v1.ConnectPeerResponse': ConnectPeerResponse$json,
  '.truthcoin.v1.ListPeersRequest': ListPeersRequest$json,
  '.truthcoin.v1.ListPeersResponse': ListPeersResponse$json,
  '.truthcoin.v1.MineRequest': MineRequest$json,
  '.truthcoin.v1.MineResponse': MineResponse$json,
  '.truthcoin.v1.GetBlockRequest': GetBlockRequest$json,
  '.truthcoin.v1.GetBlockResponse': GetBlockResponse$json,
  '.truthcoin.v1.GetBestMainchainBlockHashRequest': GetBestMainchainBlockHashRequest$json,
  '.truthcoin.v1.GetBestMainchainBlockHashResponse': GetBestMainchainBlockHashResponse$json,
  '.truthcoin.v1.GetBestSidechainBlockHashRequest': GetBestSidechainBlockHashRequest$json,
  '.truthcoin.v1.GetBestSidechainBlockHashResponse': GetBestSidechainBlockHashResponse$json,
  '.truthcoin.v1.GetBmmInclusionsRequest': GetBmmInclusionsRequest$json,
  '.truthcoin.v1.GetBmmInclusionsResponse': GetBmmInclusionsResponse$json,
  '.truthcoin.v1.GetWalletUtxosRequest': GetWalletUtxosRequest$json,
  '.truthcoin.v1.GetWalletUtxosResponse': GetWalletUtxosResponse$json,
  '.truthcoin.v1.GetWalletStxosRequest': GetWalletStxosRequest$json,
  '.truthcoin.v1.GetWalletStxosResponse': GetWalletStxosResponse$json,
  '.truthcoin.v1.ListUtxosRequest': ListUtxosRequest$json,
  '.truthcoin.v1.ListUtxosResponse': ListUtxosResponse$json,
  '.truthcoin.v1.RemoveFromMempoolRequest': RemoveFromMempoolRequest$json,
  '.truthcoin.v1.RemoveFromMempoolResponse': RemoveFromMempoolResponse$json,
  '.truthcoin.v1.GetLatestFailedWithdrawalBundleHeightRequest': GetLatestFailedWithdrawalBundleHeightRequest$json,
  '.truthcoin.v1.GetLatestFailedWithdrawalBundleHeightResponse': GetLatestFailedWithdrawalBundleHeightResponse$json,
  '.truthcoin.v1.GenerateMnemonicRequest': GenerateMnemonicRequest$json,
  '.truthcoin.v1.GenerateMnemonicResponse': GenerateMnemonicResponse$json,
  '.truthcoin.v1.SetSeedFromMnemonicRequest': SetSeedFromMnemonicRequest$json,
  '.truthcoin.v1.SetSeedFromMnemonicResponse': SetSeedFromMnemonicResponse$json,
  '.truthcoin.v1.CallRawRequest': CallRawRequest$json,
  '.truthcoin.v1.CallRawResponse': CallRawResponse$json,
  '.truthcoin.v1.RefreshWalletRequest': RefreshWalletRequest$json,
  '.truthcoin.v1.RefreshWalletResponse': RefreshWalletResponse$json,
  '.truthcoin.v1.GetTransactionRequest': GetTransactionRequest$json,
  '.truthcoin.v1.GetTransactionResponse': GetTransactionResponse$json,
  '.truthcoin.v1.GetTransactionInfoRequest': GetTransactionInfoRequest$json,
  '.truthcoin.v1.GetTransactionInfoResponse': GetTransactionInfoResponse$json,
  '.truthcoin.v1.GetWalletAddressesRequest': GetWalletAddressesRequest$json,
  '.truthcoin.v1.GetWalletAddressesResponse': GetWalletAddressesResponse$json,
  '.truthcoin.v1.MyUtxosRequest': MyUtxosRequest$json,
  '.truthcoin.v1.MyUtxosResponse': MyUtxosResponse$json,
  '.truthcoin.v1.MyUnconfirmedUtxosRequest': MyUnconfirmedUtxosRequest$json,
  '.truthcoin.v1.MyUnconfirmedUtxosResponse': MyUnconfirmedUtxosResponse$json,
  '.truthcoin.v1.ImportPrivateKeyRequest': ImportPrivateKeyRequest$json,
  '.truthcoin.v1.ImportPrivateKeyResponse': ImportPrivateKeyResponse$json,
  '.truthcoin.v1.CalculateInitialLiquidityRequest': CalculateInitialLiquidityRequest$json,
  '.truthcoin.v1.CalculateInitialLiquidityResponse': CalculateInitialLiquidityResponse$json,
  '.truthcoin.v1.MarketCreateRequest': MarketCreateRequest$json,
  '.truthcoin.v1.MarketCreateResponse': MarketCreateResponse$json,
  '.truthcoin.v1.ListOpenPeriodsRequest': ListOpenPeriodsRequest$json,
  '.truthcoin.v1.ListOpenPeriodsResponse': ListOpenPeriodsResponse$json,
  '.truthcoin.v1.MarketListRequest': MarketListRequest$json,
  '.truthcoin.v1.MarketListResponse': MarketListResponse$json,
  '.truthcoin.v1.MarketGetRequest': MarketGetRequest$json,
  '.truthcoin.v1.MarketGetResponse': MarketGetResponse$json,
  '.truthcoin.v1.MarketBuyRequest': MarketBuyRequest$json,
  '.truthcoin.v1.MarketBuyResponse': MarketBuyResponse$json,
  '.truthcoin.v1.MarketSellRequest': MarketSellRequest$json,
  '.truthcoin.v1.MarketSellResponse': MarketSellResponse$json,
  '.truthcoin.v1.MarketBuyPreviewRequest': MarketBuyPreviewRequest$json,
  '.truthcoin.v1.MarketBuyPreviewResponse': MarketBuyPreviewResponse$json,
  '.truthcoin.v1.MarketSellPreviewRequest': MarketSellPreviewRequest$json,
  '.truthcoin.v1.MarketSellPreviewResponse': MarketSellPreviewResponse$json,
  '.truthcoin.v1.MarketPriceHistoryRequest': MarketPriceHistoryRequest$json,
  '.truthcoin.v1.MarketPriceHistoryResponse': MarketPriceHistoryResponse$json,
  '.truthcoin.v1.MarketPositionsRequest': MarketPositionsRequest$json,
  '.truthcoin.v1.MarketPositionsResponse': MarketPositionsResponse$json,
  '.truthcoin.v1.MarketAmplifyBetaRequest': MarketAmplifyBetaRequest$json,
  '.truthcoin.v1.MarketAmplifyBetaResponse': MarketAmplifyBetaResponse$json,
  '.truthcoin.v1.SlotStatusRequest': SlotStatusRequest$json,
  '.truthcoin.v1.SlotStatusResponse': SlotStatusResponse$json,
  '.truthcoin.v1.SlotListRequest': SlotListRequest$json,
  '.truthcoin.v1.SlotListResponse': SlotListResponse$json,
  '.truthcoin.v1.SlotGetRequest': SlotGetRequest$json,
  '.truthcoin.v1.SlotGetResponse': SlotGetResponse$json,
  '.truthcoin.v1.SlotClaimRequest': SlotClaimRequest$json,
  '.truthcoin.v1.SlotClaimResponse': SlotClaimResponse$json,
  '.truthcoin.v1.SlotClaimCategoryRequest': SlotClaimCategoryRequest$json,
  '.truthcoin.v1.SlotClaimCategoryResponse': SlotClaimCategoryResponse$json,
  '.truthcoin.v1.GetVoterAddressRequest': GetVoterAddressRequest$json,
  '.truthcoin.v1.GetVoterAddressResponse': GetVoterAddressResponse$json,
  '.truthcoin.v1.VoteVoterRequest': VoteVoterRequest$json,
  '.truthcoin.v1.VoteVoterResponse': VoteVoterResponse$json,
  '.truthcoin.v1.VoterAddressesRequest': VoterAddressesRequest$json,
  '.truthcoin.v1.VoterAddressesResponse': VoterAddressesResponse$json,
  '.truthcoin.v1.VoteVotersRequest': VoteVotersRequest$json,
  '.truthcoin.v1.VoteVotersResponse': VoteVotersResponse$json,
  '.truthcoin.v1.VoteSubmitRequest': VoteSubmitRequest$json,
  '.truthcoin.v1.VoteSubmitResponse': VoteSubmitResponse$json,
  '.truthcoin.v1.VoteListRequest': VoteListRequest$json,
  '.truthcoin.v1.VoteListResponse': VoteListResponse$json,
  '.truthcoin.v1.VotePeriodRequest': VotePeriodRequest$json,
  '.truthcoin.v1.VotePeriodResponse': VotePeriodResponse$json,
  '.truthcoin.v1.VoteRevealRequest': VoteRevealRequest$json,
  '.truthcoin.v1.VoteRevealResponse': VoteRevealResponse$json,
  '.truthcoin.v1.VotecoinTransferRequest': VotecoinTransferRequest$json,
  '.truthcoin.v1.VotecoinTransferResponse': VotecoinTransferResponse$json,
  '.truthcoin.v1.VotecoinBalanceRequest': VotecoinBalanceRequest$json,
  '.truthcoin.v1.VotecoinBalanceResponse': VotecoinBalanceResponse$json,
  '.truthcoin.v1.TransferVotecoinRequest': TransferVotecoinRequest$json,
  '.truthcoin.v1.TransferVotecoinResponse': TransferVotecoinResponse$json,
  '.truthcoin.v1.ChannelListMineRequest': ChannelListMineRequest$json,
  '.truthcoin.v1.ChannelListMineResponse': ChannelListMineResponse$json,
  '.truthcoin.v1.ChannelOpenRequest': ChannelOpenRequest$json,
  '.truthcoin.v1.ChannelOpenResponse': ChannelOpenResponse$json,
  '.truthcoin.v1.ChannelSignActorRequest': ChannelSignActorRequest$json,
  '.truthcoin.v1.ChannelSignActorResponse': ChannelSignActorResponse$json,
  '.truthcoin.v1.ChannelSendOpenRequest': ChannelSendOpenRequest$json,
  '.truthcoin.v1.ChannelSendOpenResponse': ChannelSendOpenResponse$json,
  '.truthcoin.v1.ChannelForgetRequest': ChannelForgetRequest$json,
  '.truthcoin.v1.ChannelForgetResponse': ChannelForgetResponse$json,
  '.truthcoin.v1.ChannelExportRequest': ChannelExportRequest$json,
  '.truthcoin.v1.ChannelExportResponse': ChannelExportResponse$json,
  '.truthcoin.v1.ChannelImportRequest': ChannelImportRequest$json,
  '.truthcoin.v1.ChannelImportResponse': ChannelImportResponse$json,
  '.truthcoin.v1.ChannelProposeRequest': ChannelProposeRequest$json,
  '.truthcoin.v1.ChannelProposeResponse': ChannelProposeResponse$json,
  '.truthcoin.v1.ChannelSignRequest': ChannelSignRequest$json,
  '.truthcoin.v1.ChannelSignResponse': ChannelSignResponse$json,
  '.truthcoin.v1.ChannelStoreRequest': ChannelStoreRequest$json,
  '.truthcoin.v1.ChannelStoreResponse': ChannelStoreResponse$json,
  '.truthcoin.v1.ChannelCloseRequest': ChannelCloseRequest$json,
  '.truthcoin.v1.ChannelCloseResponse': ChannelCloseResponse$json,
  '.truthcoin.v1.GetNewEncryptionKeyRequest': GetNewEncryptionKeyRequest$json,
  '.truthcoin.v1.GetNewEncryptionKeyResponse': GetNewEncryptionKeyResponse$json,
  '.truthcoin.v1.GetNewVerifyingKeyRequest': GetNewVerifyingKeyRequest$json,
  '.truthcoin.v1.GetNewVerifyingKeyResponse': GetNewVerifyingKeyResponse$json,
  '.truthcoin.v1.EncryptMsgRequest': EncryptMsgRequest$json,
  '.truthcoin.v1.EncryptMsgResponse': EncryptMsgResponse$json,
  '.truthcoin.v1.DecryptMsgRequest': DecryptMsgRequest$json,
  '.truthcoin.v1.DecryptMsgResponse': DecryptMsgResponse$json,
  '.truthcoin.v1.SignArbitraryMsgRequest': SignArbitraryMsgRequest$json,
  '.truthcoin.v1.SignArbitraryMsgResponse': SignArbitraryMsgResponse$json,
  '.truthcoin.v1.SignArbitraryMsgAsAddrRequest': SignArbitraryMsgAsAddrRequest$json,
  '.truthcoin.v1.SignArbitraryMsgAsAddrResponse': SignArbitraryMsgAsAddrResponse$json,
  '.truthcoin.v1.VerifySignatureRequest': VerifySignatureRequest$json,
  '.truthcoin.v1.VerifySignatureResponse': VerifySignatureResponse$json,
};

/// Descriptor for `TruthcoinService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List truthcoinServiceDescriptor =
    $convert.base64Decode('ChBUcnV0aGNvaW5TZXJ2aWNlEk8KCkdldEJhbGFuY2USHy50cnV0aGNvaW4udjEuR2V0QmFsYW'
        '5jZVJlcXVlc3QaIC50cnV0aGNvaW4udjEuR2V0QmFsYW5jZVJlc3BvbnNlElgKDUdldEJsb2Nr'
        'Q291bnQSIi50cnV0aGNvaW4udjEuR2V0QmxvY2tDb3VudFJlcXVlc3QaIy50cnV0aGNvaW4udj'
        'EuR2V0QmxvY2tDb3VudFJlc3BvbnNlEj0KBFN0b3ASGS50cnV0aGNvaW4udjEuU3RvcFJlcXVl'
        'c3QaGi50cnV0aGNvaW4udjEuU3RvcFJlc3BvbnNlElgKDUdldE5ld0FkZHJlc3MSIi50cnV0aG'
        'NvaW4udjEuR2V0TmV3QWRkcmVzc1JlcXVlc3QaIy50cnV0aGNvaW4udjEuR2V0TmV3QWRkcmVz'
        'c1Jlc3BvbnNlEkkKCFdpdGhkcmF3Eh0udHJ1dGhjb2luLnYxLldpdGhkcmF3UmVxdWVzdBoeLn'
        'RydXRoY29pbi52MS5XaXRoZHJhd1Jlc3BvbnNlEkkKCFRyYW5zZmVyEh0udHJ1dGhjb2luLnYx'
        'LlRyYW5zZmVyUmVxdWVzdBoeLnRydXRoY29pbi52MS5UcmFuc2ZlclJlc3BvbnNlEmcKEkdldF'
        'NpZGVjaGFpbldlYWx0aBInLnRydXRoY29pbi52MS5HZXRTaWRlY2hhaW5XZWFsdGhSZXF1ZXN0'
        'GigudHJ1dGhjb2luLnYxLkdldFNpZGVjaGFpbldlYWx0aFJlc3BvbnNlElgKDUNyZWF0ZURlcG'
        '9zaXQSIi50cnV0aGNvaW4udjEuQ3JlYXRlRGVwb3NpdFJlcXVlc3QaIy50cnV0aGNvaW4udjEu'
        'Q3JlYXRlRGVwb3NpdFJlc3BvbnNlEn8KGkdldFBlbmRpbmdXaXRoZHJhd2FsQnVuZGxlEi8udH'
        'J1dGhjb2luLnYxLkdldFBlbmRpbmdXaXRoZHJhd2FsQnVuZGxlUmVxdWVzdBowLnRydXRoY29p'
        'bi52MS5HZXRQZW5kaW5nV2l0aGRyYXdhbEJ1bmRsZVJlc3BvbnNlElIKC0Nvbm5lY3RQZWVyEi'
        'AudHJ1dGhjb2luLnYxLkNvbm5lY3RQZWVyUmVxdWVzdBohLnRydXRoY29pbi52MS5Db25uZWN0'
        'UGVlclJlc3BvbnNlEkwKCUxpc3RQZWVycxIeLnRydXRoY29pbi52MS5MaXN0UGVlcnNSZXF1ZX'
        'N0Gh8udHJ1dGhjb2luLnYxLkxpc3RQZWVyc1Jlc3BvbnNlEj0KBE1pbmUSGS50cnV0aGNvaW4u'
        'djEuTWluZVJlcXVlc3QaGi50cnV0aGNvaW4udjEuTWluZVJlc3BvbnNlEkkKCEdldEJsb2NrEh'
        '0udHJ1dGhjb2luLnYxLkdldEJsb2NrUmVxdWVzdBoeLnRydXRoY29pbi52MS5HZXRCbG9ja1Jl'
        'c3BvbnNlEnwKGUdldEJlc3RNYWluY2hhaW5CbG9ja0hhc2gSLi50cnV0aGNvaW4udjEuR2V0Qm'
        'VzdE1haW5jaGFpbkJsb2NrSGFzaFJlcXVlc3QaLy50cnV0aGNvaW4udjEuR2V0QmVzdE1haW5j'
        'aGFpbkJsb2NrSGFzaFJlc3BvbnNlEnwKGUdldEJlc3RTaWRlY2hhaW5CbG9ja0hhc2gSLi50cn'
        'V0aGNvaW4udjEuR2V0QmVzdFNpZGVjaGFpbkJsb2NrSGFzaFJlcXVlc3QaLy50cnV0aGNvaW4u'
        'djEuR2V0QmVzdFNpZGVjaGFpbkJsb2NrSGFzaFJlc3BvbnNlEmEKEEdldEJtbUluY2x1c2lvbn'
        'MSJS50cnV0aGNvaW4udjEuR2V0Qm1tSW5jbHVzaW9uc1JlcXVlc3QaJi50cnV0aGNvaW4udjEu'
        'R2V0Qm1tSW5jbHVzaW9uc1Jlc3BvbnNlElsKDkdldFdhbGxldFV0eG9zEiMudHJ1dGhjb2luLn'
        'YxLkdldFdhbGxldFV0eG9zUmVxdWVzdBokLnRydXRoY29pbi52MS5HZXRXYWxsZXRVdHhvc1Jl'
        'c3BvbnNlElsKDkdldFdhbGxldFN0eG9zEiMudHJ1dGhjb2luLnYxLkdldFdhbGxldFN0eG9zUm'
        'VxdWVzdBokLnRydXRoY29pbi52MS5HZXRXYWxsZXRTdHhvc1Jlc3BvbnNlEkwKCUxpc3RVdHhv'
        'cxIeLnRydXRoY29pbi52MS5MaXN0VXR4b3NSZXF1ZXN0Gh8udHJ1dGhjb2luLnYxLkxpc3RVdH'
        'hvc1Jlc3BvbnNlEmQKEVJlbW92ZUZyb21NZW1wb29sEiYudHJ1dGhjb2luLnYxLlJlbW92ZUZy'
        'b21NZW1wb29sUmVxdWVzdBonLnRydXRoY29pbi52MS5SZW1vdmVGcm9tTWVtcG9vbFJlc3Bvbn'
        'NlEqABCiVHZXRMYXRlc3RGYWlsZWRXaXRoZHJhd2FsQnVuZGxlSGVpZ2h0EjoudHJ1dGhjb2lu'
        'LnYxLkdldExhdGVzdEZhaWxlZFdpdGhkcmF3YWxCdW5kbGVIZWlnaHRSZXF1ZXN0GjsudHJ1dG'
        'hjb2luLnYxLkdldExhdGVzdEZhaWxlZFdpdGhkcmF3YWxCdW5kbGVIZWlnaHRSZXNwb25zZRJh'
        'ChBHZW5lcmF0ZU1uZW1vbmljEiUudHJ1dGhjb2luLnYxLkdlbmVyYXRlTW5lbW9uaWNSZXF1ZX'
        'N0GiYudHJ1dGhjb2luLnYxLkdlbmVyYXRlTW5lbW9uaWNSZXNwb25zZRJqChNTZXRTZWVkRnJv'
        'bU1uZW1vbmljEigudHJ1dGhjb2luLnYxLlNldFNlZWRGcm9tTW5lbW9uaWNSZXF1ZXN0GikudH'
        'J1dGhjb2luLnYxLlNldFNlZWRGcm9tTW5lbW9uaWNSZXNwb25zZRJGCgdDYWxsUmF3EhwudHJ1'
        'dGhjb2luLnYxLkNhbGxSYXdSZXF1ZXN0Gh0udHJ1dGhjb2luLnYxLkNhbGxSYXdSZXNwb25zZR'
        'JYCg1SZWZyZXNoV2FsbGV0EiIudHJ1dGhjb2luLnYxLlJlZnJlc2hXYWxsZXRSZXF1ZXN0GiMu'
        'dHJ1dGhjb2luLnYxLlJlZnJlc2hXYWxsZXRSZXNwb25zZRJbCg5HZXRUcmFuc2FjdGlvbhIjLn'
        'RydXRoY29pbi52MS5HZXRUcmFuc2FjdGlvblJlcXVlc3QaJC50cnV0aGNvaW4udjEuR2V0VHJh'
        'bnNhY3Rpb25SZXNwb25zZRJnChJHZXRUcmFuc2FjdGlvbkluZm8SJy50cnV0aGNvaW4udjEuR2'
        'V0VHJhbnNhY3Rpb25JbmZvUmVxdWVzdBooLnRydXRoY29pbi52MS5HZXRUcmFuc2FjdGlvbklu'
        'Zm9SZXNwb25zZRJnChJHZXRXYWxsZXRBZGRyZXNzZXMSJy50cnV0aGNvaW4udjEuR2V0V2FsbG'
        'V0QWRkcmVzc2VzUmVxdWVzdBooLnRydXRoY29pbi52MS5HZXRXYWxsZXRBZGRyZXNzZXNSZXNw'
        'b25zZRJGCgdNeVV0eG9zEhwudHJ1dGhjb2luLnYxLk15VXR4b3NSZXF1ZXN0Gh0udHJ1dGhjb2'
        'luLnYxLk15VXR4b3NSZXNwb25zZRJnChJNeVVuY29uZmlybWVkVXR4b3MSJy50cnV0aGNvaW4u'
        'djEuTXlVbmNvbmZpcm1lZFV0eG9zUmVxdWVzdBooLnRydXRoY29pbi52MS5NeVVuY29uZmlybW'
        'VkVXR4b3NSZXNwb25zZRJhChBJbXBvcnRQcml2YXRlS2V5EiUudHJ1dGhjb2luLnYxLkltcG9y'
        'dFByaXZhdGVLZXlSZXF1ZXN0GiYudHJ1dGhjb2luLnYxLkltcG9ydFByaXZhdGVLZXlSZXNwb2'
        '5zZRJ8ChlDYWxjdWxhdGVJbml0aWFsTGlxdWlkaXR5Ei4udHJ1dGhjb2luLnYxLkNhbGN1bGF0'
        'ZUluaXRpYWxMaXF1aWRpdHlSZXF1ZXN0Gi8udHJ1dGhjb2luLnYxLkNhbGN1bGF0ZUluaXRpYW'
        'xMaXF1aWRpdHlSZXNwb25zZRJVCgxNYXJrZXRDcmVhdGUSIS50cnV0aGNvaW4udjEuTWFya2V0'
        'Q3JlYXRlUmVxdWVzdBoiLnRydXRoY29pbi52MS5NYXJrZXRDcmVhdGVSZXNwb25zZRJeCg9MaX'
        'N0T3BlblBlcmlvZHMSJC50cnV0aGNvaW4udjEuTGlzdE9wZW5QZXJpb2RzUmVxdWVzdBolLnRy'
        'dXRoY29pbi52MS5MaXN0T3BlblBlcmlvZHNSZXNwb25zZRJPCgpNYXJrZXRMaXN0Eh8udHJ1dG'
        'hjb2luLnYxLk1hcmtldExpc3RSZXF1ZXN0GiAudHJ1dGhjb2luLnYxLk1hcmtldExpc3RSZXNw'
        'b25zZRJMCglNYXJrZXRHZXQSHi50cnV0aGNvaW4udjEuTWFya2V0R2V0UmVxdWVzdBofLnRydX'
        'RoY29pbi52MS5NYXJrZXRHZXRSZXNwb25zZRJMCglNYXJrZXRCdXkSHi50cnV0aGNvaW4udjEu'
        'TWFya2V0QnV5UmVxdWVzdBofLnRydXRoY29pbi52MS5NYXJrZXRCdXlSZXNwb25zZRJPCgpNYX'
        'JrZXRTZWxsEh8udHJ1dGhjb2luLnYxLk1hcmtldFNlbGxSZXF1ZXN0GiAudHJ1dGhjb2luLnYx'
        'Lk1hcmtldFNlbGxSZXNwb25zZRJhChBNYXJrZXRCdXlQcmV2aWV3EiUudHJ1dGhjb2luLnYxLk'
        '1hcmtldEJ1eVByZXZpZXdSZXF1ZXN0GiYudHJ1dGhjb2luLnYxLk1hcmtldEJ1eVByZXZpZXdS'
        'ZXNwb25zZRJkChFNYXJrZXRTZWxsUHJldmlldxImLnRydXRoY29pbi52MS5NYXJrZXRTZWxsUH'
        'Jldmlld1JlcXVlc3QaJy50cnV0aGNvaW4udjEuTWFya2V0U2VsbFByZXZpZXdSZXNwb25zZRJn'
        'ChJNYXJrZXRQcmljZUhpc3RvcnkSJy50cnV0aGNvaW4udjEuTWFya2V0UHJpY2VIaXN0b3J5Um'
        'VxdWVzdBooLnRydXRoY29pbi52MS5NYXJrZXRQcmljZUhpc3RvcnlSZXNwb25zZRJeCg9NYXJr'
        'ZXRQb3NpdGlvbnMSJC50cnV0aGNvaW4udjEuTWFya2V0UG9zaXRpb25zUmVxdWVzdBolLnRydX'
        'RoY29pbi52MS5NYXJrZXRQb3NpdGlvbnNSZXNwb25zZRJkChFNYXJrZXRBbXBsaWZ5QmV0YRIm'
        'LnRydXRoY29pbi52MS5NYXJrZXRBbXBsaWZ5QmV0YVJlcXVlc3QaJy50cnV0aGNvaW4udjEuTW'
        'Fya2V0QW1wbGlmeUJldGFSZXNwb25zZRJPCgpTbG90U3RhdHVzEh8udHJ1dGhjb2luLnYxLlNs'
        'b3RTdGF0dXNSZXF1ZXN0GiAudHJ1dGhjb2luLnYxLlNsb3RTdGF0dXNSZXNwb25zZRJJCghTbG'
        '90TGlzdBIdLnRydXRoY29pbi52MS5TbG90TGlzdFJlcXVlc3QaHi50cnV0aGNvaW4udjEuU2xv'
        'dExpc3RSZXNwb25zZRJGCgdTbG90R2V0EhwudHJ1dGhjb2luLnYxLlNsb3RHZXRSZXF1ZXN0Gh'
        '0udHJ1dGhjb2luLnYxLlNsb3RHZXRSZXNwb25zZRJMCglTbG90Q2xhaW0SHi50cnV0aGNvaW4u'
        'djEuU2xvdENsYWltUmVxdWVzdBofLnRydXRoY29pbi52MS5TbG90Q2xhaW1SZXNwb25zZRJkCh'
        'FTbG90Q2xhaW1DYXRlZ29yeRImLnRydXRoY29pbi52MS5TbG90Q2xhaW1DYXRlZ29yeVJlcXVl'
        'c3QaJy50cnV0aGNvaW4udjEuU2xvdENsYWltQ2F0ZWdvcnlSZXNwb25zZRJeCg9HZXRWb3Rlck'
        'FkZHJlc3MSJC50cnV0aGNvaW4udjEuR2V0Vm90ZXJBZGRyZXNzUmVxdWVzdBolLnRydXRoY29p'
        'bi52MS5HZXRWb3RlckFkZHJlc3NSZXNwb25zZRJMCglWb3RlVm90ZXISHi50cnV0aGNvaW4udj'
        'EuVm90ZVZvdGVyUmVxdWVzdBofLnRydXRoY29pbi52MS5Wb3RlVm90ZXJSZXNwb25zZRJbCg5W'
        'b3RlckFkZHJlc3NlcxIjLnRydXRoY29pbi52MS5Wb3RlckFkZHJlc3Nlc1JlcXVlc3QaJC50cn'
        'V0aGNvaW4udjEuVm90ZXJBZGRyZXNzZXNSZXNwb25zZRJPCgpWb3RlVm90ZXJzEh8udHJ1dGhj'
        'b2luLnYxLlZvdGVWb3RlcnNSZXF1ZXN0GiAudHJ1dGhjb2luLnYxLlZvdGVWb3RlcnNSZXNwb2'
        '5zZRJPCgpWb3RlU3VibWl0Eh8udHJ1dGhjb2luLnYxLlZvdGVTdWJtaXRSZXF1ZXN0GiAudHJ1'
        'dGhjb2luLnYxLlZvdGVTdWJtaXRSZXNwb25zZRJJCghWb3RlTGlzdBIdLnRydXRoY29pbi52MS'
        '5Wb3RlTGlzdFJlcXVlc3QaHi50cnV0aGNvaW4udjEuVm90ZUxpc3RSZXNwb25zZRJPCgpWb3Rl'
        'UGVyaW9kEh8udHJ1dGhjb2luLnYxLlZvdGVQZXJpb2RSZXF1ZXN0GiAudHJ1dGhjb2luLnYxLl'
        'ZvdGVQZXJpb2RSZXNwb25zZRJPCgpWb3RlUmV2ZWFsEh8udHJ1dGhjb2luLnYxLlZvdGVSZXZl'
        'YWxSZXF1ZXN0GiAudHJ1dGhjb2luLnYxLlZvdGVSZXZlYWxSZXNwb25zZRJhChBWb3RlY29pbl'
        'RyYW5zZmVyEiUudHJ1dGhjb2luLnYxLlZvdGVjb2luVHJhbnNmZXJSZXF1ZXN0GiYudHJ1dGhj'
        'b2luLnYxLlZvdGVjb2luVHJhbnNmZXJSZXNwb25zZRJeCg9Wb3RlY29pbkJhbGFuY2USJC50cn'
        'V0aGNvaW4udjEuVm90ZWNvaW5CYWxhbmNlUmVxdWVzdBolLnRydXRoY29pbi52MS5Wb3RlY29p'
        'bkJhbGFuY2VSZXNwb25zZRJhChBUcmFuc2ZlclZvdGVjb2luEiUudHJ1dGhjb2luLnYxLlRyYW'
        '5zZmVyVm90ZWNvaW5SZXF1ZXN0GiYudHJ1dGhjb2luLnYxLlRyYW5zZmVyVm90ZWNvaW5SZXNw'
        'b25zZRJeCg9DaGFubmVsTGlzdE1pbmUSJC50cnV0aGNvaW4udjEuQ2hhbm5lbExpc3RNaW5lUm'
        'VxdWVzdBolLnRydXRoY29pbi52MS5DaGFubmVsTGlzdE1pbmVSZXNwb25zZRJSCgtDaGFubmVs'
        'T3BlbhIgLnRydXRoY29pbi52MS5DaGFubmVsT3BlblJlcXVlc3QaIS50cnV0aGNvaW4udjEuQ2'
        'hhbm5lbE9wZW5SZXNwb25zZRJhChBDaGFubmVsU2lnbkFjdG9yEiUudHJ1dGhjb2luLnYxLkNo'
        'YW5uZWxTaWduQWN0b3JSZXF1ZXN0GiYudHJ1dGhjb2luLnYxLkNoYW5uZWxTaWduQWN0b3JSZX'
        'Nwb25zZRJeCg9DaGFubmVsU2VuZE9wZW4SJC50cnV0aGNvaW4udjEuQ2hhbm5lbFNlbmRPcGVu'
        'UmVxdWVzdBolLnRydXRoY29pbi52MS5DaGFubmVsU2VuZE9wZW5SZXNwb25zZRJYCg1DaGFubm'
        'VsRm9yZ2V0EiIudHJ1dGhjb2luLnYxLkNoYW5uZWxGb3JnZXRSZXF1ZXN0GiMudHJ1dGhjb2lu'
        'LnYxLkNoYW5uZWxGb3JnZXRSZXNwb25zZRJYCg1DaGFubmVsRXhwb3J0EiIudHJ1dGhjb2luLn'
        'YxLkNoYW5uZWxFeHBvcnRSZXF1ZXN0GiMudHJ1dGhjb2luLnYxLkNoYW5uZWxFeHBvcnRSZXNw'
        'b25zZRJYCg1DaGFubmVsSW1wb3J0EiIudHJ1dGhjb2luLnYxLkNoYW5uZWxJbXBvcnRSZXF1ZX'
        'N0GiMudHJ1dGhjb2luLnYxLkNoYW5uZWxJbXBvcnRSZXNwb25zZRJbCg5DaGFubmVsUHJvcG9z'
        'ZRIjLnRydXRoY29pbi52MS5DaGFubmVsUHJvcG9zZVJlcXVlc3QaJC50cnV0aGNvaW4udjEuQ2'
        'hhbm5lbFByb3Bvc2VSZXNwb25zZRJSCgtDaGFubmVsU2lnbhIgLnRydXRoY29pbi52MS5DaGFu'
        'bmVsU2lnblJlcXVlc3QaIS50cnV0aGNvaW4udjEuQ2hhbm5lbFNpZ25SZXNwb25zZRJVCgxDaG'
        'FubmVsU3RvcmUSIS50cnV0aGNvaW4udjEuQ2hhbm5lbFN0b3JlUmVxdWVzdBoiLnRydXRoY29p'
        'bi52MS5DaGFubmVsU3RvcmVSZXNwb25zZRJVCgxDaGFubmVsQ2xvc2USIS50cnV0aGNvaW4udj'
        'EuQ2hhbm5lbENsb3NlUmVxdWVzdBoiLnRydXRoY29pbi52MS5DaGFubmVsQ2xvc2VSZXNwb25z'
        'ZRJqChNHZXROZXdFbmNyeXB0aW9uS2V5EigudHJ1dGhjb2luLnYxLkdldE5ld0VuY3J5cHRpb2'
        '5LZXlSZXF1ZXN0GikudHJ1dGhjb2luLnYxLkdldE5ld0VuY3J5cHRpb25LZXlSZXNwb25zZRJn'
        'ChJHZXROZXdWZXJpZnlpbmdLZXkSJy50cnV0aGNvaW4udjEuR2V0TmV3VmVyaWZ5aW5nS2V5Um'
        'VxdWVzdBooLnRydXRoY29pbi52MS5HZXROZXdWZXJpZnlpbmdLZXlSZXNwb25zZRJPCgpFbmNy'
        'eXB0TXNnEh8udHJ1dGhjb2luLnYxLkVuY3J5cHRNc2dSZXF1ZXN0GiAudHJ1dGhjb2luLnYxLk'
        'VuY3J5cHRNc2dSZXNwb25zZRJPCgpEZWNyeXB0TXNnEh8udHJ1dGhjb2luLnYxLkRlY3J5cHRN'
        'c2dSZXF1ZXN0GiAudHJ1dGhjb2luLnYxLkRlY3J5cHRNc2dSZXNwb25zZRJhChBTaWduQXJiaX'
        'RyYXJ5TXNnEiUudHJ1dGhjb2luLnYxLlNpZ25BcmJpdHJhcnlNc2dSZXF1ZXN0GiYudHJ1dGhj'
        'b2luLnYxLlNpZ25BcmJpdHJhcnlNc2dSZXNwb25zZRJzChZTaWduQXJiaXRyYXJ5TXNnQXNBZG'
        'RyEisudHJ1dGhjb2luLnYxLlNpZ25BcmJpdHJhcnlNc2dBc0FkZHJSZXF1ZXN0GiwudHJ1dGhj'
        'b2luLnYxLlNpZ25BcmJpdHJhcnlNc2dBc0FkZHJSZXNwb25zZRJeCg9WZXJpZnlTaWduYXR1cm'
        'USJC50cnV0aGNvaW4udjEuVmVyaWZ5U2lnbmF0dXJlUmVxdWVzdBolLnRydXRoY29pbi52MS5W'
        'ZXJpZnlTaWduYXR1cmVSZXNwb25zZQ==');
