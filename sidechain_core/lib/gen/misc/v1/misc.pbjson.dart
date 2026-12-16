// This is a generated file - do not edit.
//
// Generated from misc/v1/misc.proto.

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

import 'package:protobuf/well_known_types/google/protobuf/empty.pbjson.dart' as $1;
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pbjson.dart' as $0;

@$core.Deprecated('Use oPReturnSortDescriptor instead')
const OPReturnSort$json = {
  '1': 'OPReturnSort',
  '2': [
    {'1': 'OP_RETURN_SORT_UNSPECIFIED', '2': 0},
    {'1': 'OP_RETURN_SORT_TIME', '2': 1},
    {'1': 'OP_RETURN_SORT_HEIGHT', '2': 2},
    {'1': 'OP_RETURN_SORT_FEE', '2': 3},
    {'1': 'OP_RETURN_SORT_TXID', '2': 4},
    {'1': 'OP_RETURN_SORT_MESSAGE', '2': 5},
  ],
};

/// Descriptor for `OPReturnSort`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List oPReturnSortDescriptor =
    $convert.base64Decode('CgxPUFJldHVyblNvcnQSHgoaT1BfUkVUVVJOX1NPUlRfVU5TUEVDSUZJRUQQABIXChNPUF9SRV'
        'RVUk5fU09SVF9USU1FEAESGQoVT1BfUkVUVVJOX1NPUlRfSEVJR0hUEAISFgoST1BfUkVUVVJO'
        'X1NPUlRfRkVFEAMSFwoTT1BfUkVUVVJOX1NPUlRfVFhJRBAEEhoKFk9QX1JFVFVSTl9TT1JUX0'
        '1FU1NBR0UQBQ==');

@$core.Deprecated('Use newsActionDescriptor instead')
const NewsAction$json = {
  '1': 'NewsAction',
  '2': [
    {'1': 'NEWS_ACTION_UNSPECIFIED', '2': 0},
    {'1': 'NEWS_ACTION_COMMENT', '2': 2},
    {'1': 'NEWS_ACTION_STORY', '2': 3},
    {'1': 'NEWS_ACTION_TOPIC', '2': 4},
    {'1': 'NEWS_ACTION_REACTION', '2': 5},
  ],
  '4': [
    {'1': 1, '2': 1},
  ],
  '5': ['NEWS_ACTION_VOTE'],
};

/// Descriptor for `NewsAction`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List newsActionDescriptor =
    $convert.base64Decode('CgpOZXdzQWN0aW9uEhsKF05FV1NfQUNUSU9OX1VOU1BFQ0lGSUVEEAASFwoTTkVXU19BQ1RJT0'
        '5fQ09NTUVOVBACEhUKEU5FV1NfQUNUSU9OX1NUT1JZEAMSFQoRTkVXU19BQ1RJT05fVE9QSUMQ'
        'BBIYChRORVdTX0FDVElPTl9SRUFDVElPThAFIgQIARABKhBORVdTX0FDVElPTl9WT1RF');

@$core.Deprecated('Use listOPReturnRequestDescriptor instead')
const ListOPReturnRequest$json = {
  '1': 'ListOPReturnRequest',
  '2': [
    {'1': 'search', '3': 1, '4': 1, '5': 9, '10': 'search'},
    {'1': 'from', '3': 2, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '10': 'from'},
    {'1': 'to', '3': 3, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '10': 'to'},
    {'1': 'sort', '3': 4, '4': 1, '5': 14, '6': '.misc.v1.OPReturnSort', '10': 'sort'},
    {'1': 'ascending', '3': 5, '4': 1, '5': 8, '10': 'ascending'},
  ],
};

/// Descriptor for `ListOPReturnRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listOPReturnRequestDescriptor =
    $convert.base64Decode('ChNMaXN0T1BSZXR1cm5SZXF1ZXN0EhYKBnNlYXJjaBgBIAEoCVIGc2VhcmNoEi4KBGZyb20YAi'
        'ABKAsyGi5nb29nbGUucHJvdG9idWYuVGltZXN0YW1wUgRmcm9tEioKAnRvGAMgASgLMhouZ29v'
        'Z2xlLnByb3RvYnVmLlRpbWVzdGFtcFICdG8SKQoEc29ydBgEIAEoDjIVLm1pc2MudjEuT1BSZX'
        'R1cm5Tb3J0UgRzb3J0EhwKCWFzY2VuZGluZxgFIAEoCFIJYXNjZW5kaW5n');

@$core.Deprecated('Use listOPReturnResponseDescriptor instead')
const ListOPReturnResponse$json = {
  '1': 'ListOPReturnResponse',
  '2': [
    {'1': 'op_returns', '3': 1, '4': 3, '5': 11, '6': '.misc.v1.OPReturn', '10': 'opReturns'},
  ],
};

/// Descriptor for `ListOPReturnResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listOPReturnResponseDescriptor =
    $convert.base64Decode('ChRMaXN0T1BSZXR1cm5SZXNwb25zZRIwCgpvcF9yZXR1cm5zGAEgAygLMhEubWlzYy52MS5PUF'
        'JldHVyblIJb3BSZXR1cm5z');

@$core.Deprecated('Use listOPReturnTextsRequestDescriptor instead')
const ListOPReturnTextsRequest$json = {
  '1': 'ListOPReturnTextsRequest',
  '2': [
    {'1': 'txids', '3': 1, '4': 3, '5': 9, '10': 'txids'},
  ],
};

/// Descriptor for `ListOPReturnTextsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listOPReturnTextsRequestDescriptor =
    $convert.base64Decode('ChhMaXN0T1BSZXR1cm5UZXh0c1JlcXVlc3QSFAoFdHhpZHMYASADKAlSBXR4aWRz');

@$core.Deprecated('Use listOPReturnTextsResponseDescriptor instead')
const ListOPReturnTextsResponse$json = {
  '1': 'ListOPReturnTextsResponse',
  '2': [
    {'1': 'texts', '3': 1, '4': 3, '5': 11, '6': '.misc.v1.ListOPReturnTextsResponse.TextsEntry', '10': 'texts'},
  ],
  '3': [ListOPReturnTextsResponse_TextsEntry$json],
};

