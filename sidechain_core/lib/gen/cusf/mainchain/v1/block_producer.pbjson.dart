// This is a generated file - do not edit.
//
// Generated from cusf/mainchain/v1/block_producer.proto.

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

import '../../common/v1/common.pbjson.dart' as $2;
import 'common.pbjson.dart' as $1;

@$core.Deprecated('Use ackAllProposalsPolicyDescriptor instead')
const AckAllProposalsPolicy$json = {
  '1': 'AckAllProposalsPolicy',
  '2': [
    {'1': 'ACK_ALL_PROPOSALS_POLICY_UNSPECIFIED', '2': 0},
    {'1': 'ACK_ALL_PROPOSALS_POLICY_NONE', '2': 1},
    {'1': 'ACK_ALL_PROPOSALS_POLICY_NEW_SLOTS', '2': 2},
    {'1': 'ACK_ALL_PROPOSALS_POLICY_ALL', '2': 3},
  ],
};

/// Descriptor for `AckAllProposalsPolicy`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List ackAllProposalsPolicyDescriptor =
    $convert.base64Decode('ChVBY2tBbGxQcm9wb3NhbHNQb2xpY3kSKAokQUNLX0FMTF9QUk9QT1NBTFNfUE9MSUNZX1VOU1'
        'BFQ0lGSUVEEAASIQodQUNLX0FMTF9QUk9QT1NBTFNfUE9MSUNZX05PTkUQARImCiJBQ0tfQUxM'
        'X1BST1BPU0FMU19QT0xJQ1lfTkVXX1NMT1RTEAISIAocQUNLX0FMTF9QUk9QT1NBTFNfUE9MSU'
        'NZX0FMTBAD');

@$core.Deprecated('Use withdrawalBundlePolicyDescriptor instead')
const WithdrawalBundlePolicy$json = {
  '1': 'WithdrawalBundlePolicy',
  '2': [
    {'1': 'WITHDRAWAL_BUNDLE_POLICY_UNSPECIFIED', '2': 0},
    {'1': 'WITHDRAWAL_BUNDLE_POLICY_NONE', '2': 1},
    {'1': 'WITHDRAWAL_BUNDLE_POLICY_KNOWN', '2': 2},
    {'1': 'WITHDRAWAL_BUNDLE_POLICY_ALL', '2': 3},
    {'1': 'WITHDRAWAL_BUNDLE_POLICY_ALARM', '2': 4},
  ],
};

/// Descriptor for `WithdrawalBundlePolicy`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List withdrawalBundlePolicyDescriptor =
    $convert.base64Decode('ChZXaXRoZHJhd2FsQnVuZGxlUG9saWN5EigKJFdJVEhEUkFXQUxfQlVORExFX1BPTElDWV9VTl'
        'NQRUNJRklFRBAAEiEKHVdJVEhEUkFXQUxfQlVORExFX1BPTElDWV9OT05FEAESIgoeV0lUSERS'
        'QVdBTF9CVU5ETEVfUE9MSUNZX0tOT1dOEAISIAocV0lUSERSQVdBTF9CVU5ETEVfUE9MSUNZX0'
        'FMTBADEiIKHldJVEhEUkFXQUxfQlVORExFX1BPTElDWV9BTEFSTRAE');

