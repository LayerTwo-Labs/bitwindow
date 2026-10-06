//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/validator.proto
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

@$core.Deprecated('Use networkDescriptor instead')
const Network$json = {
  '1': 'Network',
  '2': [
    {'1': 'NETWORK_UNSPECIFIED', '2': 0},
    {'1': 'NETWORK_UNKNOWN', '2': 1},
    {'1': 'NETWORK_MAINNET', '2': 2},
    {'1': 'NETWORK_REGTEST', '2': 3},
    {'1': 'NETWORK_SIGNET', '2': 4},
    {'1': 'NETWORK_TESTNET', '2': 5},
  ],
};

/// Descriptor for `Network`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List networkDescriptor = $convert.base64Decode(
    'CgdOZXR3b3JrEhcKE05FVFdPUktfVU5TUEVDSUZJRUQQABITCg9ORVRXT1JLX1VOS05PV04QAR'
    'ITCg9ORVRXT1JLX01BSU5ORVQQAhITCg9ORVRXT1JLX1JFR1RFU1QQAxISCg5ORVRXT1JLX1NJ'
    'R05FVBAEEhMKD05FVFdPUktfVEVTVE5FVBAF');

@$core.Deprecated('Use blockHeaderInfoDescriptor instead')
const BlockHeaderInfo$json = {
  '1': 'BlockHeaderInfo',
  '2': [
    {'1': 'block_hash', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'blockHash'},
    {'1': 'prev_block_hash', '3': 2, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'prevBlockHash'},
    {'1': 'height', '3': 3, '4': 1, '5': 13, '10': 'height'},
    {'1': 'work', '3': 4, '4': 1, '5': 11, '6': '.cusf.common.v1.ConsensusHex', '10': 'work'},
    {'1': 'timestamp', '3': 5, '4': 1, '5': 4, '10': 'timestamp'},
  ],
};

/// Descriptor for `BlockHeaderInfo`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List blockHeaderInfoDescriptor = $convert.base64Decode(
    'Cg9CbG9ja0hlYWRlckluZm8SOQoKYmxvY2tfaGFzaBgBIAEoCzIaLmN1c2YuY29tbW9uLnYxLl'
    'JldmVyc2VIZXhSCWJsb2NrSGFzaBJCCg9wcmV2X2Jsb2NrX2hhc2gYAiABKAsyGi5jdXNmLmNv'
    'bW1vbi52MS5SZXZlcnNlSGV4Ug1wcmV2QmxvY2tIYXNoEhYKBmhlaWdodBgDIAEoDVIGaGVpZ2'
    'h0EjAKBHdvcmsYBCABKAsyHC5jdXNmLmNvbW1vbi52MS5Db25zZW5zdXNIZXhSBHdvcmsSHAoJ'
    'dGltZXN0YW1wGAUgASgEUgl0aW1lc3RhbXA=');

@$core.Deprecated('Use blockInfoDescriptor instead')
const BlockInfo$json = {
  '1': 'BlockInfo',
  '9': [
    {'1': 1, '2': 2},
    {'1': 2, '2': 3},
  ],
};

/// Descriptor for `BlockInfo`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List blockInfoDescriptor = $convert.base64Decode(
    'CglCbG9ja0luZm9KBAgBEAJKBAgCEAM=');

@$core.Deprecated('Use getBlockHeaderInfoRequestDescriptor instead')
const GetBlockHeaderInfoRequest$json = {
  '1': 'GetBlockHeaderInfoRequest',
  '2': [
    {'1': 'block_hash', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'blockHash'},
    {'1': 'max_ancestors', '3': 2, '4': 1, '5': 13, '9': 0, '10': 'maxAncestors', '17': true},
  ],
  '8': [
    {'1': '_max_ancestors'},
  ],
};