@$core.Deprecated('Use listOPReturnTextsResponseDescriptor instead')
const ListOPReturnTextsResponse_TextsEntry$json = {
  '1': 'TextsEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 9, '10': 'value'},
  ],
  '7': {'7': true},
};

/// Descriptor for `ListOPReturnTextsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listOPReturnTextsResponseDescriptor =
    $convert.base64Decode('ChlMaXN0T1BSZXR1cm5UZXh0c1Jlc3BvbnNlEkMKBXRleHRzGAEgAygLMi0ubWlzYy52MS5MaX'
        'N0T1BSZXR1cm5UZXh0c1Jlc3BvbnNlLlRleHRzRW50cnlSBXRleHRzGjgKClRleHRzRW50cnkS'
        'EAoDa2V5GAEgASgJUgNrZXkSFAoFdmFsdWUYAiABKAlSBXZhbHVlOgI4AQ==');

@$core.Deprecated('Use oPReturnDescriptor instead')
const OPReturn$json = {
  '1': 'OPReturn',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 3, '10': 'id'},
    {'1': 'message', '3': 2, '4': 1, '5': 9, '10': 'message'},
    {'1': 'txid', '3': 3, '4': 1, '5': 9, '10': 'txid'},
    {'1': 'vout', '3': 4, '4': 1, '5': 5, '10': 'vout'},
    {'1': 'height', '3': 5, '4': 1, '5': 5, '9': 0, '10': 'height', '17': true},
    {'1': 'create_time', '3': 7, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '10': 'createTime'},
    {'1': 'fee_sats', '3': 8, '4': 1, '5': 3, '10': 'feeSats'},
  ],
  '8': [
    {'1': '_height'},
  ],
};

/// Descriptor for `OPReturn`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List oPReturnDescriptor =
    $convert.base64Decode('CghPUFJldHVybhIOCgJpZBgBIAEoA1ICaWQSGAoHbWVzc2FnZRgCIAEoCVIHbWVzc2FnZRISCg'
        'R0eGlkGAMgASgJUgR0eGlkEhIKBHZvdXQYBCABKAVSBHZvdXQSGwoGaGVpZ2h0GAUgASgFSABS'
        'BmhlaWdodIgBARI7CgtjcmVhdGVfdGltZRgHIAEoCzIaLmdvb2dsZS5wcm90b2J1Zi5UaW1lc3'
        'RhbXBSCmNyZWF0ZVRpbWUSGQoIZmVlX3NhdHMYCCABKANSB2ZlZVNhdHNCCQoHX2hlaWdodA==');

@$core.Deprecated('Use broadcastNewsRequestDescriptor instead')
const BroadcastNewsRequest$json = {
  '1': 'BroadcastNewsRequest',
  '2': [
    {'1': 'topic', '3': 1, '4': 1, '5': 9, '10': 'topic'},
    {'1': 'headline', '3': 2, '4': 1, '5': 9, '10': 'headline'},
    {'1': 'content', '3': 3, '4': 1, '5': 9, '10': 'content'},
    {'1': 'fee_sat_per_vbyte', '3': 4, '4': 1, '5': 4, '10': 'feeSatPerVbyte'},
    {'1': 'fee_sats', '3': 5, '4': 1, '5': 4, '10': 'feeSats'},
    {'1': 'url', '3': 6, '4': 1, '5': 9, '10': 'url'},
    {'1': 'lang', '3': 7, '4': 1, '5': 9, '10': 'lang'},
    {'1': 'subtype', '3': 8, '4': 1, '5': 5, '10': 'subtype'},
    {'1': 'nsfw', '3': 9, '4': 1, '5': 8, '10': 'nsfw'},
  ],
};

/// Descriptor for `BroadcastNewsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List broadcastNewsRequestDescriptor =
    $convert.base64Decode('ChRCcm9hZGNhc3ROZXdzUmVxdWVzdBIUCgV0b3BpYxgBIAEoCVIFdG9waWMSGgoIaGVhZGxpbm'
        'UYAiABKAlSCGhlYWRsaW5lEhgKB2NvbnRlbnQYAyABKAlSB2NvbnRlbnQSKQoRZmVlX3NhdF9w'
        'ZXJfdmJ5dGUYBCABKARSDmZlZVNhdFBlclZieXRlEhkKCGZlZV9zYXRzGAUgASgEUgdmZWVTYX'
        'RzEhAKA3VybBgGIAEoCVIDdXJsEhIKBGxhbmcYByABKAlSBGxhbmcSGAoHc3VidHlwZRgIIAEo'
        'BVIHc3VidHlwZRISCgRuc2Z3GAkgASgIUgRuc2Z3');

@$core.Deprecated('Use broadcastNewsResponseDescriptor instead')
const BroadcastNewsResponse$json = {
  '1': 'BroadcastNewsResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `BroadcastNewsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List broadcastNewsResponseDescriptor =
    $convert.base64Decode('ChVCcm9hZGNhc3ROZXdzUmVzcG9uc2USEgoEdHhpZBgBIAEoCVIEdHhpZA==');

@$core.Deprecated('Use createTopicRequestDescriptor instead')
const CreateTopicRequest$json = {
  '1': 'CreateTopicRequest',
  '2': [
    {'1': 'topic', '3': 1, '4': 1, '5': 9, '10': 'topic'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'retention_days', '3': 3, '4': 1, '5': 5, '10': 'retentionDays'},
  ],
};

/// Descriptor for `CreateTopicRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createTopicRequestDescriptor =
    $convert.base64Decode('ChJDcmVhdGVUb3BpY1JlcXVlc3QSFAoFdG9waWMYASABKAlSBXRvcGljEhIKBG5hbWUYAiABKA'
        'lSBG5hbWUSJQoOcmV0ZW50aW9uX2RheXMYAyABKAVSDXJldGVudGlvbkRheXM=');

@$core.Deprecated('Use createTopicResponseDescriptor instead')
const CreateTopicResponse$json = {
  '1': 'CreateTopicResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `CreateTopicResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List createTopicResponseDescriptor =
    $convert.base64Decode('ChNDcmVhdGVUb3BpY1Jlc3BvbnNlEhIKBHR4aWQYASABKAlSBHR4aWQ=');

@$core.Deprecated('Use topicDescriptor instead')
const Topic$json = {
  '1': 'Topic',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 3, '10': 'id'},
    {'1': 'topic', '3': 2, '4': 1, '5': 9, '10': 'topic'},
    {'1': 'name', '3': 3, '4': 1, '5': 9, '10': 'name'},
    {'1': 'create_time', '3': 4, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '10': 'createTime'},
    {'1': 'confirmed', '3': 5, '4': 1, '5': 8, '10': 'confirmed'},
    {'1': 'txid', '3': 6, '4': 1, '5': 9, '10': 'txid'},
    {'1': 'retention_days', '3': 7, '4': 1, '5': 5, '10': 'retentionDays'},
    {'1': 'subscribed', '3': 8, '4': 1, '5': 8, '10': 'subscribed'},
  ],
};