@$core.Deprecated('Use createSidechainProposalRequestDescriptor instead')
const CreateSidechainProposalRequest$json = {
  '1': 'CreateSidechainProposalRequest',
  '2': [
    {'1': 'sidechain_id', '3': 1, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'sidechainId'},
    {'1': 'declaration', '3': 2, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.SidechainDeclaration', '10': 'declaration'},
  ],
};

/// Descriptor for `CreateSidechainProposalRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createSidechainProposalRequestDescriptor =
    $convert.base64Decode('Ch5DcmVhdGVTaWRlY2hhaW5Qcm9wb3NhbFJlcXVlc3QSPwoMc2lkZWNoYWluX2lkGAEgASgLMh'
        'wuZ29vZ2xlLnByb3RvYnVmLlVJbnQzMlZhbHVlUgtzaWRlY2hhaW5JZBJJCgtkZWNsYXJhdGlv'
        'bhgCIAEoCzInLmN1c2YubWFpbmNoYWluLnYxLlNpZGVjaGFpbkRlY2xhcmF0aW9uUgtkZWNsYX'
        'JhdGlvbg==');

@$core.Deprecated('Use createSidechainProposalResponseDescriptor instead')
const CreateSidechainProposalResponse$json = {
  '1': 'CreateSidechainProposalResponse',
  '2': [
    {
      '1': 'confirmed',
      '3': 1,
      '4': 1,
      '5': 11,
      '6': '.cusf.mainchain.v1.CreateSidechainProposalResponse.Confirmed',
      '9': 0,
      '10': 'confirmed'
    },
    {
      '1': 'not_confirmed',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.cusf.mainchain.v1.CreateSidechainProposalResponse.NotConfirmed',
      '9': 0,
      '10': 'notConfirmed'
    },
  ],
  '3': [CreateSidechainProposalResponse_Confirmed$json, CreateSidechainProposalResponse_NotConfirmed$json],
  '8': [
    {'1': 'event'},
  ],
};

@$core.Deprecated('Use createSidechainProposalResponseDescriptor instead')
const CreateSidechainProposalResponse_Confirmed$json = {
  '1': 'Confirmed',
  '2': [
    {'1': 'block_hash', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'blockHash'},
    {'1': 'confirmations', '3': 2, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'confirmations'},
    {'1': 'height', '3': 3, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'height'},
    {'1': 'outpoint', '3': 4, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.OutPoint', '10': 'outpoint'},
    {'1': 'prev_block_hash', '3': 5, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'prevBlockHash'},
  ],
};

@$core.Deprecated('Use createSidechainProposalResponseDescriptor instead')
const CreateSidechainProposalResponse_NotConfirmed$json = {
  '1': 'NotConfirmed',
  '2': [
    {'1': 'block_hash', '3': 1, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'blockHash'},
    {'1': 'height', '3': 2, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'height'},
    {'1': 'prev_block_hash', '3': 3, '4': 1, '5': 11, '6': '.cusf.common.v1.ReverseHex', '10': 'prevBlockHash'},
  ],
};

/// Descriptor for `CreateSidechainProposalResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createSidechainProposalResponseDescriptor =
    $convert.base64Decode('Ch9DcmVhdGVTaWRlY2hhaW5Qcm9wb3NhbFJlc3BvbnNlElwKCWNvbmZpcm1lZBgBIAEoCzI8Lm'
        'N1c2YubWFpbmNoYWluLnYxLkNyZWF0ZVNpZGVjaGFpblByb3Bvc2FsUmVzcG9uc2UuQ29uZmly'
        'bWVkSABSCWNvbmZpcm1lZBJmCg1ub3RfY29uZmlybWVkGAIgASgLMj8uY3VzZi5tYWluY2hhaW'
        '4udjEuQ3JlYXRlU2lkZWNoYWluUHJvcG9zYWxSZXNwb25zZS5Ob3RDb25maXJtZWRIAFIMbm90'
        'Q29uZmlybWVkGr0CCglDb25maXJtZWQSOQoKYmxvY2tfaGFzaBgBIAEoCzIaLmN1c2YuY29tbW'
        '9uLnYxLlJldmVyc2VIZXhSCWJsb2NrSGFzaBJCCg1jb25maXJtYXRpb25zGAIgASgLMhwuZ29v'
        'Z2xlLnByb3RvYnVmLlVJbnQzMlZhbHVlUg1jb25maXJtYXRpb25zEjQKBmhlaWdodBgDIAEoCz'
        'IcLmdvb2dsZS5wcm90b2J1Zi5VSW50MzJWYWx1ZVIGaGVpZ2h0EjcKCG91dHBvaW50GAQgASgL'
        'MhsuY3VzZi5tYWluY2hhaW4udjEuT3V0UG9pbnRSCG91dHBvaW50EkIKD3ByZXZfYmxvY2tfaG'
        'FzaBgFIAEoCzIaLmN1c2YuY29tbW9uLnYxLlJldmVyc2VIZXhSDXByZXZCbG9ja0hhc2gawwEK'
        'DE5vdENvbmZpcm1lZBI5CgpibG9ja19oYXNoGAEgASgLMhouY3VzZi5jb21tb24udjEuUmV2ZX'
        'JzZUhleFIJYmxvY2tIYXNoEjQKBmhlaWdodBgCIAEoCzIcLmdvb2dsZS5wcm90b2J1Zi5VSW50'
        'MzJWYWx1ZVIGaGVpZ2h0EkIKD3ByZXZfYmxvY2tfaGFzaBgDIAEoCzIaLmN1c2YuY29tbW9uLn'
        'YxLlJldmVyc2VIZXhSDXByZXZCbG9ja0hhc2hCBwoFZXZlbnQ=');

@$core.Deprecated('Use submitSidechainProposalRequestDescriptor instead')
const SubmitSidechainProposalRequest$json = {
  '1': 'SubmitSidechainProposalRequest',
  '2': [
    {'1': 'sidechain_id', '3': 1, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'sidechainId'},
    {'1': 'declaration', '3': 2, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.SidechainDeclaration', '10': 'declaration'},
  ],
};

/// Descriptor for `SubmitSidechainProposalRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List submitSidechainProposalRequestDescriptor =
    $convert.base64Decode('Ch5TdWJtaXRTaWRlY2hhaW5Qcm9wb3NhbFJlcXVlc3QSPwoMc2lkZWNoYWluX2lkGAEgASgLMh'
        'wuZ29vZ2xlLnByb3RvYnVmLlVJbnQzMlZhbHVlUgtzaWRlY2hhaW5JZBJJCgtkZWNsYXJhdGlv'
        'bhgCIAEoCzInLmN1c2YubWFpbmNoYWluLnYxLlNpZGVjaGFpbkRlY2xhcmF0aW9uUgtkZWNsYX'
        'JhdGlvbg==');

@$core.Deprecated('Use submitSidechainProposalResponseDescriptor instead')
const SubmitSidechainProposalResponse$json = {
  '1': 'SubmitSidechainProposalResponse',
};

/// Descriptor for `SubmitSidechainProposalResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List submitSidechainProposalResponseDescriptor =
    $convert.base64Decode('Ch9TdWJtaXRTaWRlY2hhaW5Qcm9wb3NhbFJlc3BvbnNl');

@$core.Deprecated('Use sidechainAckDescriptor instead')
const SidechainAck$json = {
  '1': 'SidechainAck',
  '2': [
    {'1': 'sidechain_number', '3': 1, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'sidechainNumber'},
    {
      '1': 'description_sha256d_hash',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.cusf.common.v1.ReverseHex',
      '10': 'descriptionSha256dHash'
    },
  ],
};

/// Descriptor for `SidechainAck`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sidechainAckDescriptor =
    $convert.base64Decode('CgxTaWRlY2hhaW5BY2sSRwoQc2lkZWNoYWluX251bWJlchgBIAEoCzIcLmdvb2dsZS5wcm90b2'
        'J1Zi5VSW50MzJWYWx1ZVIPc2lkZWNoYWluTnVtYmVyElQKGGRlc2NyaXB0aW9uX3NoYTI1NmRf'
        'aGFzaBgCIAEoCzIaLmN1c2YuY29tbW9uLnYxLlJldmVyc2VIZXhSFmRlc2NyaXB0aW9uU2hhMj'
        'U2ZEhhc2g=');

@$core.Deprecated('Use setSidechainAckRequestDescriptor instead')
const SetSidechainAckRequest$json = {
  '1': 'SetSidechainAckRequest',
  '2': [
    {'1': 'sidechain_number', '3': 1, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'sidechainNumber'},
    {
      '1': 'description_sha256d_hash',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.cusf.common.v1.ReverseHex',
      '10': 'descriptionSha256dHash'
    },
    {'1': 'ack', '3': 3, '4': 1, '5': 8, '10': 'ack'},
  ],
};

/// Descriptor for `SetSidechainAckRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setSidechainAckRequestDescriptor =
    $convert.base64Decode('ChZTZXRTaWRlY2hhaW5BY2tSZXF1ZXN0EkcKEHNpZGVjaGFpbl9udW1iZXIYASABKAsyHC5nb2'
        '9nbGUucHJvdG9idWYuVUludDMyVmFsdWVSD3NpZGVjaGFpbk51bWJlchJUChhkZXNjcmlwdGlv'
        'bl9zaGEyNTZkX2hhc2gYAiABKAsyGi5jdXNmLmNvbW1vbi52MS5SZXZlcnNlSGV4UhZkZXNjcm'
        'lwdGlvblNoYTI1NmRIYXNoEhAKA2FjaxgDIAEoCFIDYWNr');

@$core.Deprecated('Use setSidechainAckResponseDescriptor instead')
const SetSidechainAckResponse$json = {
  '1': 'SetSidechainAckResponse',
};

/// Descriptor for `SetSidechainAckResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setSidechainAckResponseDescriptor =
    $convert.base64Decode('ChdTZXRTaWRlY2hhaW5BY2tSZXNwb25zZQ==');

@$core.Deprecated('Use setAckAllProposalsRequestDescriptor instead')
const SetAckAllProposalsRequest$json = {
  '1': 'SetAckAllProposalsRequest',
  '2': [
    {'1': 'policy', '3': 2, '4': 1, '5': 14, '6': '.cusf.mainchain.v1.AckAllProposalsPolicy', '10': 'policy'},
  ],
  '9': [
    {'1': 1, '2': 2},
  ],
  '10': ['ack_all'],
};

/// Descriptor for `SetAckAllProposalsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setAckAllProposalsRequestDescriptor =
    $convert.base64Decode('ChlTZXRBY2tBbGxQcm9wb3NhbHNSZXF1ZXN0EkAKBnBvbGljeRgCIAEoDjIoLmN1c2YubWFpbm'
        'NoYWluLnYxLkFja0FsbFByb3Bvc2Fsc1BvbGljeVIGcG9saWN5SgQIARACUgdhY2tfYWxs');

@$core.Deprecated('Use setAckAllProposalsResponseDescriptor instead')
const SetAckAllProposalsResponse$json = {
  '1': 'SetAckAllProposalsResponse',
};

/// Descriptor for `SetAckAllProposalsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setAckAllProposalsResponseDescriptor =
    $convert.base64Decode('ChpTZXRBY2tBbGxQcm9wb3NhbHNSZXNwb25zZQ==');

@$core.Deprecated('Use setWithdrawalBundlePolicyRequestDescriptor instead')
const SetWithdrawalBundlePolicyRequest$json = {
  '1': 'SetWithdrawalBundlePolicyRequest',
  '2': [
    {'1': 'policy', '3': 1, '4': 1, '5': 14, '6': '.cusf.mainchain.v1.WithdrawalBundlePolicy', '10': 'policy'},
  ],
};

/// Descriptor for `SetWithdrawalBundlePolicyRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setWithdrawalBundlePolicyRequestDescriptor =
    $convert.base64Decode('CiBTZXRXaXRoZHJhd2FsQnVuZGxlUG9saWN5UmVxdWVzdBJBCgZwb2xpY3kYASABKA4yKS5jdX'
        'NmLm1haW5jaGFpbi52MS5XaXRoZHJhd2FsQnVuZGxlUG9saWN5UgZwb2xpY3k=');

@$core.Deprecated('Use setWithdrawalBundlePolicyResponseDescriptor instead')
const SetWithdrawalBundlePolicyResponse$json = {
  '1': 'SetWithdrawalBundlePolicyResponse',
};

/// Descriptor for `SetWithdrawalBundlePolicyResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setWithdrawalBundlePolicyResponseDescriptor =
    $convert.base64Decode('CiFTZXRXaXRoZHJhd2FsQnVuZGxlUG9saWN5UmVzcG9uc2U=');

@$core.Deprecated('Use withdrawalBundleAckDescriptor instead')
const WithdrawalBundleAck$json = {
  '1': 'WithdrawalBundleAck',
  '2': [
    {'1': 'sidechain_number', '3': 1, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'sidechainNumber'},
    {'1': 'm6id', '3': 2, '4': 1, '5': 11, '6': '.cusf.common.v1.ConsensusHex', '10': 'm6id'},
  ],
};

/// Descriptor for `WithdrawalBundleAck`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List withdrawalBundleAckDescriptor =
    $convert.base64Decode('ChNXaXRoZHJhd2FsQnVuZGxlQWNrEkcKEHNpZGVjaGFpbl9udW1iZXIYASABKAsyHC5nb29nbG'
        'UucHJvdG9idWYuVUludDMyVmFsdWVSD3NpZGVjaGFpbk51bWJlchIwCgRtNmlkGAIgASgLMhwu'
        'Y3VzZi5jb21tb24udjEuQ29uc2Vuc3VzSGV4UgRtNmlk');

@$core.Deprecated('Use setWithdrawalBundleAckRequestDescriptor instead')
const SetWithdrawalBundleAckRequest$json = {
  '1': 'SetWithdrawalBundleAckRequest',
  '2': [
    {'1': 'sidechain_number', '3': 1, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'sidechainNumber'},
    {'1': 'm6id', '3': 2, '4': 1, '5': 11, '6': '.cusf.common.v1.ConsensusHex', '10': 'm6id'},
    {'1': 'ack', '3': 3, '4': 1, '5': 8, '10': 'ack'},
  ],
};

/// Descriptor for `SetWithdrawalBundleAckRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setWithdrawalBundleAckRequestDescriptor =
    $convert.base64Decode('Ch1TZXRXaXRoZHJhd2FsQnVuZGxlQWNrUmVxdWVzdBJHChBzaWRlY2hhaW5fbnVtYmVyGAEgAS'
        'gLMhwuZ29vZ2xlLnByb3RvYnVmLlVJbnQzMlZhbHVlUg9zaWRlY2hhaW5OdW1iZXISMAoEbTZp'
        'ZBgCIAEoCzIcLmN1c2YuY29tbW9uLnYxLkNvbnNlbnN1c0hleFIEbTZpZBIQCgNhY2sYAyABKA'
        'hSA2Fjaw==');

@$core.Deprecated('Use setWithdrawalBundleAckResponseDescriptor instead')
const SetWithdrawalBundleAckResponse$json = {
  '1': 'SetWithdrawalBundleAckResponse',
};

/// Descriptor for `SetWithdrawalBundleAckResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setWithdrawalBundleAckResponseDescriptor =
    $convert.base64Decode('Ch5TZXRXaXRoZHJhd2FsQnVuZGxlQWNrUmVzcG9uc2U=');

@$core.Deprecated('Use getBlockProducerStateRequestDescriptor instead')
const GetBlockProducerStateRequest$json = {
  '1': 'GetBlockProducerStateRequest',
};

/// Descriptor for `GetBlockProducerStateRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBlockProducerStateRequestDescriptor =
    $convert.base64Decode('ChxHZXRCbG9ja1Byb2R1Y2VyU3RhdGVSZXF1ZXN0');

@$core.Deprecated('Use pendingSidechainProposalDescriptor instead')
const PendingSidechainProposal$json = {
  '1': 'PendingSidechainProposal',
  '2': [
    {'1': 'sidechain_number', '3': 1, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'sidechainNumber'},
    {
      '1': 'description_sha256d_hash',
      '3': 2,
      '4': 1,
      '5': 11,
      '6': '.cusf.common.v1.ReverseHex',
      '10': 'descriptionSha256dHash'
    },
    {'1': 'declaration', '3': 3, '4': 1, '5': 11, '6': '.cusf.mainchain.v1.SidechainDeclaration', '10': 'declaration'},
    {'1': 'description', '3': 4, '4': 1, '5': 11, '6': '.cusf.common.v1.Hex', '10': 'description'},
  ],
};

/// Descriptor for `PendingSidechainProposal`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List pendingSidechainProposalDescriptor =
    $convert.base64Decode('ChhQZW5kaW5nU2lkZWNoYWluUHJvcG9zYWwSRwoQc2lkZWNoYWluX251bWJlchgBIAEoCzIcLm'
        'dvb2dsZS5wcm90b2J1Zi5VSW50MzJWYWx1ZVIPc2lkZWNoYWluTnVtYmVyElQKGGRlc2NyaXB0'
        'aW9uX3NoYTI1NmRfaGFzaBgCIAEoCzIaLmN1c2YuY29tbW9uLnYxLlJldmVyc2VIZXhSFmRlc2'
        'NyaXB0aW9uU2hhMjU2ZEhhc2gSSQoLZGVjbGFyYXRpb24YAyABKAsyJy5jdXNmLm1haW5jaGFp'
        'bi52MS5TaWRlY2hhaW5EZWNsYXJhdGlvblILZGVjbGFyYXRpb24SNQoLZGVzY3JpcHRpb24YBC'
        'ABKAsyEy5jdXNmLmNvbW1vbi52MS5IZXhSC2Rlc2NyaXB0aW9u');

@$core.Deprecated('Use getBlockProducerStateResponseDescriptor instead')
const GetBlockProducerStateResponse$json = {
  '1': 'GetBlockProducerStateResponse',
  '2': [
    {
      '1': 'pending_proposals',
      '3': 1,
      '4': 3,
      '5': 11,
      '6': '.cusf.mainchain.v1.PendingSidechainProposal',
      '10': 'pendingProposals'
    },
    {'1': 'explicit_acks', '3': 3, '4': 3, '5': 11, '6': '.cusf.mainchain.v1.SidechainAck', '10': 'explicitAcks'},
    {'1': 'ack_policy', '3': 4, '4': 1, '5': 14, '6': '.cusf.mainchain.v1.AckAllProposalsPolicy', '10': 'ackPolicy'},
    {
      '1': 'withdrawal_bundle_policy',
      '3': 5,
      '4': 1,
      '5': 14,
      '6': '.cusf.mainchain.v1.WithdrawalBundlePolicy',
      '10': 'withdrawalBundlePolicy'
    },
    {
      '1': 'explicit_bundle_acks',
      '3': 6,
      '4': 3,
      '5': 11,
      '6': '.cusf.mainchain.v1.WithdrawalBundleAck',
      '10': 'explicitBundleAcks'
    },
  ],
  '9': [
    {'1': 2, '2': 3},
  ],
  '10': ['ack_all_proposals'],
};

/// Descriptor for `GetBlockProducerStateResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBlockProducerStateResponseDescriptor =
    $convert.base64Decode('Ch1HZXRCbG9ja1Byb2R1Y2VyU3RhdGVSZXNwb25zZRJYChFwZW5kaW5nX3Byb3Bvc2FscxgBIA'
        'MoCzIrLmN1c2YubWFpbmNoYWluLnYxLlBlbmRpbmdTaWRlY2hhaW5Qcm9wb3NhbFIQcGVuZGlu'
        'Z1Byb3Bvc2FscxJECg1leHBsaWNpdF9hY2tzGAMgAygLMh8uY3VzZi5tYWluY2hhaW4udjEuU2'
        'lkZWNoYWluQWNrUgxleHBsaWNpdEFja3MSRwoKYWNrX3BvbGljeRgEIAEoDjIoLmN1c2YubWFp'
        'bmNoYWluLnYxLkFja0FsbFByb3Bvc2Fsc1BvbGljeVIJYWNrUG9saWN5EmMKGHdpdGhkcmF3YW'
        'xfYnVuZGxlX3BvbGljeRgFIAEoDjIpLmN1c2YubWFpbmNoYWluLnYxLldpdGhkcmF3YWxCdW5k'
        'bGVQb2xpY3lSFndpdGhkcmF3YWxCdW5kbGVQb2xpY3kSWAoUZXhwbGljaXRfYnVuZGxlX2Fja3'
        'MYBiADKAsyJi5jdXNmLm1haW5jaGFpbi52MS5XaXRoZHJhd2FsQnVuZGxlQWNrUhJleHBsaWNp'
        'dEJ1bmRsZUFja3NKBAgCEANSEWFja19hbGxfcHJvcG9zYWxz');

@$core.Deprecated('Use proposeWithdrawalBundleRequestDescriptor instead')
const ProposeWithdrawalBundleRequest$json = {
  '1': 'ProposeWithdrawalBundleRequest',
  '2': [
    {'1': 'sidechain_id', '3': 1, '4': 1, '5': 11, '6': '.google.protobuf.UInt32Value', '10': 'sidechainId'},
    {'1': 'transaction', '3': 2, '4': 1, '5': 11, '6': '.google.protobuf.BytesValue', '10': 'transaction'},
  ],
};

/// Descriptor for `ProposeWithdrawalBundleRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List proposeWithdrawalBundleRequestDescriptor =
    $convert.base64Decode('Ch5Qcm9wb3NlV2l0aGRyYXdhbEJ1bmRsZVJlcXVlc3QSPwoMc2lkZWNoYWluX2lkGAEgASgLMh'
        'wuZ29vZ2xlLnByb3RvYnVmLlVJbnQzMlZhbHVlUgtzaWRlY2hhaW5JZBI9Cgt0cmFuc2FjdGlv'
        'bhgCIAEoCzIbLmdvb2dsZS5wcm90b2J1Zi5CeXRlc1ZhbHVlUgt0cmFuc2FjdGlvbg==');

@$core.Deprecated('Use proposeWithdrawalBundleResponseDescriptor instead')
const ProposeWithdrawalBundleResponse$json = {
  '1': 'ProposeWithdrawalBundleResponse',
};

/// Descriptor for `ProposeWithdrawalBundleResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List proposeWithdrawalBundleResponseDescriptor =
    $convert.base64Decode('Ch9Qcm9wb3NlV2l0aGRyYXdhbEJ1bmRsZVJlc3BvbnNl');

const $core.Map<$core.String, $core.dynamic> BlockProducerServiceBase$json = {
  '1': 'BlockProducerService',
  '2': [
    {
      '1': 'CreateSidechainProposal',
      '2': '.cusf.mainchain.v1.CreateSidechainProposalRequest',
      '3': '.cusf.mainchain.v1.CreateSidechainProposalResponse',
      '6': true
    },
    {
      '1': 'SubmitSidechainProposal',
      '2': '.cusf.mainchain.v1.SubmitSidechainProposalRequest',
      '3': '.cusf.mainchain.v1.SubmitSidechainProposalResponse'
    },
    {
      '1': 'SetSidechainAck',
      '2': '.cusf.mainchain.v1.SetSidechainAckRequest',
      '3': '.cusf.mainchain.v1.SetSidechainAckResponse'
    },
    {
      '1': 'SetAckAllProposals',
      '2': '.cusf.mainchain.v1.SetAckAllProposalsRequest',
      '3': '.cusf.mainchain.v1.SetAckAllProposalsResponse'
    },
    {
      '1': 'SetWithdrawalBundleAck',
      '2': '.cusf.mainchain.v1.SetWithdrawalBundleAckRequest',
      '3': '.cusf.mainchain.v1.SetWithdrawalBundleAckResponse'
    },
    {
      '1': 'SetWithdrawalBundlePolicy',
      '2': '.cusf.mainchain.v1.SetWithdrawalBundlePolicyRequest',
      '3': '.cusf.mainchain.v1.SetWithdrawalBundlePolicyResponse'
    },
    {
      '1': 'ProposeWithdrawalBundle',
      '2': '.cusf.mainchain.v1.ProposeWithdrawalBundleRequest',
      '3': '.cusf.mainchain.v1.ProposeWithdrawalBundleResponse',
      '4': {'34': 2},
    },
    {
      '1': 'GetBlockProducerState',
      '2': '.cusf.mainchain.v1.GetBlockProducerStateRequest',
      '3': '.cusf.mainchain.v1.GetBlockProducerStateResponse',
      '4': {'34': 1},
    },
  ],
};

@$core.Deprecated('Use blockProducerServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> BlockProducerServiceBase$messageJson = {
  '.cusf.mainchain.v1.CreateSidechainProposalRequest': CreateSidechainProposalRequest$json,
  '.google.protobuf.UInt32Value': $0.UInt32Value$json,
  '.cusf.mainchain.v1.SidechainDeclaration': $1.SidechainDeclaration$json,
  '.cusf.mainchain.v1.SidechainDeclaration.V0': $1.SidechainDeclaration_V0$json,
  '.google.protobuf.StringValue': $0.StringValue$json,
  '.cusf.common.v1.ConsensusHex': $2.ConsensusHex$json,
  '.cusf.common.v1.Hex': $2.Hex$json,
  '.cusf.mainchain.v1.CreateSidechainProposalResponse': CreateSidechainProposalResponse$json,
  '.cusf.mainchain.v1.CreateSidechainProposalResponse.Confirmed': CreateSidechainProposalResponse_Confirmed$json,
  '.cusf.common.v1.ReverseHex': $2.ReverseHex$json,
  '.cusf.mainchain.v1.OutPoint': $1.OutPoint$json,
  '.cusf.mainchain.v1.CreateSidechainProposalResponse.NotConfirmed': CreateSidechainProposalResponse_NotConfirmed$json,
  '.cusf.mainchain.v1.SubmitSidechainProposalRequest': SubmitSidechainProposalRequest$json,
  '.cusf.mainchain.v1.SubmitSidechainProposalResponse': SubmitSidechainProposalResponse$json,
  '.cusf.mainchain.v1.SetSidechainAckRequest': SetSidechainAckRequest$json,
  '.cusf.mainchain.v1.SetSidechainAckResponse': SetSidechainAckResponse$json,
  '.cusf.mainchain.v1.SetAckAllProposalsRequest': SetAckAllProposalsRequest$json,
  '.cusf.mainchain.v1.SetAckAllProposalsResponse': SetAckAllProposalsResponse$json,
  '.cusf.mainchain.v1.SetWithdrawalBundleAckRequest': SetWithdrawalBundleAckRequest$json,
  '.cusf.mainchain.v1.SetWithdrawalBundleAckResponse': SetWithdrawalBundleAckResponse$json,
  '.cusf.mainchain.v1.SetWithdrawalBundlePolicyRequest': SetWithdrawalBundlePolicyRequest$json,
  '.cusf.mainchain.v1.SetWithdrawalBundlePolicyResponse': SetWithdrawalBundlePolicyResponse$json,
  '.cusf.mainchain.v1.ProposeWithdrawalBundleRequest': ProposeWithdrawalBundleRequest$json,
  '.google.protobuf.BytesValue': $0.BytesValue$json,
  '.cusf.mainchain.v1.ProposeWithdrawalBundleResponse': ProposeWithdrawalBundleResponse$json,
  '.cusf.mainchain.v1.GetBlockProducerStateRequest': GetBlockProducerStateRequest$json,
  '.cusf.mainchain.v1.GetBlockProducerStateResponse': GetBlockProducerStateResponse$json,
  '.cusf.mainchain.v1.PendingSidechainProposal': PendingSidechainProposal$json,
  '.cusf.mainchain.v1.SidechainAck': SidechainAck$json,
  '.cusf.mainchain.v1.WithdrawalBundleAck': WithdrawalBundleAck$json,
};

/// Descriptor for `BlockProducerService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List blockProducerServiceDescriptor =
    $convert.base64Decode('ChRCbG9ja1Byb2R1Y2VyU2VydmljZRKCAQoXQ3JlYXRlU2lkZWNoYWluUHJvcG9zYWwSMS5jdX'
        'NmLm1haW5jaGFpbi52MS5DcmVhdGVTaWRlY2hhaW5Qcm9wb3NhbFJlcXVlc3QaMi5jdXNmLm1h'
        'aW5jaGFpbi52MS5DcmVhdGVTaWRlY2hhaW5Qcm9wb3NhbFJlc3BvbnNlMAESgAEKF1N1Ym1pdF'
        'NpZGVjaGFpblByb3Bvc2FsEjEuY3VzZi5tYWluY2hhaW4udjEuU3VibWl0U2lkZWNoYWluUHJv'
        'cG9zYWxSZXF1ZXN0GjIuY3VzZi5tYWluY2hhaW4udjEuU3VibWl0U2lkZWNoYWluUHJvcG9zYW'
        'xSZXNwb25zZRJoCg9TZXRTaWRlY2hhaW5BY2sSKS5jdXNmLm1haW5jaGFpbi52MS5TZXRTaWRl'
        'Y2hhaW5BY2tSZXF1ZXN0GiouY3VzZi5tYWluY2hhaW4udjEuU2V0U2lkZWNoYWluQWNrUmVzcG'
        '9uc2UScQoSU2V0QWNrQWxsUHJvcG9zYWxzEiwuY3VzZi5tYWluY2hhaW4udjEuU2V0QWNrQWxs'
        'UHJvcG9zYWxzUmVxdWVzdBotLmN1c2YubWFpbmNoYWluLnYxLlNldEFja0FsbFByb3Bvc2Fsc1'
        'Jlc3BvbnNlEn0KFlNldFdpdGhkcmF3YWxCdW5kbGVBY2sSMC5jdXNmLm1haW5jaGFpbi52MS5T'
        'ZXRXaXRoZHJhd2FsQnVuZGxlQWNrUmVxdWVzdBoxLmN1c2YubWFpbmNoYWluLnYxLlNldFdpdG'
        'hkcmF3YWxCdW5kbGVBY2tSZXNwb25zZRKGAQoZU2V0V2l0aGRyYXdhbEJ1bmRsZVBvbGljeRIz'
        'LmN1c2YubWFpbmNoYWluLnYxLlNldFdpdGhkcmF3YWxCdW5kbGVQb2xpY3lSZXF1ZXN0GjQuY3'
        'VzZi5tYWluY2hhaW4udjEuU2V0V2l0aGRyYXdhbEJ1bmRsZVBvbGljeVJlc3BvbnNlEoUBChdQ'
        'cm9wb3NlV2l0aGRyYXdhbEJ1bmRsZRIxLmN1c2YubWFpbmNoYWluLnYxLlByb3Bvc2VXaXRoZH'
        'Jhd2FsQnVuZGxlUmVxdWVzdBoyLmN1c2YubWFpbmNoYWluLnYxLlByb3Bvc2VXaXRoZHJhd2Fs'
        'QnVuZGxlUmVzcG9uc2UiA5ACAhJ/ChVHZXRCbG9ja1Byb2R1Y2VyU3RhdGUSLy5jdXNmLm1haW'
        '5jaGFpbi52MS5HZXRCbG9ja1Byb2R1Y2VyU3RhdGVSZXF1ZXN0GjAuY3VzZi5tYWluY2hhaW4u'
        'djEuR2V0QmxvY2tQcm9kdWNlclN0YXRlUmVzcG9uc2UiA5ACAQ==');