/// Descriptor for `GetBlockHeaderInfoRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBlockHeaderInfoRequestDescriptor = $convert.base64Decode(
    'ChlHZXRCbG9ja0hlYWRlckluZm9SZXF1ZXN0EjkKCmJsb2NrX2hhc2gYASABKAsyGi5jdXNmLm'
    'NvbW1vbi52MS5SZXZlcnNlSGV4UglibG9ja0hhc2gSKAoNbWF4X2FuY2VzdG9ycxgCIAEoDUgA'
    'UgxtYXhBbmNlc3RvcnOIAQFCEAoOX21heF9hbmNlc3RvcnM=');

@$core.Deprecated('Use getBlockHeaderInfoResponseDescriptor instead')
const GetBlockHeaderInfoResponse$json = {
  '1': 'GetBlockHeaderInfoResponse',
  '2': [
    {'1': 'header_infos', '3': 1, '4': 3, '5': 11, '6': '.cusf.mainchain.v1.BlockHeaderInfo', '10': 'headerInfos'},
  ],
};

/// Descriptor for `GetBlockHeaderInfoResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBlockHeaderInfoResponseDescriptor = $convert.base64Decode(
    'ChpHZXRCbG9ja0hlYWRlckluZm9SZXNwb25zZRJFCgxoZWFkZXJfaW5mb3MYASADKAsyIi5jdX'
    'NmLm1haW5jaGFpbi52MS5CbG9ja0hlYWRlckluZm9SC2hlYWRlckluZm9z');

@$core.Deprecated('Use getBlockInfoRequestDescriptor instead')
const GetBlockInfoRequest$json = {
  '1': 'GetBlockInfoRequest',
  '2': [
    {'1': 'block_hash', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'blockHash'},
    {'1': 'max_ancestors', '3': 3, '4': 1, '5': 13, '9': 0, '10': 'maxAncestors', '17': true},
  ],
  '8': [
    {'1': '_max_ancestors'},
  ],
  '9': [
    {'1': 2, '2': 3},
  ],
};

/// Descriptor for `GetBlockInfoRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBlockInfoRequestDescriptor = $convert.base64Decode(
    'ChNHZXRCbG9ja0luZm9SZXF1ZXN0EjkKCmJsb2NrX2hhc2gYASABKAsyGi5jdXNmLmNvbW1vbi'
    '52MS5SZXZlcnNlSGV4UglibG9ja0hhc2gSKAoNbWF4X2FuY2VzdG9ycxgDIAEoDUgAUgxtYXhB'
    'bmNlc3RvcnOIAQFCEAoOX21heF9hbmNlc3RvcnNKBAgCEAM=');

@$core.Deprecated('Use getBlockInfoResponseDescriptor instead')
const GetBlockInfoResponse$json = {
  '1': 'GetBlockInfoResponse',
  '2': [
    {'1': 'infos', '3': 1, '4': 3, '5': 11, '6': '.cusf.mainchain.v1.GetBlockInfoResponse.Info', '10': 'infos'},
  ],
  '3': [GetBlockInfoResponse_Info$json],
};

@$core.Deprecated('Use getBlockInfoResponseDescriptor instead')
const GetBlockInfoResponse_Info$json = {
  '1': 'Info',
  '2': [
    {'1': 'header_info', '3': 1, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.BlockHeaderInfo', '10': 'headerInfo'},
    {'1': 'block_info', '3': 2, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.BlockInfo', '10': 'blockInfo'},
  ],
};

/// Descriptor for `GetBlockInfoResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBlockInfoResponseDescriptor = $convert.base64Decode(
    'ChRHZXRCbG9ja0luZm9SZXNwb25zZRJCCgVpbmZvcxgBIAMoCzIsLmN1c2YubWFpbmNoYWluLn'
    'YxLkdldEJsb2NrSW5mb1Jlc3BvbnNlLkluZm9SBWluZm9zGogBCgRJbmZvEkMKC2hlYWRlcl9p'
    'bmZvGAEgASgLMiIuY3VzZi5tYWluY2hhaW4udjEuQmxvY2tIZWFkZXJJbmZvUgpoZWFkZXJJbm'
    'ZvEjsKCmJsb2NrX2luZm8YAiABKAsyHC5jdXNmLm1haW5jaGFpbi52MS5CbG9ja0luZm9SCWJs'
    'b2NrSW5mbw==');

@$core.Deprecated('Use getChainInfoRequestDescriptor instead')
const GetChainInfoRequest$json = {
  '1': 'GetChainInfoRequest',
};

/// Descriptor for `GetChainInfoRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getChainInfoRequestDescriptor = $convert.base64Decode(
    'ChNHZXRDaGFpbkluZm9SZXF1ZXN0');