/// Descriptor for `Topic`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List topicDescriptor =
    $convert.base64Decode('CgVUb3BpYxIOCgJpZBgBIAEoA1ICaWQSFAoFdG9waWMYAiABKAlSBXRvcGljEhIKBG5hbWUYAy'
        'ABKAlSBG5hbWUSOwoLY3JlYXRlX3RpbWUYBCABKAsyGi5nb29nbGUucHJvdG9idWYuVGltZXN0'
        'YW1wUgpjcmVhdGVUaW1lEhwKCWNvbmZpcm1lZBgFIAEoCFIJY29uZmlybWVkEhIKBHR4aWQYBi'
        'ABKAlSBHR4aWQSJQoOcmV0ZW50aW9uX2RheXMYByABKAVSDXJldGVudGlvbkRheXMSHgoKc3Vi'
        'c2NyaWJlZBgIIAEoCFIKc3Vic2NyaWJlZA==');

@$core.Deprecated('Use listTopicsResponseDescriptor instead')
const ListTopicsResponse$json = {
  '1': 'ListTopicsResponse',
  '2': [
    {'1': 'topics', '3': 1, '4': 3, '5': 11, '6': '.misc.v1.Topic', '10': 'topics'},
  ],
};

/// Descriptor for `ListTopicsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listTopicsResponseDescriptor =
    $convert.base64Decode('ChJMaXN0VG9waWNzUmVzcG9uc2USJgoGdG9waWNzGAEgAygLMg4ubWlzYy52MS5Ub3BpY1IGdG'
        '9waWNz');

@$core.Deprecated('Use setTopicSubscribedRequestDescriptor instead')
const SetTopicSubscribedRequest$json = {
  '1': 'SetTopicSubscribedRequest',
  '2': [
    {'1': 'topic', '3': 1, '4': 1, '5': 9, '10': 'topic'},
    {'1': 'subscribed', '3': 2, '4': 1, '5': 8, '10': 'subscribed'},
  ],
};

/// Descriptor for `SetTopicSubscribedRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setTopicSubscribedRequestDescriptor =
    $convert.base64Decode('ChlTZXRUb3BpY1N1YnNjcmliZWRSZXF1ZXN0EhQKBXRvcGljGAEgASgJUgV0b3BpYxIeCgpzdW'
        'JzY3JpYmVkGAIgASgIUgpzdWJzY3JpYmVk');

@$core.Deprecated('Use estimateNewsFeeRequestDescriptor instead')
const EstimateNewsFeeRequest$json = {
  '1': 'EstimateNewsFeeRequest',
  '2': [
    {'1': 'action', '3': 1, '4': 1, '5': 14, '6': '.misc.v1.NewsAction', '10': 'action'},
    {'1': 'body', '3': 2, '4': 1, '5': 9, '10': 'body'},
    {'1': 'headline', '3': 3, '4': 1, '5': 9, '10': 'headline'},
    {'1': 'url', '3': 4, '4': 1, '5': 9, '10': 'url'},
    {'1': 'lang', '3': 5, '4': 1, '5': 9, '10': 'lang'},
    {'1': 'subtype', '3': 6, '4': 1, '5': 5, '10': 'subtype'},
    {'1': 'nsfw', '3': 7, '4': 1, '5': 8, '10': 'nsfw'},
    {'1': 'topic_name', '3': 8, '4': 1, '5': 9, '10': 'topicName'},
    {'1': 'retention_days', '3': 9, '4': 1, '5': 5, '10': 'retentionDays'},
    {'1': 'emoji', '3': 10, '4': 1, '5': 9, '10': 'emoji'},
  ],
};

/// Descriptor for `EstimateNewsFeeRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List estimateNewsFeeRequestDescriptor =
    $convert.base64Decode('ChZFc3RpbWF0ZU5ld3NGZWVSZXF1ZXN0EisKBmFjdGlvbhgBIAEoDjITLm1pc2MudjEuTmV3c0'
        'FjdGlvblIGYWN0aW9uEhIKBGJvZHkYAiABKAlSBGJvZHkSGgoIaGVhZGxpbmUYAyABKAlSCGhl'
        'YWRsaW5lEhAKA3VybBgEIAEoCVIDdXJsEhIKBGxhbmcYBSABKAlSBGxhbmcSGAoHc3VidHlwZR'
        'gGIAEoBVIHc3VidHlwZRISCgRuc2Z3GAcgASgIUgRuc2Z3Eh0KCnRvcGljX25hbWUYCCABKAlS'
        'CXRvcGljTmFtZRIlCg5yZXRlbnRpb25fZGF5cxgJIAEoBVINcmV0ZW50aW9uRGF5cxIUCgVlbW'
        '9qaRgKIAEoCVIFZW1vamk=');

@$core.Deprecated('Use estimateNewsFeeResponseDescriptor instead')
const EstimateNewsFeeResponse$json = {
  '1': 'EstimateNewsFeeResponse',
  '2': [
    {'1': 'vsize', '3': 1, '4': 1, '5': 4, '10': 'vsize'},
    {'1': 'fee_sat_per_vbyte', '3': 2, '4': 1, '5': 1, '10': 'feeSatPerVbyte'},
    {'1': 'fee_sats', '3': 3, '4': 1, '5': 4, '10': 'feeSats'},
  ],
};

/// Descriptor for `EstimateNewsFeeResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List estimateNewsFeeResponseDescriptor =
    $convert.base64Decode('ChdFc3RpbWF0ZU5ld3NGZWVSZXNwb25zZRIUCgV2c2l6ZRgBIAEoBFIFdnNpemUSKQoRZmVlX3'
        'NhdF9wZXJfdmJ5dGUYAiABKAFSDmZlZVNhdFBlclZieXRlEhkKCGZlZV9zYXRzGAMgASgEUgdm'
        'ZWVTYXRz');

@$core.Deprecated('Use listCoinNewsRequestDescriptor instead')
const ListCoinNewsRequest$json = {
  '1': 'ListCoinNewsRequest',
  '2': [
    {'1': 'topic', '3': 1, '4': 1, '5': 9, '9': 0, '10': 'topic', '17': true},
  ],
  '8': [
    {'1': '_topic'},
  ],
};

/// Descriptor for `ListCoinNewsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listCoinNewsRequestDescriptor =
    $convert.base64Decode('ChNMaXN0Q29pbk5ld3NSZXF1ZXN0EhkKBXRvcGljGAEgASgJSABSBXRvcGljiAEBQggKBl90b3'
        'BpYw==');

@$core.Deprecated('Use coinNewsDescriptor instead')
const CoinNews$json = {
  '1': 'CoinNews',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 3, '10': 'id'},
    {'1': 'topic', '3': 2, '4': 1, '5': 9, '10': 'topic'},
    {'1': 'headline', '3': 3, '4': 1, '5': 9, '10': 'headline'},
    {'1': 'content', '3': 4, '4': 1, '5': 9, '10': 'content'},
    {'1': 'fee_sats', '3': 5, '4': 1, '5': 3, '10': 'feeSats'},
    {'1': 'create_time', '3': 6, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '10': 'createTime'},
    {'1': 'item_id', '3': 7, '4': 1, '5': 9, '10': 'itemId'},
    {'1': 'url', '3': 11, '4': 1, '5': 9, '10': 'url'},
    {'1': 'subtype', '3': 12, '4': 1, '5': 5, '10': 'subtype'},
    {'1': 'nsfw', '3': 13, '4': 1, '5': 8, '10': 'nsfw'},
    {'1': 'txid', '3': 14, '4': 1, '5': 9, '10': 'txid'},
    {'1': 'vout', '3': 15, '4': 1, '5': 13, '10': 'vout'},
    {'1': 'outdated', '3': 16, '4': 1, '5': 8, '10': 'outdated'},
    {'1': 'pending', '3': 17, '4': 1, '5': 8, '10': 'pending'},
    {'1': 'reactions', '3': 18, '4': 3, '5': 11, '6': '.misc.v1.Reaction', '10': 'reactions'},
    {'1': 'max_comment_chars', '3': 19, '4': 1, '5': 5, '10': 'maxCommentChars'},
  ],
  '9': [
    {'1': 8, '2': 9},
    {'1': 9, '2': 10},
    {'1': 10, '2': 11},
  ],
  '10': ['upvotes', 'downvotes', 'score'],
};

/// Descriptor for `CoinNews`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List coinNewsDescriptor =
    $convert.base64Decode('CghDb2luTmV3cxIOCgJpZBgBIAEoA1ICaWQSFAoFdG9waWMYAiABKAlSBXRvcGljEhoKCGhlYW'
        'RsaW5lGAMgASgJUghoZWFkbGluZRIYCgdjb250ZW50GAQgASgJUgdjb250ZW50EhkKCGZlZV9z'
        'YXRzGAUgASgDUgdmZWVTYXRzEjsKC2NyZWF0ZV90aW1lGAYgASgLMhouZ29vZ2xlLnByb3RvYn'
        'VmLlRpbWVzdGFtcFIKY3JlYXRlVGltZRIXCgdpdGVtX2lkGAcgASgJUgZpdGVtSWQSEAoDdXJs'
        'GAsgASgJUgN1cmwSGAoHc3VidHlwZRgMIAEoBVIHc3VidHlwZRISCgRuc2Z3GA0gASgIUgRuc2'
        'Z3EhIKBHR4aWQYDiABKAlSBHR4aWQSEgoEdm91dBgPIAEoDVIEdm91dBIaCghvdXRkYXRlZBgQ'
        'IAEoCFIIb3V0ZGF0ZWQSGAoHcGVuZGluZxgRIAEoCFIHcGVuZGluZxIvCglyZWFjdGlvbnMYEi'
        'ADKAsyES5taXNjLnYxLlJlYWN0aW9uUglyZWFjdGlvbnMSKgoRbWF4X2NvbW1lbnRfY2hhcnMY'
        'EyABKAVSD21heENvbW1lbnRDaGFyc0oECAgQCUoECAkQCkoECAoQC1IHdXB2b3Rlc1IJZG93bn'
        'ZvdGVzUgVzY29yZQ==');

@$core.Deprecated('Use reactionDescriptor instead')
const Reaction$json = {
  '1': 'Reaction',
  '2': [
    {'1': 'emoji', '3': 1, '4': 1, '5': 9, '10': 'emoji'},
    {'1': 'fee_sats', '3': 2, '4': 1, '5': 3, '10': 'feeSats'},
  ],
};

/// Descriptor for `Reaction`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List reactionDescriptor =
    $convert.base64Decode('CghSZWFjdGlvbhIUCgVlbW9qaRgBIAEoCVIFZW1vamkSGQoIZmVlX3NhdHMYAiABKANSB2ZlZV'
        'NhdHM=');

@$core.Deprecated('Use listCoinNewsResponseDescriptor instead')
const ListCoinNewsResponse$json = {
  '1': 'ListCoinNewsResponse',
  '2': [
    {'1': 'coin_news', '3': 1, '4': 3, '5': 11, '6': '.misc.v1.CoinNews', '10': 'coinNews'},
    {'1': 'indexer_error', '3': 2, '4': 1, '5': 9, '10': 'indexerError'},
  ],
};