@$core.Deprecated('Use getChainInfoResponseDescriptor instead')
const GetChainInfoResponse$json = {
  '1': 'GetChainInfoResponse',
  '2': [
    {'1': 'network', '3': 1, '4': 1, '5': 14, '6': '.cusf.mainchain.v1.Network', '10': 'network'},
    {'1': 'activation_height', '3': 3, '4': 1, '5': 13, '10': 'activationHeight'},
  ],
  '9': [
    {'1': 2, '2': 3},
  ],
};

/// Descriptor for `GetChainInfoResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getChainInfoResponseDescriptor = $convert.base64Decode(
    'ChRHZXRDaGFpbkluZm9SZXNwb25zZRI0CgduZXR3b3JrGAEgASgOMhouY3VzZi5tYWluY2hhaW'
    '4udjEuTmV0d29ya1IHbmV0d29yaxIrChFhY3RpdmF0aW9uX2hlaWdodBgDIAEoDVIQYWN0aXZh'
    'dGlvbkhlaWdodEoECAIQAw==');

@$core.Deprecated('Use getChainTipRequestDescriptor instead')
const GetChainTipRequest$json = {
  '1': 'GetChainTipRequest',
};

/// Descriptor for `GetChainTipRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getChainTipRequestDescriptor = $convert.base64Decode(
    'ChJHZXRDaGFpblRpcFJlcXVlc3Q=');

@$core.Deprecated('Use getChainTipResponseDescriptor instead')
const GetChainTipResponse$json = {
  '1': 'GetChainTipResponse',
  '2': [
    {'1': 'block_header_info', '3': 1, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.BlockHeaderInfo', '10': 'blockHeaderInfo'},
  ],
};

/// Descriptor for `GetChainTipResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getChainTipResponseDescriptor = $convert.base64Decode(
    'ChNHZXRDaGFpblRpcFJlc3BvbnNlEk4KEWJsb2NrX2hlYWRlcl9pbmZvGAEgASgLMiIuY3VzZi'
    '5tYWluY2hhaW4udjEuQmxvY2tIZWFkZXJJbmZvUg9ibG9ja0hlYWRlckluZm8=');

@$core.Deprecated('Use subscribeEventsRequestDescriptor instead')
const SubscribeEventsRequest$json = {
  '1': 'SubscribeEventsRequest',
  '9': [
    {'1': 1, '2': 2},
  ],
};

/// Descriptor for `SubscribeEventsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List subscribeEventsRequestDescriptor = $convert.base64Decode(
    'ChZTdWJzY3JpYmVFdmVudHNSZXF1ZXN0SgQIARAC');