/// Descriptor for `ListCoinNewsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listCoinNewsResponseDescriptor =
    $convert.base64Decode('ChRMaXN0Q29pbk5ld3NSZXNwb25zZRIuCgljb2luX25ld3MYASADKAsyES5taXNjLnYxLkNvaW'
        '5OZXdzUghjb2luTmV3cxIjCg1pbmRleGVyX2Vycm9yGAIgASgJUgxpbmRleGVyRXJyb3I=');

@$core.Deprecated('Use commentNewsRequestDescriptor instead')
const CommentNewsRequest$json = {
  '1': 'CommentNewsRequest',
  '2': [
    {'1': 'parent_id', '3': 1, '4': 1, '5': 9, '10': 'parentId'},
    {'1': 'body', '3': 2, '4': 1, '5': 9, '10': 'body'},
    {'1': 'url', '3': 3, '4': 1, '5': 9, '10': 'url'},
    {'1': 'lang', '3': 4, '4': 1, '5': 9, '10': 'lang'},
    {'1': 'reply_quote', '3': 5, '4': 1, '5': 9, '10': 'replyQuote'},
    {'1': 'fee_sats', '3': 7, '4': 1, '5': 4, '10': 'feeSats'},
    {'1': 'root_id', '3': 8, '4': 1, '5': 9, '10': 'rootId'},
  ],
  '9': [
    {'1': 6, '2': 7},
  ],
  '10': ['fee_sat_per_vbyte'],
};

/// Descriptor for `CommentNewsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List commentNewsRequestDescriptor =
    $convert.base64Decode('ChJDb21tZW50TmV3c1JlcXVlc3QSGwoJcGFyZW50X2lkGAEgASgJUghwYXJlbnRJZBISCgRib2'
        'R5GAIgASgJUgRib2R5EhAKA3VybBgDIAEoCVIDdXJsEhIKBGxhbmcYBCABKAlSBGxhbmcSHwoL'
        'cmVwbHlfcXVvdGUYBSABKAlSCnJlcGx5UXVvdGUSGQoIZmVlX3NhdHMYByABKARSB2ZlZVNhdH'
        'MSFwoHcm9vdF9pZBgIIAEoCVIGcm9vdElkSgQIBhAHUhFmZWVfc2F0X3Blcl92Ynl0ZQ==');

@$core.Deprecated('Use commentNewsResponseDescriptor instead')
const CommentNewsResponse$json = {
  '1': 'CommentNewsResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `CommentNewsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List commentNewsResponseDescriptor =
    $convert.base64Decode('ChNDb21tZW50TmV3c1Jlc3BvbnNlEhIKBHR4aWQYASABKAlSBHR4aWQ=');

@$core.Deprecated('Use reactNewsRequestDescriptor instead')
const ReactNewsRequest$json = {
  '1': 'ReactNewsRequest',
  '2': [
    {'1': 'parent_id', '3': 1, '4': 1, '5': 9, '10': 'parentId'},
    {'1': 'emoji', '3': 2, '4': 1, '5': 9, '10': 'emoji'},
    {'1': 'fee_sats', '3': 3, '4': 1, '5': 4, '10': 'feeSats'},
  ],
};

/// Descriptor for `ReactNewsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List reactNewsRequestDescriptor =
    $convert.base64Decode('ChBSZWFjdE5ld3NSZXF1ZXN0EhsKCXBhcmVudF9pZBgBIAEoCVIIcGFyZW50SWQSFAoFZW1vam'
        'kYAiABKAlSBWVtb2ppEhkKCGZlZV9zYXRzGAMgASgEUgdmZWVTYXRz');

@$core.Deprecated('Use reactNewsResponseDescriptor instead')
const ReactNewsResponse$json = {
  '1': 'ReactNewsResponse',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `ReactNewsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List reactNewsResponseDescriptor =
    $convert.base64Decode('ChFSZWFjdE5ld3NSZXNwb25zZRISCgR0eGlkGAEgASgJUgR0eGlk');

@$core.Deprecated('Use listCommentsRequestDescriptor instead')
const ListCommentsRequest$json = {
  '1': 'ListCommentsRequest',
  '2': [
    {'1': 'item_id', '3': 1, '4': 1, '5': 9, '10': 'itemId'},
  ],
};

/// Descriptor for `ListCommentsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listCommentsRequestDescriptor =
    $convert.base64Decode('ChNMaXN0Q29tbWVudHNSZXF1ZXN0EhcKB2l0ZW1faWQYASABKAlSBml0ZW1JZA==');

@$core.Deprecated('Use commentDescriptor instead')
const Comment$json = {
  '1': 'Comment',
  '2': [
    {'1': 'item_id', '3': 1, '4': 1, '5': 9, '10': 'itemId'},
    {'1': 'parent_id', '3': 2, '4': 1, '5': 9, '10': 'parentId'},
    {'1': 'author', '3': 3, '4': 1, '5': 9, '10': 'author'},
    {'1': 'body', '3': 4, '4': 1, '5': 9, '10': 'body'},
    {'1': 'url', '3': 5, '4': 1, '5': 9, '10': 'url'},
    {'1': 'lang', '3': 6, '4': 1, '5': 9, '10': 'lang'},
    {'1': 'reply_quote', '3': 7, '4': 1, '5': 9, '10': 'replyQuote'},
    {'1': 'create_time', '3': 8, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '10': 'createTime'},
    {'1': 'fee_sats', '3': 12, '4': 1, '5': 3, '10': 'feeSats'},
    {'1': 'pending', '3': 13, '4': 1, '5': 8, '10': 'pending'},
    {'1': 'reactions', '3': 14, '4': 3, '5': 11, '6': '.misc.v1.Reaction', '10': 'reactions'},
  ],
  '9': [
    {'1': 9, '2': 10},
    {'1': 10, '2': 11},
    {'1': 11, '2': 12},
  ],
  '10': ['upvotes', 'downvotes', 'score'],
};

/// Descriptor for `Comment`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List commentDescriptor =
    $convert.base64Decode('CgdDb21tZW50EhcKB2l0ZW1faWQYASABKAlSBml0ZW1JZBIbCglwYXJlbnRfaWQYAiABKAlSCH'
        'BhcmVudElkEhYKBmF1dGhvchgDIAEoCVIGYXV0aG9yEhIKBGJvZHkYBCABKAlSBGJvZHkSEAoD'
        'dXJsGAUgASgJUgN1cmwSEgoEbGFuZxgGIAEoCVIEbGFuZxIfCgtyZXBseV9xdW90ZRgHIAEoCV'
        'IKcmVwbHlRdW90ZRI7CgtjcmVhdGVfdGltZRgIIAEoCzIaLmdvb2dsZS5wcm90b2J1Zi5UaW1l'
        'c3RhbXBSCmNyZWF0ZVRpbWUSGQoIZmVlX3NhdHMYDCABKANSB2ZlZVNhdHMSGAoHcGVuZGluZx'
        'gNIAEoCFIHcGVuZGluZxIvCglyZWFjdGlvbnMYDiADKAsyES5taXNjLnYxLlJlYWN0aW9uUgly'
        'ZWFjdGlvbnNKBAgJEApKBAgKEAtKBAgLEAxSB3Vwdm90ZXNSCWRvd252b3Rlc1IFc2NvcmU=');

@$core.Deprecated('Use listCommentsResponseDescriptor instead')
const ListCommentsResponse$json = {
  '1': 'ListCommentsResponse',
  '2': [
    {'1': 'comments', '3': 1, '4': 3, '5': 11, '6': '.misc.v1.Comment', '10': 'comments'},
    {'1': 'indexer_error', '3': 2, '4': 1, '5': 9, '10': 'indexerError'},
  ],
};

/// Descriptor for `ListCommentsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listCommentsResponseDescriptor =
    $convert.base64Decode('ChRMaXN0Q29tbWVudHNSZXNwb25zZRIsCghjb21tZW50cxgBIAMoCzIQLm1pc2MudjEuQ29tbW'
        'VudFIIY29tbWVudHMSIwoNaW5kZXhlcl9lcnJvchgCIAEoCVIMaW5kZXhlckVycm9y');

@$core.Deprecated('Use timestampFileRequestDescriptor instead')
const TimestampFileRequest$json = {
  '1': 'TimestampFileRequest',
  '2': [
    {'1': 'filename', '3': 1, '4': 1, '5': 9, '10': 'filename'},
    {'1': 'file_data', '3': 2, '4': 1, '5': 12, '10': 'fileData'},
  ],
};

/// Descriptor for `TimestampFileRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List timestampFileRequestDescriptor =
    $convert.base64Decode('ChRUaW1lc3RhbXBGaWxlUmVxdWVzdBIaCghmaWxlbmFtZRgBIAEoCVIIZmlsZW5hbWUSGwoJZm'
        'lsZV9kYXRhGAIgASgMUghmaWxlRGF0YQ==');

@$core.Deprecated('Use timestampFileResponseDescriptor instead')
const TimestampFileResponse$json = {
  '1': 'TimestampFileResponse',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 3, '10': 'id'},
    {'1': 'file_hash', '3': 2, '4': 1, '5': 9, '10': 'fileHash'},
    {'1': 'txid', '3': 3, '4': 1, '5': 9, '10': 'txid'},
  ],
};

/// Descriptor for `TimestampFileResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List timestampFileResponseDescriptor =
    $convert.base64Decode('ChVUaW1lc3RhbXBGaWxlUmVzcG9uc2USDgoCaWQYASABKANSAmlkEhsKCWZpbGVfaGFzaBgCIA'
        'EoCVIIZmlsZUhhc2gSEgoEdHhpZBgDIAEoCVIEdHhpZA==');

@$core.Deprecated('Use fileTimestampDescriptor instead')
const FileTimestamp$json = {
  '1': 'FileTimestamp',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 3, '10': 'id'},
    {'1': 'filename', '3': 2, '4': 1, '5': 9, '10': 'filename'},
    {'1': 'file_hash', '3': 3, '4': 1, '5': 9, '10': 'fileHash'},
    {'1': 'txid', '3': 4, '4': 1, '5': 9, '9': 0, '10': 'txid', '17': true},
    {'1': 'block_height', '3': 5, '4': 1, '5': 3, '9': 1, '10': 'blockHeight', '17': true},
    {'1': 'status', '3': 6, '4': 1, '5': 9, '10': 'status'},
    {'1': 'created_at', '3': 7, '4': 1, '5': 11, '6': '.google.protobuf.Timestamp', '10': 'createdAt'},
    {
      '1': 'confirmed_at',
      '3': 8,
      '4': 1,
      '5': 11,
      '6': '.google.protobuf.Timestamp',
      '9': 2,
      '10': 'confirmedAt',
      '17': true
    },
    {'1': 'confirmations', '3': 9, '4': 1, '5': 13, '10': 'confirmations'},
  ],
  '8': [
    {'1': '_txid'},
    {'1': '_block_height'},
    {'1': '_confirmed_at'},
  ],
};

/// Descriptor for `FileTimestamp`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List fileTimestampDescriptor =
    $convert.base64Decode('Cg1GaWxlVGltZXN0YW1wEg4KAmlkGAEgASgDUgJpZBIaCghmaWxlbmFtZRgCIAEoCVIIZmlsZW'
        '5hbWUSGwoJZmlsZV9oYXNoGAMgASgJUghmaWxlSGFzaBIXCgR0eGlkGAQgASgJSABSBHR4aWSI'
        'AQESJgoMYmxvY2tfaGVpZ2h0GAUgASgDSAFSC2Jsb2NrSGVpZ2h0iAEBEhYKBnN0YXR1cxgGIA'
        'EoCVIGc3RhdHVzEjkKCmNyZWF0ZWRfYXQYByABKAsyGi5nb29nbGUucHJvdG9idWYuVGltZXN0'
        'YW1wUgljcmVhdGVkQXQSQgoMY29uZmlybWVkX2F0GAggASgLMhouZ29vZ2xlLnByb3RvYnVmLl'
        'RpbWVzdGFtcEgCUgtjb25maXJtZWRBdIgBARIkCg1jb25maXJtYXRpb25zGAkgASgNUg1jb25m'
        'aXJtYXRpb25zQgcKBV90eGlkQg8KDV9ibG9ja19oZWlnaHRCDwoNX2NvbmZpcm1lZF9hdA==');