@$core.Deprecated('Use subscribeEventsResponseDescriptor instead')
const SubscribeEventsResponse$json = {
  '1': 'SubscribeEventsResponse',
  '2': [
    {'1': 'event', '3': 1, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.SubscribeEventsResponse.Event', '10': 'event'},
  ],
  '3': [SubscribeEventsResponse_Event$json],
};

@$core.Deprecated('Use subscribeEventsResponseDescriptor instead')
const SubscribeEventsResponse_Event$json = {
  '1': 'Event',
  '2': [
    {'1': 'connect_block', '3': 1, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.SubscribeEventsResponse.Event.ConnectBlock', '9': 0, '10': 'connectBlock'},
    {'1': 'disconnect_block', '3': 2, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.SubscribeEventsResponse.Event.DisconnectBlock', '9': 0, '10': 'disconnectBlock'},
  ],
  '3': [SubscribeEventsResponse_Event_ConnectBlock$json, SubscribeEventsResponse_Event_DisconnectBlock$json],
  '8': [
    {'1': 'event'},
  ],
};

@$core.Deprecated('Use subscribeEventsResponseDescriptor instead')
const SubscribeEventsResponse_Event_ConnectBlock$json = {
  '1': 'ConnectBlock',
  '2': [
    {'1': 'header_info', '3': 1, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.BlockHeaderInfo', '10': 'headerInfo'},
    {'1': 'block_info', '3': 2, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.BlockInfo', '10': 'blockInfo'},
  ],
};

@$core.Deprecated('Use subscribeEventsResponseDescriptor instead')
const SubscribeEventsResponse_Event_DisconnectBlock$json = {
  '1': 'DisconnectBlock',
  '2': [
    {'1': 'block_hash', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'blockHash'},
  ],
};

/// Descriptor for `SubscribeEventsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List subscribeEventsResponseDescriptor = $convert.base64Decode(
    'ChdTdWJzY3JpYmVFdmVudHNSZXNwb25zZRJGCgVldmVudBgBIAEoCzIwLmN1c2YubWFpbmNoYW'
    'luLnYxLlN1YnNjcmliZUV2ZW50c1Jlc3BvbnNlLkV2ZW50UgVldmVudBrGAwoFRXZlbnQSZAoN'
    'Y29ubmVjdF9ibG9jaxgBIAEoCzI9LmN1c2YubWFpbmNoYWluLnYxLlN1YnNjcmliZUV2ZW50c1'
    'Jlc3BvbnNlLkV2ZW50LkNvbm5lY3RCbG9ja0gAUgxjb25uZWN0QmxvY2sSbQoQZGlzY29ubmVj'
    'dF9ibG9jaxgCIAEoCzJALmN1c2YubWFpbmNoYWluLnYxLlN1YnNjcmliZUV2ZW50c1Jlc3Bvbn'
    'NlLkV2ZW50LkRpc2Nvbm5lY3RCbG9ja0gAUg9kaXNjb25uZWN0QmxvY2sakAEKDENvbm5lY3RC'
    'bG9jaxJDCgtoZWFkZXJfaW5mbxgBIAEoCzIiLmN1c2YubWFpbmNoYWluLnYxLkJsb2NrSGVhZG'
    'VySW5mb1IKaGVhZGVySW5mbxI7CgpibG9ja19pbmZvGAIgASgLMhwuY3VzZi5tYWluY2hhaW4u'
    'djEuQmxvY2tJbmZvUglibG9ja0luZm8aTAoPRGlzY29ubmVjdEJsb2NrEjkKCmJsb2NrX2hhc2'
    'gYASABKAsyGi5jdXNmLmNvbW1vbi52MS5SZXZlcnNlSGV4UglibG9ja0hhc2hCBwoFZXZlbnQ=');

@$core.Deprecated('Use subscribeHeaderSyncProgressRequestDescriptor instead')
const SubscribeHeaderSyncProgressRequest$json = {
  '1': 'SubscribeHeaderSyncProgressRequest',
};

/// Descriptor for `SubscribeHeaderSyncProgressRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List subscribeHeaderSyncProgressRequestDescriptor = $convert.base64Decode(
    'CiJTdWJzY3JpYmVIZWFkZXJTeW5jUHJvZ3Jlc3NSZXF1ZXN0');

@$core.Deprecated('Use subscribeHeaderSyncProgressResponseDescriptor instead')
const SubscribeHeaderSyncProgressResponse$json = {
  '1': 'SubscribeHeaderSyncProgressResponse',
  '2': [
    {'1': 'current_height', '3': 1, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '9': 0, '10': 'currentHeight', '17': true},
  ],
  '8': [
    {'1': '_current_height'},
  ],
};

/// Descriptor for `SubscribeHeaderSyncProgressResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List subscribeHeaderSyncProgressResponseDescriptor = $convert.base64Decode(
    'CiNTdWJzY3JpYmVIZWFkZXJTeW5jUHJvZ3Jlc3NSZXNwb25zZRJICg5jdXJyZW50X2hlaWdodB'
    'gBIAEoCzIcLmdvb2dsZS5wcm90b2J1Zi5VSW50MzJWYWx1ZUgAUg1jdXJyZW50SGVpZ2h0iAEB'
    'QhEKD19jdXJyZW50X2hlaWdodA==');

@$core.Deprecated('Use stopRequestDescriptor instead')
const StopRequest$json = {
  '1': 'StopRequest',
};

/// Descriptor for `StopRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List stopRequestDescriptor = $convert.base64Decode(
    'CgtTdG9wUmVxdWVzdA==');

@$core.Deprecated('Use stopResponseDescriptor instead')
const StopResponse$json = {
  '1': 'StopResponse',
};

/// Descriptor for `StopResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List stopResponseDescriptor = $convert.base64Decode(
    'CgxTdG9wUmVzcG9uc2U=');