@$core.Deprecated('Use listTimestampsResponseDescriptor instead')
const ListTimestampsResponse$json = {
  '1': 'ListTimestampsResponse',
  '2': [
    {'1': 'timestamps', '3': 1, '4': 3, '5': 11, '6': '.misc.v1.FileTimestamp', '10': 'timestamps'},
  ],
};

/// Descriptor for `ListTimestampsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listTimestampsResponseDescriptor =
    $convert.base64Decode('ChZMaXN0VGltZXN0YW1wc1Jlc3BvbnNlEjYKCnRpbWVzdGFtcHMYASADKAsyFi5taXNjLnYxLk'
        'ZpbGVUaW1lc3RhbXBSCnRpbWVzdGFtcHM=');

@$core.Deprecated('Use verifyTimestampRequestDescriptor instead')
const VerifyTimestampRequest$json = {
  '1': 'VerifyTimestampRequest',
  '2': [
    {'1': 'file_data', '3': 1, '4': 1, '5': 12, '10': 'fileData'},
    {'1': 'filename', '3': 2, '4': 1, '5': 9, '9': 0, '10': 'filename', '17': true},
  ],
  '8': [
    {'1': '_filename'},
  ],
};

/// Descriptor for `VerifyTimestampRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List verifyTimestampRequestDescriptor =
    $convert.base64Decode('ChZWZXJpZnlUaW1lc3RhbXBSZXF1ZXN0EhsKCWZpbGVfZGF0YRgBIAEoDFIIZmlsZURhdGESHw'
        'oIZmlsZW5hbWUYAiABKAlIAFIIZmlsZW5hbWWIAQFCCwoJX2ZpbGVuYW1l');

@$core.Deprecated('Use verifyTimestampResponseDescriptor instead')
const VerifyTimestampResponse$json = {
  '1': 'VerifyTimestampResponse',
  '2': [
    {'1': 'timestamp', '3': 1, '4': 1, '5': 11, '6': '.misc.v1.FileTimestamp', '10': 'timestamp'},
    {'1': 'message', '3': 2, '4': 1, '5': 9, '10': 'message'},
  ],
};

/// Descriptor for `VerifyTimestampResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List verifyTimestampResponseDescriptor =
    $convert.base64Decode('ChdWZXJpZnlUaW1lc3RhbXBSZXNwb25zZRI0Cgl0aW1lc3RhbXAYASABKAsyFi5taXNjLnYxLk'
        'ZpbGVUaW1lc3RhbXBSCXRpbWVzdGFtcBIYCgdtZXNzYWdlGAIgASgJUgdtZXNzYWdl');

const $core.Map<$core.String, $core.dynamic> MiscServiceBase$json = {
  '1': 'MiscService',
  '2': [
    {'1': 'ListOPReturn', '2': '.misc.v1.ListOPReturnRequest', '3': '.misc.v1.ListOPReturnResponse'},
    {'1': 'ListOPReturnTexts', '2': '.misc.v1.ListOPReturnTextsRequest', '3': '.misc.v1.ListOPReturnTextsResponse'},
    {'1': 'BroadcastNews', '2': '.misc.v1.BroadcastNewsRequest', '3': '.misc.v1.BroadcastNewsResponse'},
    {'1': 'CreateTopic', '2': '.misc.v1.CreateTopicRequest', '3': '.misc.v1.CreateTopicResponse'},
    {'1': 'ListTopics', '2': '.google.protobuf.Empty', '3': '.misc.v1.ListTopicsResponse'},
    {'1': 'ListChainTopics', '2': '.google.protobuf.Empty', '3': '.misc.v1.ListTopicsResponse'},
    {'1': 'SetTopicSubscribed', '2': '.misc.v1.SetTopicSubscribedRequest', '3': '.google.protobuf.Empty'},
    {'1': 'ListCoinNews', '2': '.misc.v1.ListCoinNewsRequest', '3': '.misc.v1.ListCoinNewsResponse'},
    {'1': 'CommentNews', '2': '.misc.v1.CommentNewsRequest', '3': '.misc.v1.CommentNewsResponse'},
    {'1': 'ListComments', '2': '.misc.v1.ListCommentsRequest', '3': '.misc.v1.ListCommentsResponse'},
    {'1': 'ReactNews', '2': '.misc.v1.ReactNewsRequest', '3': '.misc.v1.ReactNewsResponse'},
    {'1': 'EstimateNewsFee', '2': '.misc.v1.EstimateNewsFeeRequest', '3': '.misc.v1.EstimateNewsFeeResponse'},
    {'1': 'TimestampFile', '2': '.misc.v1.TimestampFileRequest', '3': '.misc.v1.TimestampFileResponse'},
    {'1': 'ListTimestamps', '2': '.google.protobuf.Empty', '3': '.misc.v1.ListTimestampsResponse'},
    {'1': 'VerifyTimestamp', '2': '.misc.v1.VerifyTimestampRequest', '3': '.misc.v1.VerifyTimestampResponse'},
  ],
};

@$core.Deprecated('Use miscServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> MiscServiceBase$messageJson = {
  '.misc.v1.ListOPReturnRequest': ListOPReturnRequest$json,
  '.google.protobuf.Timestamp': $0.Timestamp$json,
  '.misc.v1.ListOPReturnResponse': ListOPReturnResponse$json,
  '.misc.v1.OPReturn': OPReturn$json,
  '.misc.v1.ListOPReturnTextsRequest': ListOPReturnTextsRequest$json,
  '.misc.v1.ListOPReturnTextsResponse': ListOPReturnTextsResponse$json,
  '.misc.v1.ListOPReturnTextsResponse.TextsEntry': ListOPReturnTextsResponse_TextsEntry$json,
  '.misc.v1.BroadcastNewsRequest': BroadcastNewsRequest$json,
  '.misc.v1.BroadcastNewsResponse': BroadcastNewsResponse$json,
  '.misc.v1.CreateTopicRequest': CreateTopicRequest$json,
  '.misc.v1.CreateTopicResponse': CreateTopicResponse$json,
  '.google.protobuf.Empty': $1.Empty$json,
  '.misc.v1.ListTopicsResponse': ListTopicsResponse$json,
  '.misc.v1.Topic': Topic$json,
  '.misc.v1.SetTopicSubscribedRequest': SetTopicSubscribedRequest$json,
  '.misc.v1.ListCoinNewsRequest': ListCoinNewsRequest$json,
  '.misc.v1.ListCoinNewsResponse': ListCoinNewsResponse$json,
  '.misc.v1.CoinNews': CoinNews$json,
  '.misc.v1.Reaction': Reaction$json,
  '.misc.v1.CommentNewsRequest': CommentNewsRequest$json,
  '.misc.v1.CommentNewsResponse': CommentNewsResponse$json,
  '.misc.v1.ListCommentsRequest': ListCommentsRequest$json,
  '.misc.v1.ListCommentsResponse': ListCommentsResponse$json,
  '.misc.v1.Comment': Comment$json,
  '.misc.v1.ReactNewsRequest': ReactNewsRequest$json,
  '.misc.v1.ReactNewsResponse': ReactNewsResponse$json,
  '.misc.v1.EstimateNewsFeeRequest': EstimateNewsFeeRequest$json,
  '.misc.v1.EstimateNewsFeeResponse': EstimateNewsFeeResponse$json,
  '.misc.v1.TimestampFileRequest': TimestampFileRequest$json,
  '.misc.v1.TimestampFileResponse': TimestampFileResponse$json,
  '.misc.v1.ListTimestampsResponse': ListTimestampsResponse$json,
  '.misc.v1.FileTimestamp': FileTimestamp$json,
  '.misc.v1.VerifyTimestampRequest': VerifyTimestampRequest$json,
  '.misc.v1.VerifyTimestampResponse': VerifyTimestampResponse$json,
};

/// Descriptor for `MiscService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List miscServiceDescriptor =
    $convert.base64Decode('CgtNaXNjU2VydmljZRJLCgxMaXN0T1BSZXR1cm4SHC5taXNjLnYxLkxpc3RPUFJldHVyblJlcX'
        'Vlc3QaHS5taXNjLnYxLkxpc3RPUFJldHVyblJlc3BvbnNlEloKEUxpc3RPUFJldHVyblRleHRz'
        'EiEubWlzYy52MS5MaXN0T1BSZXR1cm5UZXh0c1JlcXVlc3QaIi5taXNjLnYxLkxpc3RPUFJldH'
        'VyblRleHRzUmVzcG9uc2USTgoNQnJvYWRjYXN0TmV3cxIdLm1pc2MudjEuQnJvYWRjYXN0TmV3'
        'c1JlcXVlc3QaHi5taXNjLnYxLkJyb2FkY2FzdE5ld3NSZXNwb25zZRJICgtDcmVhdGVUb3BpYx'
        'IbLm1pc2MudjEuQ3JlYXRlVG9waWNSZXF1ZXN0GhwubWlzYy52MS5DcmVhdGVUb3BpY1Jlc3Bv'
        'bnNlEkEKCkxpc3RUb3BpY3MSFi5nb29nbGUucHJvdG9idWYuRW1wdHkaGy5taXNjLnYxLkxpc3'
        'RUb3BpY3NSZXNwb25zZRJGCg9MaXN0Q2hhaW5Ub3BpY3MSFi5nb29nbGUucHJvdG9idWYuRW1w'
        'dHkaGy5taXNjLnYxLkxpc3RUb3BpY3NSZXNwb25zZRJQChJTZXRUb3BpY1N1YnNjcmliZWQSIi'
        '5taXNjLnYxLlNldFRvcGljU3Vic2NyaWJlZFJlcXVlc3QaFi5nb29nbGUucHJvdG9idWYuRW1w'
        'dHkSSwoMTGlzdENvaW5OZXdzEhwubWlzYy52MS5MaXN0Q29pbk5ld3NSZXF1ZXN0Gh0ubWlzYy'
        '52MS5MaXN0Q29pbk5ld3NSZXNwb25zZRJICgtDb21tZW50TmV3cxIbLm1pc2MudjEuQ29tbWVu'
        'dE5ld3NSZXF1ZXN0GhwubWlzYy52MS5Db21tZW50TmV3c1Jlc3BvbnNlEksKDExpc3RDb21tZW'
        '50cxIcLm1pc2MudjEuTGlzdENvbW1lbnRzUmVxdWVzdBodLm1pc2MudjEuTGlzdENvbW1lbnRz'
        'UmVzcG9uc2USQgoJUmVhY3ROZXdzEhkubWlzYy52MS5SZWFjdE5ld3NSZXF1ZXN0GhoubWlzYy'
        '52MS5SZWFjdE5ld3NSZXNwb25zZRJUCg9Fc3RpbWF0ZU5ld3NGZWUSHy5taXNjLnYxLkVzdGlt'
        'YXRlTmV3c0ZlZVJlcXVlc3QaIC5taXNjLnYxLkVzdGltYXRlTmV3c0ZlZVJlc3BvbnNlEk4KDV'
        'RpbWVzdGFtcEZpbGUSHS5taXNjLnYxLlRpbWVzdGFtcEZpbGVSZXF1ZXN0Gh4ubWlzYy52MS5U'
        'aW1lc3RhbXBGaWxlUmVzcG9uc2USSQoOTGlzdFRpbWVzdGFtcHMSFi5nb29nbGUucHJvdG9idW'
        'YuRW1wdHkaHy5taXNjLnYxLkxpc3RUaW1lc3RhbXBzUmVzcG9uc2USVAoPVmVyaWZ5VGltZXN0'
        'YW1wEh8ubWlzYy52MS5WZXJpZnlUaW1lc3RhbXBSZXF1ZXN0GiAubWlzYy52MS5WZXJpZnlUaW'
        '1lc3RhbXBSZXNwb25zZQ==');