const $core.Map<$core.String, $core.dynamic> ValidatorServiceBase$json = {
  '1': 'ValidatorService',
  '2': [
    {
      '1': 'GetBlockHeaderInfo',
      '2': '.cusf.mainchain.v1.GetBlockHeaderInfoRequest',
      '3': '.cusf.mainchain.v1.GetBlockHeaderInfoResponse',
      '4': {'34': 1},
    },
    {
      '1': 'GetBlockInfo',
      '2': '.cusf.mainchain.v1.GetBlockInfoRequest',
      '3': '.cusf.mainchain.v1.GetBlockInfoResponse',
      '4': {'34': 1},
    },
    {
      '1': 'GetChainInfo',
      '2': '.cusf.mainchain.v1.GetChainInfoRequest',
      '3': '.cusf.mainchain.v1.GetChainInfoResponse',
      '4': {'34': 1},
    },
    {
      '1': 'GetChainTip',
      '2': '.cusf.mainchain.v1.GetChainTipRequest',
      '3': '.cusf.mainchain.v1.GetChainTipResponse',
      '4': {'34': 1},
    },
    {
      '1': 'SubscribeEvents',
      '2': '.cusf.mainchain.v1.SubscribeEventsRequest',
      '3': '.cusf.mainchain.v1.SubscribeEventsResponse',
      '4': {'34': 1},
      '6': true,
    },
    {
      '1': 'SubscribeHeaderSyncProgress',
      '2': '.cusf.mainchain.v1.SubscribeHeaderSyncProgressRequest',
      '3': '.cusf.mainchain.v1.SubscribeHeaderSyncProgressResponse',
      '4': {'34': 1},
      '6': true,
    },
    {
      '1': 'Stop',
      '2': '.cusf.mainchain.v1.StopRequest',
      '3': '.cusf.mainchain.v1.StopResponse',
      '4': {'34': 2},
    },
  ],
};

@$core.Deprecated('Use validatorServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> ValidatorServiceBase$messageJson = {
  '.cusf.mainchain.v1.GetBlockHeaderInfoRequest': GetBlockHeaderInfoRequest$json,
  '.cusf.common.v1.ReverseHex': $1.ReverseHex$json,
  '.google.protobuf.StringValue': $0.StringValue$json,
  '.cusf.mainchain.v1.GetBlockHeaderInfoResponse': GetBlockHeaderInfoResponse$json,
  '.cusf.mainchain.v1.BlockHeaderInfo': BlockHeaderInfo$json,
  '.cusf.common.v1.ConsensusHex': $1.ConsensusHex$json,
  '.cusf.mainchain.v1.GetBlockInfoRequest': GetBlockInfoRequest$json,
  '.cusf.mainchain.v1.GetBlockInfoResponse': GetBlockInfoResponse$json,
  '.cusf.mainchain.v1.GetBlockInfoResponse.Info': GetBlockInfoResponse_Info$json,
  '.cusf.mainchain.v1.BlockInfo': BlockInfo$json,
  '.cusf.mainchain.v1.GetChainInfoRequest': GetChainInfoRequest$json,
  '.cusf.mainchain.v1.GetChainInfoResponse': GetChainInfoResponse$json,
  '.cusf.mainchain.v1.GetChainTipRequest': GetChainTipRequest$json,
  '.cusf.mainchain.v1.GetChainTipResponse': GetChainTipResponse$json,
  '.cusf.mainchain.v1.SubscribeEventsRequest': SubscribeEventsRequest$json,
  '.cusf.mainchain.v1.SubscribeEventsResponse': SubscribeEventsResponse$json,
  '.cusf.mainchain.v1.SubscribeEventsResponse.Event': SubscribeEventsResponse_Event$json,
  '.cusf.mainchain.v1.SubscribeEventsResponse.Event.ConnectBlock': SubscribeEventsResponse_Event_ConnectBlock$json,
  '.cusf.mainchain.v1.SubscribeEventsResponse.Event.DisconnectBlock': SubscribeEventsResponse_Event_DisconnectBlock$json,
  '.cusf.mainchain.v1.SubscribeHeaderSyncProgressRequest': SubscribeHeaderSyncProgressRequest$json,
  '.cusf.mainchain.v1.SubscribeHeaderSyncProgressResponse': SubscribeHeaderSyncProgressResponse$json,
  '.google.protobuf.UInt32Value': $0.UInt32Value$json,
  '.cusf.mainchain.v1.StopRequest': StopRequest$json,
  '.cusf.mainchain.v1.StopResponse': StopResponse$json,
};

/// Descriptor for `ValidatorService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List validatorServiceDescriptor = $convert.base64Decode(
    'ChBWYWxpZGF0b3JTZXJ2aWNlEnYKEkdldEJsb2NrSGVhZGVySW5mbxIsLmN1c2YubWFpbmNoYW'
    'luLnYxLkdldEJsb2NrSGVhZGVySW5mb1JlcXVlc3QaLS5jdXNmLm1haW5jaGFpbi52MS5HZXRC'
    'bG9ja0hlYWRlckluZm9SZXNwb25zZSIDkAIBEmQKDEdldEJsb2NrSW5mbxImLmN1c2YubWFpbm'
    'NoYWluLnYxLkdldEJsb2NrSW5mb1JlcXVlc3QaJy5jdXNmLm1haW5jaGFpbi52MS5HZXRCbG9j'
    'a0luZm9SZXNwb25zZSIDkAIBEmQKDEdldENoYWluSW5mbxImLmN1c2YubWFpbmNoYWluLnYxLk'
    'dldENoYWluSW5mb1JlcXVlc3QaJy5jdXNmLm1haW5jaGFpbi52MS5HZXRDaGFpbkluZm9SZXNw'
    'b25zZSIDkAIBEmEKC0dldENoYWluVGlwEiUuY3VzZi5tYWluY2hhaW4udjEuR2V0Q2hhaW5UaX'
    'BSZXF1ZXN0GiYuY3VzZi5tYWluY2hhaW4udjEuR2V0Q2hhaW5UaXBSZXNwb25zZSIDkAIBEm8K'
    'D1N1YnNjcmliZUV2ZW50cxIpLmN1c2YubWFpbmNoYWluLnYxLlN1YnNjcmliZUV2ZW50c1JlcX'
    'Vlc3QaKi5jdXNmLm1haW5jaGFpbi52MS5TdWJzY3JpYmVFdmVudHNSZXNwb25zZSIDkAIBMAES'
    'kwEKG1N1YnNjcmliZUhlYWRlclN5bmNQcm9ncmVzcxI1LmN1c2YubWFpbmNoYWluLnYxLlN1Yn'
    'NjcmliZUhlYWRlclN5bmNQcm9ncmVzc1JlcXVlc3QaNi5jdXNmLm1haW5jaGFpbi52MS5TdWJz'
    'Y3JpYmVIZWFkZXJTeW5jUHJvZ3Jlc3NSZXNwb25zZSIDkAIBMAESTAoEU3RvcBIeLmN1c2YubW'
    'FpbmNoYWluLnYxLlN0b3BSZXF1ZXN0Gh8uY3VzZi5tYWluY2hhaW4udjEuU3RvcFJlc3BvbnNl'
    'IgOQAgI=');

