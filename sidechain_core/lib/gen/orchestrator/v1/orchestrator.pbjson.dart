// This is a generated file - do not edit.
//
// Generated from orchestrator/v1/orchestrator.proto.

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

@$core.Deprecated('Use sidechainTypeDescriptor instead')
const SidechainType$json = {
  '1': 'SidechainType',
  '2': [
    {'1': 'SIDECHAIN_TYPE_UNSPECIFIED', '2': 0},
    {'1': 'SIDECHAIN_TYPE_THUNDER', '2': 1},
    {'1': 'SIDECHAIN_TYPE_ZSIDE', '2': 2},
    {'1': 'SIDECHAIN_TYPE_BITNAMES', '2': 3},
    {'1': 'SIDECHAIN_TYPE_BITASSETS', '2': 4},
    {'1': 'SIDECHAIN_TYPE_TRUTHCOIN', '2': 5},
    {'1': 'SIDECHAIN_TYPE_PHOTON', '2': 6},
    {'1': 'SIDECHAIN_TYPE_COINSHIFT', '2': 7},
    {'1': 'SIDECHAIN_TYPE_SIDEPOT', '2': 9},
    {'1': 'SIDECHAIN_TYPE_BITNAMES2', '2': 10},
  ],
  '4': [
    {'1': 8, '2': 8},
  ],
  '5': ['SIDECHAIN_TYPE_FREEBANK'],
};

/// Descriptor for `SidechainType`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List sidechainTypeDescriptor =
    $convert.base64Decode('Cg1TaWRlY2hhaW5UeXBlEh4KGlNJREVDSEFJTl9UWVBFX1VOU1BFQ0lGSUVEEAASGgoWU0lERU'
        'NIQUlOX1RZUEVfVEhVTkRFUhABEhgKFFNJREVDSEFJTl9UWVBFX1pTSURFEAISGwoXU0lERUNI'
        'QUlOX1RZUEVfQklUTkFNRVMQAxIcChhTSURFQ0hBSU5fVFlQRV9CSVRBU1NFVFMQBBIcChhTSU'
        'RFQ0hBSU5fVFlQRV9UUlVUSENPSU4QBRIZChVTSURFQ0hBSU5fVFlQRV9QSE9UT04QBhIcChhT'
        'SURFQ0hBSU5fVFlQRV9DT0lOU0hJRlQQBxIaChZTSURFQ0hBSU5fVFlQRV9TSURFUE9UEAkSHA'
        'oYU0lERUNIQUlOX1RZUEVfQklUTkFNRVMyEAoiBAgIEAgqF1NJREVDSEFJTl9UWVBFX0ZSRUVC'
        'QU5L');

@$core.Deprecated('Use binaryTypeDescriptor instead')
const BinaryType$json = {
  '1': 'BinaryType',
  '2': [
    {'1': 'BINARY_TYPE_UNSPECIFIED', '2': 0},
    {'1': 'BINARY_TYPE_BITCOIND', '2': 1},
    {'1': 'BINARY_TYPE_ENFORCER', '2': 2},
    {'1': 'BINARY_TYPE_BITWINDOWD', '2': 3},
    {'1': 'BINARY_TYPE_THUNDER', '2': 4},
    {'1': 'BINARY_TYPE_ZSIDE', '2': 5},
    {'1': 'BINARY_TYPE_BITNAMES', '2': 6},
    {'1': 'BINARY_TYPE_BITASSETS', '2': 7},
    {'1': 'BINARY_TYPE_TRUTHCOIN', '2': 8},
    {'1': 'BINARY_TYPE_PHOTON', '2': 9},
    {'1': 'BINARY_TYPE_COINSHIFT', '2': 10},
    {'1': 'BINARY_TYPE_GRPCURL', '2': 11},
    {'1': 'BINARY_TYPE_DRIVECHAIND', '2': 12},
    {'1': 'BINARY_TYPE_ZSIDED', '2': 13},
    {'1': 'BINARY_TYPE_BBC', '2': 15},
    {'1': 'BINARY_TYPE_SOLANA', '2': 17},
    {'1': 'BINARY_TYPE_SIDEPOT', '2': 18},
    {'1': 'BINARY_TYPE_BITNAMES2', '2': 19},
  ],
  '4': [
    {'1': 14, '2': 14},
    {'1': 16, '2': 16},
  ],
  '5': ['BINARY_TYPE_LIQUID_SIGNET', 'BINARY_TYPE_FREEBANK'],
};

/// Descriptor for `BinaryType`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List binaryTypeDescriptor =
    $convert.base64Decode('CgpCaW5hcnlUeXBlEhsKF0JJTkFSWV9UWVBFX1VOU1BFQ0lGSUVEEAASGAoUQklOQVJZX1RZUE'
        'VfQklUQ09JTkQQARIYChRCSU5BUllfVFlQRV9FTkZPUkNFUhACEhoKFkJJTkFSWV9UWVBFX0JJ'
        'VFdJTkRPV0QQAxIXChNCSU5BUllfVFlQRV9USFVOREVSEAQSFQoRQklOQVJZX1RZUEVfWlNJRE'
        'UQBRIYChRCSU5BUllfVFlQRV9CSVROQU1FUxAGEhkKFUJJTkFSWV9UWVBFX0JJVEFTU0VUUxAH'
        'EhkKFUJJTkFSWV9UWVBFX1RSVVRIQ09JThAIEhYKEkJJTkFSWV9UWVBFX1BIT1RPThAJEhkKFU'
        'JJTkFSWV9UWVBFX0NPSU5TSElGVBAKEhcKE0JJTkFSWV9UWVBFX0dSUENVUkwQCxIbChdCSU5B'
        'UllfVFlQRV9EUklWRUNIQUlORBAMEhYKEkJJTkFSWV9UWVBFX1pTSURFRBANEhMKD0JJTkFSWV'
        '9UWVBFX0JCQxAPEhYKEkJJTkFSWV9UWVBFX1NPTEFOQRAREhcKE0JJTkFSWV9UWVBFX1NJREVQ'
        'T1QQEhIZChVCSU5BUllfVFlQRV9CSVROQU1FUzIQEyIECA4QDiIECBAQECoZQklOQVJZX1RZUE'
        'VfTElRVUlEX1NJR05FVCoUQklOQVJZX1RZUEVfRlJFRUJBTks=');

@$core.Deprecated('Use mainchainSyncPhaseDescriptor instead')
const MainchainSyncPhase$json = {
  '1': 'MainchainSyncPhase',
  '2': [
    {'1': 'MAINCHAIN_SYNC_PHASE_UNSPECIFIED', '2': 0},
    {'1': 'MAINCHAIN_SYNC_PHASE_HEADERS', '2': 1},
    {'1': 'MAINCHAIN_SYNC_PHASE_STATE', '2': 2},
    {'1': 'MAINCHAIN_SYNC_PHASE_WRITING', '2': 3},
    {'1': 'MAINCHAIN_SYNC_PHASE_OTHER', '2': 4},
  ],
};

/// Descriptor for `MainchainSyncPhase`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List mainchainSyncPhaseDescriptor =
    $convert.base64Decode('ChJNYWluY2hhaW5TeW5jUGhhc2USJAogTUFJTkNIQUlOX1NZTkNfUEhBU0VfVU5TUEVDSUZJRU'
        'QQABIgChxNQUlOQ0hBSU5fU1lOQ19QSEFTRV9IRUFERVJTEAESHgoaTUFJTkNIQUlOX1NZTkNf'
        'UEhBU0VfU1RBVEUQAhIgChxNQUlOQ0hBSU5fU1lOQ19QSEFTRV9XUklUSU5HEAMSHgoaTUFJTk'
        'NIQUlOX1NZTkNfUEhBU0VfT1RIRVIQBA==');

@$core.Deprecated('Use deletionTypeDescriptor instead')
const DeletionType$json = {
  '1': 'DeletionType',
  '2': [
    {'1': 'DELETION_TYPE_UNSPECIFIED', '2': 0},
    {'1': 'DELETION_TYPE_DATA', '2': 1},
    {'1': 'DELETION_TYPE_WALLET', '2': 2},
    {'1': 'DELETION_TYPE_SETTINGS', '2': 3},
    {'1': 'DELETION_TYPE_LOGS', '2': 4},
    {'1': 'DELETION_TYPE_SOFTWARE', '2': 5},
  ],
};

/// Descriptor for `DeletionType`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List deletionTypeDescriptor =
    $convert.base64Decode('CgxEZWxldGlvblR5cGUSHQoZREVMRVRJT05fVFlQRV9VTlNQRUNJRklFRBAAEhYKEkRFTEVUSU'
        '9OX1RZUEVfREFUQRABEhgKFERFTEVUSU9OX1RZUEVfV0FMTEVUEAISGgoWREVMRVRJT05fVFlQ'
        'RV9TRVRUSU5HUxADEhYKEkRFTEVUSU9OX1RZUEVfTE9HUxAEEhoKFkRFTEVUSU9OX1RZUEVfU0'
        '9GVFdBUkUQBQ==');

@$core.Deprecated('Use rejectOutcomeDescriptor instead')
const RejectOutcome$json = {
  '1': 'RejectOutcome',
  '2': [
    {'1': 'REJECT_OUTCOME_UNSPECIFIED', '2': 0},
    {'1': 'REJECT_OUTCOME_SWITCHED_BRANCH', '2': 1},
    {'1': 'REJECT_OUTCOME_PARKED_ON_PARENT', '2': 2},
    {'1': 'REJECT_OUTCOME_ALREADY_INACTIVE', '2': 3},
  ],
};

/// Descriptor for `RejectOutcome`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List rejectOutcomeDescriptor =
    $convert.base64Decode('Cg1SZWplY3RPdXRjb21lEh4KGlJFSkVDVF9PVVRDT01FX1VOU1BFQ0lGSUVEEAASIgoeUkVKRU'
        'NUX09VVENPTUVfU1dJVENIRURfQlJBTkNIEAESIwofUkVKRUNUX09VVENPTUVfUEFSS0VEX09O'
        'X1BBUkVOVBACEiMKH1JFSkVDVF9PVVRDT01FX0FMUkVBRFlfSU5BQ1RJVkUQAw==');

@$core.Deprecated('Use resetPhaseDescriptor instead')
const ResetPhase$json = {
  '1': 'ResetPhase',
  '2': [
    {'1': 'RESET_PHASE_UNSPECIFIED', '2': 0},
    {'1': 'RESET_PHASE_RESOLVE', '2': 1},
    {'1': 'RESET_PHASE_MOVE_BACK', '2': 2},
    {'1': 'RESET_PHASE_SYNC_FORWARD', '2': 3},
    {'1': 'RESET_PHASE_ENFORCER', '2': 4},
    {'1': 'RESET_PHASE_DONE', '2': 5},
  ],
};

/// Descriptor for `ResetPhase`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List resetPhaseDescriptor =
    $convert.base64Decode('CgpSZXNldFBoYXNlEhsKF1JFU0VUX1BIQVNFX1VOU1BFQ0lGSUVEEAASFwoTUkVTRVRfUEhBU0'
        'VfUkVTT0xWRRABEhkKFVJFU0VUX1BIQVNFX01PVkVfQkFDSxACEhwKGFJFU0VUX1BIQVNFX1NZ'
        'TkNfRk9SV0FSRBADEhgKFFJFU0VUX1BIQVNFX0VORk9SQ0VSEAQSFAoQUkVTRVRfUEhBU0VfRE'
        '9ORRAF');

@$core.Deprecated('Use watchAppRunsRequestDescriptor instead')
const WatchAppRunsRequest$json = {
  '1': 'WatchAppRunsRequest',
};

/// Descriptor for `WatchAppRunsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchAppRunsRequestDescriptor = $convert.base64Decode('ChNXYXRjaEFwcFJ1bnNSZXF1ZXN0');

@$core.Deprecated('Use watchAppRunsResponseDescriptor instead')
const WatchAppRunsResponse$json = {
  '1': 'WatchAppRunsResponse',
  '2': [
    {'1': 'runs', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.AppRun', '10': 'runs'},
    {'1': 'heartbeat', '3': 2, '4': 1, '5': 8, '10': 'heartbeat'},
  ],
};

/// Descriptor for `WatchAppRunsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchAppRunsResponseDescriptor =
    $convert.base64Decode('ChRXYXRjaEFwcFJ1bnNSZXNwb25zZRIrCgRydW5zGAEgAygLMhcub3JjaGVzdHJhdG9yLnYxLk'
        'FwcFJ1blIEcnVucxIcCgloZWFydGJlYXQYAiABKAhSCWhlYXJ0YmVhdA==');

@$core.Deprecated('Use appRunDescriptor instead')
const AppRun$json = {
  '1': 'AppRun',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'name', '3': 2, '4': 1, '5': 9, '10': 'name'},
    {'1': 'args', '3': 3, '4': 3, '5': 9, '10': 'args'},
    {'1': 'env', '3': 4, '4': 3, '5': 11, '6': '.orchestrator.v1.AppRun.EnvEntry', '10': 'env'},
    {'1': 'log_path', '3': 5, '4': 1, '5': 9, '10': 'logPath'},
    {'1': 'stop', '3': 6, '4': 1, '5': 8, '10': 'stop'},
  ],
  '3': [AppRun_EnvEntry$json],
};

@$core.Deprecated('Use appRunDescriptor instead')
const AppRun_EnvEntry$json = {
  '1': 'EnvEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 9, '10': 'value'},
  ],
  '7': {'7': true},
};

/// Descriptor for `AppRun`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List appRunDescriptor =
    $convert.base64Decode('CgZBcHBSdW4SDgoCaWQYASABKAlSAmlkEhIKBG5hbWUYAiABKAlSBG5hbWUSEgoEYXJncxgDIA'
        'MoCVIEYXJncxIyCgNlbnYYBCADKAsyIC5vcmNoZXN0cmF0b3IudjEuQXBwUnVuLkVudkVudHJ5'
        'UgNlbnYSGQoIbG9nX3BhdGgYBSABKAlSB2xvZ1BhdGgSEgoEc3RvcBgGIAEoCFIEc3RvcBo2Cg'
        'hFbnZFbnRyeRIQCgNrZXkYASABKAlSA2tleRIUCgV2YWx1ZRgCIAEoCVIFdmFsdWU6AjgB');

@$core.Deprecated('Use reportAppRunExitRequestDescriptor instead')
const ReportAppRunExitRequest$json = {
  '1': 'ReportAppRunExitRequest',
  '2': [
    {'1': 'id', '3': 1, '4': 1, '5': 9, '10': 'id'},
    {'1': 'error', '3': 2, '4': 1, '5': 9, '10': 'error'},
  ],
};

/// Descriptor for `ReportAppRunExitRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List reportAppRunExitRequestDescriptor =
    $convert.base64Decode('ChdSZXBvcnRBcHBSdW5FeGl0UmVxdWVzdBIOCgJpZBgBIAEoCVICaWQSFAoFZXJyb3IYAiABKA'
        'lSBWVycm9y');

@$core.Deprecated('Use reportAppRunExitResponseDescriptor instead')
const ReportAppRunExitResponse$json = {
  '1': 'ReportAppRunExitResponse',
};

/// Descriptor for `ReportAppRunExitResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List reportAppRunExitResponseDescriptor =
    $convert.base64Decode('ChhSZXBvcnRBcHBSdW5FeGl0UmVzcG9uc2U=');

@$core.Deprecated('Use getDatadirNetworkRequestDescriptor instead')
const GetDatadirNetworkRequest$json = {
  '1': 'GetDatadirNetworkRequest',
};

/// Descriptor for `GetDatadirNetworkRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getDatadirNetworkRequestDescriptor =
    $convert.base64Decode('ChhHZXREYXRhZGlyTmV0d29ya1JlcXVlc3Q=');

@$core.Deprecated('Use getDatadirNetworkResponseDescriptor instead')
const GetDatadirNetworkResponse$json = {
  '1': 'GetDatadirNetworkResponse',
  '2': [
    {'1': 'magic', '3': 1, '4': 1, '5': 9, '10': 'magic'},
    {'1': 'detected_id', '3': 2, '4': 1, '5': 9, '10': 'detectedId'},
    {'1': 'detected_name', '3': 3, '4': 1, '5': 9, '10': 'detectedName'},
    {'1': 'selected_id', '3': 4, '4': 1, '5': 9, '10': 'selectedId'},
    {'1': 'selected_name', '3': 5, '4': 1, '5': 9, '10': 'selectedName'},
    {'1': 'mismatch', '3': 6, '4': 1, '5': 8, '10': 'mismatch'},
    {'1': 'switch_reads_blocks', '3': 7, '4': 1, '5': 8, '10': 'switchReadsBlocks'},
    {'1': 'first_magic', '3': 8, '4': 1, '5': 9, '10': 'firstMagic'},
    {'1': 'first_id', '3': 9, '4': 1, '5': 9, '10': 'firstId'},
    {'1': 'first_name', '3': 10, '4': 1, '5': 9, '10': 'firstName'},
    {'1': 'mixed', '3': 11, '4': 1, '5': 8, '10': 'mixed'},
  ],
};

/// Descriptor for `GetDatadirNetworkResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getDatadirNetworkResponseDescriptor =
    $convert.base64Decode('ChlHZXREYXRhZGlyTmV0d29ya1Jlc3BvbnNlEhQKBW1hZ2ljGAEgASgJUgVtYWdpYxIfCgtkZX'
        'RlY3RlZF9pZBgCIAEoCVIKZGV0ZWN0ZWRJZBIjCg1kZXRlY3RlZF9uYW1lGAMgASgJUgxkZXRl'
        'Y3RlZE5hbWUSHwoLc2VsZWN0ZWRfaWQYBCABKAlSCnNlbGVjdGVkSWQSIwoNc2VsZWN0ZWRfbm'
        'FtZRgFIAEoCVIMc2VsZWN0ZWROYW1lEhoKCG1pc21hdGNoGAYgASgIUghtaXNtYXRjaBIuChNz'
        'd2l0Y2hfcmVhZHNfYmxvY2tzGAcgASgIUhFzd2l0Y2hSZWFkc0Jsb2NrcxIfCgtmaXJzdF9tYW'
        'dpYxgIIAEoCVIKZmlyc3RNYWdpYxIZCghmaXJzdF9pZBgJIAEoCVIHZmlyc3RJZBIdCgpmaXJz'
        'dF9uYW1lGAogASgJUglmaXJzdE5hbWUSFAoFbWl4ZWQYCyABKAhSBW1peGVk');

@$core.Deprecated('Use binaryStatusMsgDescriptor instead')
const BinaryStatusMsg$json = {
  '1': 'BinaryStatusMsg',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'display_name', '3': 2, '4': 1, '5': 9, '10': 'displayName'},
    {'1': 'running', '3': 3, '4': 1, '5': 8, '10': 'running'},
    {'1': 'healthy', '3': 4, '4': 1, '5': 8, '10': 'healthy'},
    {'1': 'pid', '3': 5, '4': 1, '5': 5, '10': 'pid'},
    {'1': 'uptime_seconds', '3': 6, '4': 1, '5': 3, '10': 'uptimeSeconds'},
    {'1': 'chain_layer', '3': 7, '4': 1, '5': 5, '10': 'chainLayer'},
    {'1': 'port', '3': 8, '4': 1, '5': 5, '10': 'port'},
    {'1': 'error', '3': 9, '4': 1, '5': 9, '10': 'error'},
    {'1': 'connected', '3': 10, '4': 1, '5': 8, '10': 'connected'},
    {'1': 'startup_error', '3': 11, '4': 1, '5': 9, '10': 'startupError'},
    {'1': 'connection_error', '3': 12, '4': 1, '5': 9, '10': 'connectionError'},
    {'1': 'stopping', '3': 13, '4': 1, '5': 8, '10': 'stopping'},
    {'1': 'initializing', '3': 14, '4': 1, '5': 8, '10': 'initializing'},
    {'1': 'connect_mode_only', '3': 15, '4': 1, '5': 8, '10': 'connectModeOnly'},
    {'1': 'downloadable', '3': 16, '4': 1, '5': 8, '10': 'downloadable'},
    {'1': 'description', '3': 17, '4': 1, '5': 9, '10': 'description'},
    {'1': 'downloaded', '3': 18, '4': 1, '5': 8, '10': 'downloaded'},
    {'1': 'port_in_use', '3': 19, '4': 1, '5': 8, '10': 'portInUse'},
    {'1': 'version', '3': 20, '4': 1, '5': 9, '10': 'version'},
    {'1': 'repo_url', '3': 21, '4': 1, '5': 9, '10': 'repoUrl'},
    {'1': 'startup_logs', '3': 22, '4': 3, '5': 11, '6': '.orchestrator.v1.StartupLogEntryMsg', '10': 'startupLogs'},
    {'1': 'binary_path', '3': 23, '4': 1, '5': 9, '10': 'binaryPath'},
    {'1': 'update_available', '3': 24, '4': 1, '5': 8, '10': 'updateAvailable'},
    {'1': 'remote_timestamp_unix', '3': 25, '4': 1, '5': 3, '10': 'remoteTimestampUnix'},
    {'1': 'downloaded_timestamp_unix', '3': 26, '4': 1, '5': 3, '10': 'downloadedTimestampUnix'},
    {'1': 'window_open', '3': 27, '4': 1, '5': 8, '10': 'windowOpen'},
    {'1': 'loaded_wallet_id', '3': 29, '4': 1, '5': 9, '10': 'loadedWalletId'},
    {'1': 'has_external_wallet', '3': 30, '4': 1, '5': 8, '10': 'hasExternalWallet'},
    {'1': 'sha256', '3': 31, '4': 1, '5': 9, '10': 'sha256'},
    {'1': 'unavailable', '3': 32, '4': 1, '5': 9, '10': 'unavailable'},
    {'1': 'slot', '3': 33, '4': 1, '5': 5, '10': 'slot'},
    {'1': 'archive_sha256', '3': 34, '4': 1, '5': 9, '10': 'archiveSha256'},
    {'1': 'git_commit', '3': 35, '4': 1, '5': 9, '10': 'gitCommit'},
    {'1': 'pinned_sha256', '3': 36, '4': 1, '5': 9, '10': 'pinnedSha256'},
    {'1': 'pinned_archive_sha256', '3': 37, '4': 1, '5': 9, '10': 'pinnedArchiveSha256'},
    {'1': 'binary_path_chosen', '3': 38, '4': 1, '5': 8, '10': 'binaryPathChosen'},
  ],
  '9': [
    {'1': 28, '2': 29},
  ],
  '10': ['serves_light_wallet'],
};

/// Descriptor for `BinaryStatusMsg`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List binaryStatusMsgDescriptor =
    $convert.base64Decode('Cg9CaW5hcnlTdGF0dXNNc2cSEgoEbmFtZRgBIAEoCVIEbmFtZRIhCgxkaXNwbGF5X25hbWUYAi'
        'ABKAlSC2Rpc3BsYXlOYW1lEhgKB3J1bm5pbmcYAyABKAhSB3J1bm5pbmcSGAoHaGVhbHRoeRgE'
        'IAEoCFIHaGVhbHRoeRIQCgNwaWQYBSABKAVSA3BpZBIlCg51cHRpbWVfc2Vjb25kcxgGIAEoA1'
        'INdXB0aW1lU2Vjb25kcxIfCgtjaGFpbl9sYXllchgHIAEoBVIKY2hhaW5MYXllchISCgRwb3J0'
        'GAggASgFUgRwb3J0EhQKBWVycm9yGAkgASgJUgVlcnJvchIcCgljb25uZWN0ZWQYCiABKAhSCW'
        'Nvbm5lY3RlZBIjCg1zdGFydHVwX2Vycm9yGAsgASgJUgxzdGFydHVwRXJyb3ISKQoQY29ubmVj'
        'dGlvbl9lcnJvchgMIAEoCVIPY29ubmVjdGlvbkVycm9yEhoKCHN0b3BwaW5nGA0gASgIUghzdG'
        '9wcGluZxIiCgxpbml0aWFsaXppbmcYDiABKAhSDGluaXRpYWxpemluZxIqChFjb25uZWN0X21v'
        'ZGVfb25seRgPIAEoCFIPY29ubmVjdE1vZGVPbmx5EiIKDGRvd25sb2FkYWJsZRgQIAEoCFIMZG'
        '93bmxvYWRhYmxlEiAKC2Rlc2NyaXB0aW9uGBEgASgJUgtkZXNjcmlwdGlvbhIeCgpkb3dubG9h'
        'ZGVkGBIgASgIUgpkb3dubG9hZGVkEh4KC3BvcnRfaW5fdXNlGBMgASgIUglwb3J0SW5Vc2USGA'
        'oHdmVyc2lvbhgUIAEoCVIHdmVyc2lvbhIZCghyZXBvX3VybBgVIAEoCVIHcmVwb1VybBJGCgxz'
        'dGFydHVwX2xvZ3MYFiADKAsyIy5vcmNoZXN0cmF0b3IudjEuU3RhcnR1cExvZ0VudHJ5TXNnUg'
        'tzdGFydHVwTG9ncxIfCgtiaW5hcnlfcGF0aBgXIAEoCVIKYmluYXJ5UGF0aBIpChB1cGRhdGVf'
        'YXZhaWxhYmxlGBggASgIUg91cGRhdGVBdmFpbGFibGUSMgoVcmVtb3RlX3RpbWVzdGFtcF91bm'
        'l4GBkgASgDUhNyZW1vdGVUaW1lc3RhbXBVbml4EjoKGWRvd25sb2FkZWRfdGltZXN0YW1wX3Vu'
        'aXgYGiABKANSF2Rvd25sb2FkZWRUaW1lc3RhbXBVbml4Eh8KC3dpbmRvd19vcGVuGBsgASgIUg'
        'p3aW5kb3dPcGVuEigKEGxvYWRlZF93YWxsZXRfaWQYHSABKAlSDmxvYWRlZFdhbGxldElkEi4K'
        'E2hhc19leHRlcm5hbF93YWxsZXQYHiABKAhSEWhhc0V4dGVybmFsV2FsbGV0EhYKBnNoYTI1Nh'
        'gfIAEoCVIGc2hhMjU2EiAKC3VuYXZhaWxhYmxlGCAgASgJUgt1bmF2YWlsYWJsZRISCgRzbG90'
        'GCEgASgFUgRzbG90EiUKDmFyY2hpdmVfc2hhMjU2GCIgASgJUg1hcmNoaXZlU2hhMjU2Eh0KCm'
        'dpdF9jb21taXQYIyABKAlSCWdpdENvbW1pdBIjCg1waW5uZWRfc2hhMjU2GCQgASgJUgxwaW5u'
        'ZWRTaGEyNTYSMgoVcGlubmVkX2FyY2hpdmVfc2hhMjU2GCUgASgJUhNwaW5uZWRBcmNoaXZlU2'
        'hhMjU2EiwKEmJpbmFyeV9wYXRoX2Nob3NlbhgmIAEoCFIQYmluYXJ5UGF0aENob3NlbkoECBwQ'
        'HVITc2VydmVzX2xpZ2h0X3dhbGxldA==');

@$core.Deprecated('Use startupLogEntryMsgDescriptor instead')
const StartupLogEntryMsg$json = {
  '1': 'StartupLogEntryMsg',
  '2': [
    {'1': 'timestamp_unix', '3': 1, '4': 1, '5': 3, '10': 'timestampUnix'},
    {'1': 'message', '3': 2, '4': 1, '5': 9, '10': 'message'},
  ],
};

/// Descriptor for `StartupLogEntryMsg`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List startupLogEntryMsgDescriptor =
    $convert.base64Decode('ChJTdGFydHVwTG9nRW50cnlNc2cSJQoOdGltZXN0YW1wX3VuaXgYASABKANSDXRpbWVzdGFtcF'
        'VuaXgSGAoHbWVzc2FnZRgCIAEoCVIHbWVzc2FnZQ==');

@$core.Deprecated('Use listBinariesRequestDescriptor instead')
const ListBinariesRequest$json = {
  '1': 'ListBinariesRequest',
  '2': [
    {'1': 'force_backend', '3': 1, '4': 1, '5': 8, '10': 'forceBackend'},
  ],
};

/// Descriptor for `ListBinariesRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listBinariesRequestDescriptor =
    $convert.base64Decode('ChNMaXN0QmluYXJpZXNSZXF1ZXN0EiMKDWZvcmNlX2JhY2tlbmQYASABKAhSDGZvcmNlQmFja2'
        'VuZA==');

@$core.Deprecated('Use listBinariesResponseDescriptor instead')
const ListBinariesResponse$json = {
  '1': 'ListBinariesResponse',
  '2': [
    {'1': 'binaries', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.BinaryStatusMsg', '10': 'binaries'},
  ],
};

/// Descriptor for `ListBinariesResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listBinariesResponseDescriptor =
    $convert.base64Decode('ChRMaXN0QmluYXJpZXNSZXNwb25zZRI8CghiaW5hcmllcxgBIAMoCzIgLm9yY2hlc3RyYXRvci'
        '52MS5CaW5hcnlTdGF0dXNNc2dSCGJpbmFyaWVz');

@$core.Deprecated('Use watchBinariesRequestDescriptor instead')
const WatchBinariesRequest$json = {
  '1': 'WatchBinariesRequest',
  '2': [
    {'1': 'force_backend', '3': 1, '4': 1, '5': 8, '10': 'forceBackend'},
  ],
};

/// Descriptor for `WatchBinariesRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchBinariesRequestDescriptor =
    $convert.base64Decode('ChRXYXRjaEJpbmFyaWVzUmVxdWVzdBIjCg1mb3JjZV9iYWNrZW5kGAEgASgIUgxmb3JjZUJhY2'
        'tlbmQ=');

@$core.Deprecated('Use watchBinariesResponseDescriptor instead')
const WatchBinariesResponse$json = {
  '1': 'WatchBinariesResponse',
  '2': [
    {'1': 'binaries', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.BinaryStatusMsg', '10': 'binaries'},
    {'1': 'heartbeat', '3': 2, '4': 1, '5': 8, '10': 'heartbeat'},
  ],
};

/// Descriptor for `WatchBinariesResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchBinariesResponseDescriptor =
    $convert.base64Decode('ChVXYXRjaEJpbmFyaWVzUmVzcG9uc2USPAoIYmluYXJpZXMYASADKAsyIC5vcmNoZXN0cmF0b3'
        'IudjEuQmluYXJ5U3RhdHVzTXNnUghiaW5hcmllcxIcCgloZWFydGJlYXQYAiABKAhSCWhlYXJ0'
        'YmVhdA==');

@$core.Deprecated('Use watchConnectionsRequestDescriptor instead')
const WatchConnectionsRequest$json = {
  '1': 'WatchConnectionsRequest',
};

/// Descriptor for `WatchConnectionsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchConnectionsRequestDescriptor =
    $convert.base64Decode('ChdXYXRjaENvbm5lY3Rpb25zUmVxdWVzdA==');

@$core.Deprecated('Use binaryConnectionDescriptor instead')
const BinaryConnection$json = {
  '1': 'BinaryConnection',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'connected', '3': 2, '4': 1, '5': 8, '10': 'connected'},
  ],
};

/// Descriptor for `BinaryConnection`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List binaryConnectionDescriptor =
    $convert.base64Decode('ChBCaW5hcnlDb25uZWN0aW9uEhIKBG5hbWUYASABKAlSBG5hbWUSHAoJY29ubmVjdGVkGAIgAS'
        'gIUgljb25uZWN0ZWQ=');

@$core.Deprecated('Use watchConnectionsResponseDescriptor instead')
const WatchConnectionsResponse$json = {
  '1': 'WatchConnectionsResponse',
  '2': [
    {'1': 'connections', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.BinaryConnection', '10': 'connections'},
    {'1': 'heartbeat', '3': 2, '4': 1, '5': 8, '10': 'heartbeat'},
  ],
};

/// Descriptor for `WatchConnectionsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchConnectionsResponseDescriptor =
    $convert.base64Decode('ChhXYXRjaENvbm5lY3Rpb25zUmVzcG9uc2USQwoLY29ubmVjdGlvbnMYASADKAsyIS5vcmNoZX'
        'N0cmF0b3IudjEuQmluYXJ5Q29ubmVjdGlvblILY29ubmVjdGlvbnMSHAoJaGVhcnRiZWF0GAIg'
        'ASgIUgloZWFydGJlYXQ=');

@$core.Deprecated('Use getBinaryStatusRequestDescriptor instead')
const GetBinaryStatusRequest$json = {
  '1': 'GetBinaryStatusRequest',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'force_backend', '3': 2, '4': 1, '5': 8, '10': 'forceBackend'},
  ],
};

/// Descriptor for `GetBinaryStatusRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBinaryStatusRequestDescriptor =
    $convert.base64Decode('ChZHZXRCaW5hcnlTdGF0dXNSZXF1ZXN0EhIKBG5hbWUYASABKAlSBG5hbWUSIwoNZm9yY2VfYm'
        'Fja2VuZBgCIAEoCFIMZm9yY2VCYWNrZW5k');

@$core.Deprecated('Use getBinaryStatusResponseDescriptor instead')
const GetBinaryStatusResponse$json = {
  '1': 'GetBinaryStatusResponse',
  '2': [
    {'1': 'status', '3': 1, '4': 1, '5': 11, '6': '.orchestrator.v1.BinaryStatusMsg', '10': 'status'},
  ],
};

/// Descriptor for `GetBinaryStatusResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBinaryStatusResponseDescriptor =
    $convert.base64Decode('ChdHZXRCaW5hcnlTdGF0dXNSZXNwb25zZRI4CgZzdGF0dXMYASABKAsyIC5vcmNoZXN0cmF0b3'
        'IudjEuQmluYXJ5U3RhdHVzTXNnUgZzdGF0dXM=');

@$core.Deprecated('Use setBinaryPathRequestDescriptor instead')
const SetBinaryPathRequest$json = {
  '1': 'SetBinaryPathRequest',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
  ],
};

/// Descriptor for `SetBinaryPathRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setBinaryPathRequestDescriptor =
    $convert.base64Decode('ChRTZXRCaW5hcnlQYXRoUmVxdWVzdBISCgRuYW1lGAEgASgJUgRuYW1lEhIKBHBhdGgYAiABKA'
        'lSBHBhdGg=');

@$core.Deprecated('Use setBinaryPathResponseDescriptor instead')
const SetBinaryPathResponse$json = {
  '1': 'SetBinaryPathResponse',
  '2': [
    {'1': 'status', '3': 1, '4': 1, '5': 11, '6': '.orchestrator.v1.BinaryStatusMsg', '10': 'status'},
  ],
};

/// Descriptor for `SetBinaryPathResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setBinaryPathResponseDescriptor =
    $convert.base64Decode('ChVTZXRCaW5hcnlQYXRoUmVzcG9uc2USOAoGc3RhdHVzGAEgASgLMiAub3JjaGVzdHJhdG9yLn'
        'YxLkJpbmFyeVN0YXR1c01zZ1IGc3RhdHVz');

@$core.Deprecated('Use getBinaryVersionRequestDescriptor instead')
const GetBinaryVersionRequest$json = {
  '1': 'GetBinaryVersionRequest',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'force_backend', '3': 2, '4': 1, '5': 8, '10': 'forceBackend'},
  ],
};

/// Descriptor for `GetBinaryVersionRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBinaryVersionRequestDescriptor =
    $convert.base64Decode('ChdHZXRCaW5hcnlWZXJzaW9uUmVxdWVzdBISCgRuYW1lGAEgASgJUgRuYW1lEiMKDWZvcmNlX2'
        'JhY2tlbmQYAiABKAhSDGZvcmNlQmFja2VuZA==');

@$core.Deprecated('Use getBinaryVersionResponseDescriptor instead')
const GetBinaryVersionResponse$json = {
  '1': 'GetBinaryVersionResponse',
  '2': [
    {'1': 'version', '3': 1, '4': 1, '5': 9, '10': 'version'},
    {'1': 'binary_path', '3': 2, '4': 1, '5': 9, '10': 'binaryPath'},
    {'1': 'is_test_build', '3': 3, '4': 1, '5': 8, '10': 'isTestBuild'},
  ],
};

/// Descriptor for `GetBinaryVersionResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBinaryVersionResponseDescriptor =
    $convert.base64Decode('ChhHZXRCaW5hcnlWZXJzaW9uUmVzcG9uc2USGAoHdmVyc2lvbhgBIAEoCVIHdmVyc2lvbhIfCg'
        'tiaW5hcnlfcGF0aBgCIAEoCVIKYmluYXJ5UGF0aBIiCg1pc190ZXN0X2J1aWxkGAMgASgIUgtp'
        'c1Rlc3RCdWlsZA==');

@$core.Deprecated('Use downloadBinaryRequestDescriptor instead')
const DownloadBinaryRequest$json = {
  '1': 'DownloadBinaryRequest',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'force', '3': 2, '4': 1, '5': 8, '10': 'force'},
    {'1': 'force_backend', '3': 3, '4': 1, '5': 8, '10': 'forceBackend'},
  ],
};

/// Descriptor for `DownloadBinaryRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List downloadBinaryRequestDescriptor =
    $convert.base64Decode('ChVEb3dubG9hZEJpbmFyeVJlcXVlc3QSEgoEbmFtZRgBIAEoCVIEbmFtZRIUCgVmb3JjZRgCIA'
        'EoCFIFZm9yY2USIwoNZm9yY2VfYmFja2VuZBgDIAEoCFIMZm9yY2VCYWNrZW5k');

@$core.Deprecated('Use downloadBinaryResponseDescriptor instead')
const DownloadBinaryResponse$json = {
  '1': 'DownloadBinaryResponse',
};

/// Descriptor for `DownloadBinaryResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List downloadBinaryResponseDescriptor =
    $convert.base64Decode('ChZEb3dubG9hZEJpbmFyeVJlc3BvbnNl');

@$core.Deprecated('Use startBinaryRequestDescriptor instead')
const StartBinaryRequest$json = {
  '1': 'StartBinaryRequest',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'extra_args', '3': 2, '4': 3, '5': 9, '10': 'extraArgs'},
    {'1': 'env', '3': 3, '4': 3, '5': 11, '6': '.orchestrator.v1.StartBinaryRequest.EnvEntry', '10': 'env'},
    {'1': 'force_backend', '3': 4, '4': 1, '5': 8, '10': 'forceBackend'},
  ],
  '3': [StartBinaryRequest_EnvEntry$json],
};

@$core.Deprecated('Use startBinaryRequestDescriptor instead')
const StartBinaryRequest_EnvEntry$json = {
  '1': 'EnvEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 9, '10': 'value'},
  ],
  '7': {'7': true},
};

/// Descriptor for `StartBinaryRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List startBinaryRequestDescriptor =
    $convert.base64Decode('ChJTdGFydEJpbmFyeVJlcXVlc3QSEgoEbmFtZRgBIAEoCVIEbmFtZRIdCgpleHRyYV9hcmdzGA'
        'IgAygJUglleHRyYUFyZ3MSPgoDZW52GAMgAygLMiwub3JjaGVzdHJhdG9yLnYxLlN0YXJ0Qmlu'
        'YXJ5UmVxdWVzdC5FbnZFbnRyeVIDZW52EiMKDWZvcmNlX2JhY2tlbmQYBCABKAhSDGZvcmNlQm'
        'Fja2VuZBo2CghFbnZFbnRyeRIQCgNrZXkYASABKAlSA2tleRIUCgV2YWx1ZRgCIAEoCVIFdmFs'
        'dWU6AjgB');

@$core.Deprecated('Use startBinaryResponseDescriptor instead')
const StartBinaryResponse$json = {
  '1': 'StartBinaryResponse',
  '2': [
    {'1': 'pid', '3': 1, '4': 1, '5': 5, '10': 'pid'},
  ],
};

/// Descriptor for `StartBinaryResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List startBinaryResponseDescriptor =
    $convert.base64Decode('ChNTdGFydEJpbmFyeVJlc3BvbnNlEhAKA3BpZBgBIAEoBVIDcGlk');

@$core.Deprecated('Use stopBinaryRequestDescriptor instead')
const StopBinaryRequest$json = {
  '1': 'StopBinaryRequest',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'force', '3': 2, '4': 1, '5': 8, '10': 'force'},
    {'1': 'force_backend', '3': 3, '4': 1, '5': 8, '10': 'forceBackend'},
  ],
};

/// Descriptor for `StopBinaryRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List stopBinaryRequestDescriptor =
    $convert.base64Decode('ChFTdG9wQmluYXJ5UmVxdWVzdBISCgRuYW1lGAEgASgJUgRuYW1lEhQKBWZvcmNlGAIgASgIUg'
        'Vmb3JjZRIjCg1mb3JjZV9iYWNrZW5kGAMgASgIUgxmb3JjZUJhY2tlbmQ=');

@$core.Deprecated('Use stopBinaryResponseDescriptor instead')
const StopBinaryResponse$json = {
  '1': 'StopBinaryResponse',
};

/// Descriptor for `StopBinaryResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List stopBinaryResponseDescriptor = $convert.base64Decode('ChJTdG9wQmluYXJ5UmVzcG9uc2U=');

@$core.Deprecated('Use getSidechainAutoStartRequestDescriptor instead')
const GetSidechainAutoStartRequest$json = {
  '1': 'GetSidechainAutoStartRequest',
};

/// Descriptor for `GetSidechainAutoStartRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSidechainAutoStartRequestDescriptor =
    $convert.base64Decode('ChxHZXRTaWRlY2hhaW5BdXRvU3RhcnRSZXF1ZXN0');

@$core.Deprecated('Use getSidechainAutoStartResponseDescriptor instead')
const GetSidechainAutoStartResponse$json = {
  '1': 'GetSidechainAutoStartResponse',
  '2': [
    {'1': 'enabled', '3': 1, '4': 1, '5': 8, '10': 'enabled'},
  ],
};

/// Descriptor for `GetSidechainAutoStartResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSidechainAutoStartResponseDescriptor =
    $convert.base64Decode('Ch1HZXRTaWRlY2hhaW5BdXRvU3RhcnRSZXNwb25zZRIYCgdlbmFibGVkGAEgASgIUgdlbmFibG'
        'Vk');

@$core.Deprecated('Use setSidechainAutoStartRequestDescriptor instead')
const SetSidechainAutoStartRequest$json = {
  '1': 'SetSidechainAutoStartRequest',
  '2': [
    {'1': 'enabled', '3': 1, '4': 1, '5': 8, '10': 'enabled'},
  ],
};

/// Descriptor for `SetSidechainAutoStartRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setSidechainAutoStartRequestDescriptor =
    $convert.base64Decode('ChxTZXRTaWRlY2hhaW5BdXRvU3RhcnRSZXF1ZXN0EhgKB2VuYWJsZWQYASABKAhSB2VuYWJsZW'
        'Q=');

@$core.Deprecated('Use setSidechainAutoStartResponseDescriptor instead')
const SetSidechainAutoStartResponse$json = {
  '1': 'SetSidechainAutoStartResponse',
};

/// Descriptor for `SetSidechainAutoStartResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setSidechainAutoStartResponseDescriptor =
    $convert.base64Decode('Ch1TZXRTaWRlY2hhaW5BdXRvU3RhcnRSZXNwb25zZQ==');

@$core.Deprecated('Use getBallotAutoRevealRequestDescriptor instead')
const GetBallotAutoRevealRequest$json = {
  '1': 'GetBallotAutoRevealRequest',
};

/// Descriptor for `GetBallotAutoRevealRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBallotAutoRevealRequestDescriptor =
    $convert.base64Decode('ChpHZXRCYWxsb3RBdXRvUmV2ZWFsUmVxdWVzdA==');

@$core.Deprecated('Use getBallotAutoRevealResponseDescriptor instead')
const GetBallotAutoRevealResponse$json = {
  '1': 'GetBallotAutoRevealResponse',
  '2': [
    {'1': 'enabled', '3': 1, '4': 1, '5': 8, '10': 'enabled'},
  ],
};

/// Descriptor for `GetBallotAutoRevealResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBallotAutoRevealResponseDescriptor =
    $convert.base64Decode('ChtHZXRCYWxsb3RBdXRvUmV2ZWFsUmVzcG9uc2USGAoHZW5hYmxlZBgBIAEoCFIHZW5hYmxlZA'
        '==');

@$core.Deprecated('Use setBallotAutoRevealRequestDescriptor instead')
const SetBallotAutoRevealRequest$json = {
  '1': 'SetBallotAutoRevealRequest',
  '2': [
    {'1': 'enabled', '3': 1, '4': 1, '5': 8, '10': 'enabled'},
  ],
};

/// Descriptor for `SetBallotAutoRevealRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setBallotAutoRevealRequestDescriptor =
    $convert.base64Decode('ChpTZXRCYWxsb3RBdXRvUmV2ZWFsUmVxdWVzdBIYCgdlbmFibGVkGAEgASgIUgdlbmFibGVk');

@$core.Deprecated('Use setBallotAutoRevealResponseDescriptor instead')
const SetBallotAutoRevealResponse$json = {
  '1': 'SetBallotAutoRevealResponse',
};

/// Descriptor for `SetBallotAutoRevealResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setBallotAutoRevealResponseDescriptor =
    $convert.base64Decode('ChtTZXRCYWxsb3RBdXRvUmV2ZWFsUmVzcG9uc2U=');

@$core.Deprecated('Use streamLogsRequestDescriptor instead')
const StreamLogsRequest$json = {
  '1': 'StreamLogsRequest',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'tail', '3': 2, '4': 1, '5': 5, '10': 'tail'},
    {'1': 'run_id', '3': 3, '4': 1, '5': 9, '10': 'runId'},
    {'1': 'after_sequence', '3': 4, '4': 1, '5': 4, '10': 'afterSequence'},
  ],
};

/// Descriptor for `StreamLogsRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List streamLogsRequestDescriptor =
    $convert.base64Decode('ChFTdHJlYW1Mb2dzUmVxdWVzdBISCgRuYW1lGAEgASgJUgRuYW1lEhIKBHRhaWwYAiABKAVSBH'
        'RhaWwSFQoGcnVuX2lkGAMgASgJUgVydW5JZBIlCg5hZnRlcl9zZXF1ZW5jZRgEIAEoBFINYWZ0'
        'ZXJTZXF1ZW5jZQ==');

@$core.Deprecated('Use streamLogsResponseDescriptor instead')
const StreamLogsResponse$json = {
  '1': 'StreamLogsResponse',
  '2': [
    {'1': 'stream', '3': 1, '4': 1, '5': 9, '10': 'stream'},
    {'1': 'line', '3': 2, '4': 1, '5': 9, '10': 'line'},
    {'1': 'timestamp_unix', '3': 3, '4': 1, '5': 3, '10': 'timestampUnix'},
    {'1': 'run_id', '3': 4, '4': 1, '5': 9, '10': 'runId'},
    {'1': 'sequence', '3': 5, '4': 1, '5': 4, '10': 'sequence'},
  ],
};

/// Descriptor for `StreamLogsResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List streamLogsResponseDescriptor =
    $convert.base64Decode('ChJTdHJlYW1Mb2dzUmVzcG9uc2USFgoGc3RyZWFtGAEgASgJUgZzdHJlYW0SEgoEbGluZRgCIA'
        'EoCVIEbGluZRIlCg50aW1lc3RhbXBfdW5peBgDIAEoA1INdGltZXN0YW1wVW5peBIVCgZydW5f'
        'aWQYBCABKAlSBXJ1bklkEhoKCHNlcXVlbmNlGAUgASgEUghzZXF1ZW5jZQ==');

@$core.Deprecated('Use streamLogFileRequestDescriptor instead')
const StreamLogFileRequest$json = {
  '1': 'StreamLogFileRequest',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'tail', '3': 2, '4': 1, '5': 5, '10': 'tail'},
  ],
};

/// Descriptor for `StreamLogFileRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List streamLogFileRequestDescriptor =
    $convert.base64Decode('ChRTdHJlYW1Mb2dGaWxlUmVxdWVzdBISCgRuYW1lGAEgASgJUgRuYW1lEhIKBHRhaWwYAiABKA'
        'VSBHRhaWw=');

@$core.Deprecated('Use streamLogFileResponseDescriptor instead')
const StreamLogFileResponse$json = {
  '1': 'StreamLogFileResponse',
  '2': [
    {'1': 'shrank', '3': 1, '4': 1, '5': 8, '10': 'shrank'},
    {'1': 'lines', '3': 2, '4': 3, '5': 9, '10': 'lines'},
  ],
};

/// Descriptor for `StreamLogFileResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List streamLogFileResponseDescriptor =
    $convert.base64Decode('ChVTdHJlYW1Mb2dGaWxlUmVzcG9uc2USFgoGc2hyYW5rGAEgASgIUgZzaHJhbmsSFAoFbGluZX'
        'MYAiADKAlSBWxpbmVz');

@$core.Deprecated('Use startWithL1RequestDescriptor instead')
const StartWithL1Request$json = {
  '1': 'StartWithL1Request',
  '2': [
    {'1': 'target', '3': 1, '4': 1, '5': 9, '10': 'target'},
    {'1': 'target_args', '3': 2, '4': 3, '5': 9, '10': 'targetArgs'},
    {
      '1': 'target_env',
      '3': 3,
      '4': 3,
      '5': 11,
      '6': '.orchestrator.v1.StartWithL1Request.TargetEnvEntry',
      '10': 'targetEnv'
    },
    {'1': 'core_args', '3': 4, '4': 3, '5': 9, '10': 'coreArgs'},
    {'1': 'enforcer_args', '3': 5, '4': 3, '5': 9, '10': 'enforcerArgs'},
    {'1': 'immediate', '3': 6, '4': 1, '5': 8, '10': 'immediate'},
    {'1': 'force_backend', '3': 7, '4': 1, '5': 8, '10': 'forceBackend'},
    {'1': 'wait', '3': 8, '4': 1, '5': 8, '10': 'wait'},
  ],
  '3': [StartWithL1Request_TargetEnvEntry$json],
};

@$core.Deprecated('Use startWithL1RequestDescriptor instead')
const StartWithL1Request_TargetEnvEntry$json = {
  '1': 'TargetEnvEntry',
  '2': [
    {'1': 'key', '3': 1, '4': 1, '5': 9, '10': 'key'},
    {'1': 'value', '3': 2, '4': 1, '5': 9, '10': 'value'},
  ],
  '7': {'7': true},
};

/// Descriptor for `StartWithL1Request`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List startWithL1RequestDescriptor =
    $convert.base64Decode('ChJTdGFydFdpdGhMMVJlcXVlc3QSFgoGdGFyZ2V0GAEgASgJUgZ0YXJnZXQSHwoLdGFyZ2V0X2'
        'FyZ3MYAiADKAlSCnRhcmdldEFyZ3MSUQoKdGFyZ2V0X2VudhgDIAMoCzIyLm9yY2hlc3RyYXRv'
        'ci52MS5TdGFydFdpdGhMMVJlcXVlc3QuVGFyZ2V0RW52RW50cnlSCXRhcmdldEVudhIbCgljb3'
        'JlX2FyZ3MYBCADKAlSCGNvcmVBcmdzEiMKDWVuZm9yY2VyX2FyZ3MYBSADKAlSDGVuZm9yY2Vy'
        'QXJncxIcCglpbW1lZGlhdGUYBiABKAhSCWltbWVkaWF0ZRIjCg1mb3JjZV9iYWNrZW5kGAcgAS'
        'gIUgxmb3JjZUJhY2tlbmQSEgoEd2FpdBgIIAEoCFIEd2FpdBo8Cg5UYXJnZXRFbnZFbnRyeRIQ'
        'CgNrZXkYASABKAlSA2tleRIUCgV2YWx1ZRgCIAEoCVIFdmFsdWU6AjgB');

@$core.Deprecated('Use startWithL1ResponseDescriptor instead')
const StartWithL1Response$json = {
  '1': 'StartWithL1Response',
};

/// Descriptor for `StartWithL1Response`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List startWithL1ResponseDescriptor = $convert.base64Decode('ChNTdGFydFdpdGhMMVJlc3BvbnNl');

@$core.Deprecated('Use restartDaemonRequestDescriptor instead')
const RestartDaemonRequest$json = {
  '1': 'RestartDaemonRequest',
  '2': [
    {'1': 'name', '3': 1, '4': 1, '5': 9, '10': 'name'},
    {'1': 'force_backend', '3': 2, '4': 1, '5': 8, '10': 'forceBackend'},
  ],
};

/// Descriptor for `RestartDaemonRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List restartDaemonRequestDescriptor =
    $convert.base64Decode('ChRSZXN0YXJ0RGFlbW9uUmVxdWVzdBISCgRuYW1lGAEgASgJUgRuYW1lEiMKDWZvcmNlX2JhY2'
        'tlbmQYAiABKAhSDGZvcmNlQmFja2VuZA==');

@$core.Deprecated('Use restartDaemonResponseDescriptor instead')
const RestartDaemonResponse$json = {
  '1': 'RestartDaemonResponse',
};

/// Descriptor for `RestartDaemonResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List restartDaemonResponseDescriptor = $convert.base64Decode('ChVSZXN0YXJ0RGFlbW9uUmVzcG9uc2U=');

@$core.Deprecated('Use restartL1RequestDescriptor instead')
const RestartL1Request$json = {
  '1': 'RestartL1Request',
};

/// Descriptor for `RestartL1Request`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List restartL1RequestDescriptor = $convert.base64Decode('ChBSZXN0YXJ0TDFSZXF1ZXN0');

@$core.Deprecated('Use restartL1ResponseDescriptor instead')
const RestartL1Response$json = {
  '1': 'RestartL1Response',
};

/// Descriptor for `RestartL1Response`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List restartL1ResponseDescriptor = $convert.base64Decode('ChFSZXN0YXJ0TDFSZXNwb25zZQ==');

@$core.Deprecated('Use applyUTXOSnapshotRequestDescriptor instead')
const ApplyUTXOSnapshotRequest$json = {
  '1': 'ApplyUTXOSnapshotRequest',
  '2': [
    {'1': 'url', '3': 1, '4': 1, '5': 9, '10': 'url'},
    {'1': 'path', '3': 2, '4': 1, '5': 9, '10': 'path'},
    {'1': 'sha256', '3': 3, '4': 1, '5': 9, '10': 'sha256'},
  ],
};

/// Descriptor for `ApplyUTXOSnapshotRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List applyUTXOSnapshotRequestDescriptor =
    $convert.base64Decode('ChhBcHBseVVUWE9TbmFwc2hvdFJlcXVlc3QSEAoDdXJsGAEgASgJUgN1cmwSEgoEcGF0aBgCIA'
        'EoCVIEcGF0aBIWCgZzaGEyNTYYAyABKAlSBnNoYTI1Ng==');

@$core.Deprecated('Use applyUTXOSnapshotResponseDescriptor instead')
const ApplyUTXOSnapshotResponse$json = {
  '1': 'ApplyUTXOSnapshotResponse',
  '2': [
    {'1': 'message', '3': 1, '4': 1, '5': 9, '10': 'message'},
    {'1': 'download_percent', '3': 2, '4': 1, '5': 5, '10': 'downloadPercent'},
    {'1': 'done', '3': 3, '4': 1, '5': 8, '10': 'done'},
  ],
};

/// Descriptor for `ApplyUTXOSnapshotResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List applyUTXOSnapshotResponseDescriptor =
    $convert.base64Decode('ChlBcHBseVVUWE9TbmFwc2hvdFJlc3BvbnNlEhgKB21lc3NhZ2UYASABKAlSB21lc3NhZ2USKQ'
        'oQZG93bmxvYWRfcGVyY2VudBgCIAEoBVIPZG93bmxvYWRQZXJjZW50EhIKBGRvbmUYAyABKAhS'
        'BGRvbmU=');

@$core.Deprecated('Use getSnapshotStatusRequestDescriptor instead')
const GetSnapshotStatusRequest$json = {
  '1': 'GetSnapshotStatusRequest',
};

/// Descriptor for `GetSnapshotStatusRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSnapshotStatusRequestDescriptor =
    $convert.base64Decode('ChhHZXRTbmFwc2hvdFN0YXR1c1JlcXVlc3Q=');

@$core.Deprecated('Use getSnapshotStatusResponseDescriptor instead')
const GetSnapshotStatusResponse$json = {
  '1': 'GetSnapshotStatusResponse',
  '2': [
    {'1': 'available_url', '3': 1, '4': 1, '5': 9, '10': 'availableUrl'},
    {'1': 'available_height', '3': 2, '4': 1, '5': 3, '10': 'availableHeight'},
    {'1': 'available_sha256', '3': 3, '4': 1, '5': 9, '10': 'availableSha256'},
    {'1': 'has_active_snapshot', '3': 4, '4': 1, '5': 8, '10': 'hasActiveSnapshot'},
    {'1': 'active_blockhash', '3': 5, '4': 1, '5': 9, '10': 'activeBlockhash'},
    {'1': 'active_height', '3': 6, '4': 1, '5': 3, '10': 'activeHeight'},
    {'1': 'active_validated', '3': 7, '4': 1, '5': 8, '10': 'activeValidated'},
    {'1': 'active_verification_progress', '3': 8, '4': 1, '5': 1, '10': 'activeVerificationProgress'},
  ],
};

/// Descriptor for `GetSnapshotStatusResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSnapshotStatusResponseDescriptor =
    $convert.base64Decode('ChlHZXRTbmFwc2hvdFN0YXR1c1Jlc3BvbnNlEiMKDWF2YWlsYWJsZV91cmwYASABKAlSDGF2YW'
        'lsYWJsZVVybBIpChBhdmFpbGFibGVfaGVpZ2h0GAIgASgDUg9hdmFpbGFibGVIZWlnaHQSKQoQ'
        'YXZhaWxhYmxlX3NoYTI1NhgDIAEoCVIPYXZhaWxhYmxlU2hhMjU2Ei4KE2hhc19hY3RpdmVfc2'
        '5hcHNob3QYBCABKAhSEWhhc0FjdGl2ZVNuYXBzaG90EikKEGFjdGl2ZV9ibG9ja2hhc2gYBSAB'
        'KAlSD2FjdGl2ZUJsb2NraGFzaBIjCg1hY3RpdmVfaGVpZ2h0GAYgASgDUgxhY3RpdmVIZWlnaH'
        'QSKQoQYWN0aXZlX3ZhbGlkYXRlZBgHIAEoCFIPYWN0aXZlVmFsaWRhdGVkEkAKHGFjdGl2ZV92'
        'ZXJpZmljYXRpb25fcHJvZ3Jlc3MYCCABKAFSGmFjdGl2ZVZlcmlmaWNhdGlvblByb2dyZXNz');

@$core.Deprecated('Use shutdownAllRequestDescriptor instead')
const ShutdownAllRequest$json = {
  '1': 'ShutdownAllRequest',
  '2': [
    {'1': 'force', '3': 1, '4': 1, '5': 8, '10': 'force'},
  ],
};

/// Descriptor for `ShutdownAllRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List shutdownAllRequestDescriptor =
    $convert.base64Decode('ChJTaHV0ZG93bkFsbFJlcXVlc3QSFAoFZm9yY2UYASABKAhSBWZvcmNl');

@$core.Deprecated('Use shutdownAllResponseDescriptor instead')
const ShutdownAllResponse$json = {
  '1': 'ShutdownAllResponse',
  '2': [
    {'1': 'total_count', '3': 1, '4': 1, '5': 5, '10': 'totalCount'},
    {'1': 'completed_count', '3': 2, '4': 1, '5': 5, '10': 'completedCount'},
    {'1': 'current_binary', '3': 3, '4': 1, '5': 9, '10': 'currentBinary'},
    {'1': 'done', '3': 4, '4': 1, '5': 8, '10': 'done'},
    {'1': 'error', '3': 5, '4': 1, '5': 9, '10': 'error'},
  ],
};

/// Descriptor for `ShutdownAllResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List shutdownAllResponseDescriptor =
    $convert.base64Decode('ChNTaHV0ZG93bkFsbFJlc3BvbnNlEh8KC3RvdGFsX2NvdW50GAEgASgFUgp0b3RhbENvdW50Ei'
        'cKD2NvbXBsZXRlZF9jb3VudBgCIAEoBVIOY29tcGxldGVkQ291bnQSJQoOY3VycmVudF9iaW5h'
        'cnkYAyABKAlSDWN1cnJlbnRCaW5hcnkSEgoEZG9uZRgEIAEoCFIEZG9uZRIUCgVlcnJvchgFIA'
        'EoCVIFZXJyb3I=');

@$core.Deprecated('Use getBTCPriceRequestDescriptor instead')
const GetBTCPriceRequest$json = {
  '1': 'GetBTCPriceRequest',
};

/// Descriptor for `GetBTCPriceRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBTCPriceRequestDescriptor = $convert.base64Decode('ChJHZXRCVENQcmljZVJlcXVlc3Q=');

@$core.Deprecated('Use getBTCPriceResponseDescriptor instead')
const GetBTCPriceResponse$json = {
  '1': 'GetBTCPriceResponse',
  '2': [
    {'1': 'btcusd', '3': 1, '4': 1, '5': 1, '10': 'btcusd'},
    {'1': 'last_updated_unix', '3': 2, '4': 1, '5': 3, '10': 'lastUpdatedUnix'},
  ],
};

/// Descriptor for `GetBTCPriceResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBTCPriceResponseDescriptor =
    $convert.base64Decode('ChNHZXRCVENQcmljZVJlc3BvbnNlEhYKBmJ0Y3VzZBgBIAEoAVIGYnRjdXNkEioKEWxhc3RfdX'
        'BkYXRlZF91bml4GAIgASgDUg9sYXN0VXBkYXRlZFVuaXg=');

@$core.Deprecated('Use getMainchainBlockchainInfoRequestDescriptor instead')
const GetMainchainBlockchainInfoRequest$json = {
  '1': 'GetMainchainBlockchainInfoRequest',
};

/// Descriptor for `GetMainchainBlockchainInfoRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getMainchainBlockchainInfoRequestDescriptor =
    $convert.base64Decode('CiFHZXRNYWluY2hhaW5CbG9ja2NoYWluSW5mb1JlcXVlc3Q=');

@$core.Deprecated('Use getMainchainBlockchainInfoResponseDescriptor instead')
const GetMainchainBlockchainInfoResponse$json = {
  '1': 'GetMainchainBlockchainInfoResponse',
  '2': [
    {'1': 'chain', '3': 1, '4': 1, '5': 9, '10': 'chain'},
    {'1': 'blocks', '3': 2, '4': 1, '5': 5, '10': 'blocks'},
    {'1': 'headers', '3': 3, '4': 1, '5': 5, '10': 'headers'},
    {'1': 'best_block_hash', '3': 4, '4': 1, '5': 9, '10': 'bestBlockHash'},
    {'1': 'difficulty', '3': 5, '4': 1, '5': 1, '10': 'difficulty'},
    {'1': 'time', '3': 6, '4': 1, '5': 3, '10': 'time'},
    {'1': 'median_time', '3': 7, '4': 1, '5': 3, '10': 'medianTime'},
    {'1': 'verification_progress', '3': 8, '4': 1, '5': 1, '10': 'verificationProgress'},
    {'1': 'initial_block_download', '3': 9, '4': 1, '5': 8, '10': 'initialBlockDownload'},
    {'1': 'chain_work', '3': 10, '4': 1, '5': 9, '10': 'chainWork'},
    {'1': 'size_on_disk', '3': 11, '4': 1, '5': 3, '10': 'sizeOnDisk'},
    {'1': 'pruned', '3': 12, '4': 1, '5': 8, '10': 'pruned'},
  ],
};

/// Descriptor for `GetMainchainBlockchainInfoResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getMainchainBlockchainInfoResponseDescriptor =
    $convert.base64Decode('CiJHZXRNYWluY2hhaW5CbG9ja2NoYWluSW5mb1Jlc3BvbnNlEhQKBWNoYWluGAEgASgJUgVjaG'
        'FpbhIWCgZibG9ja3MYAiABKAVSBmJsb2NrcxIYCgdoZWFkZXJzGAMgASgFUgdoZWFkZXJzEiYK'
        'D2Jlc3RfYmxvY2tfaGFzaBgEIAEoCVINYmVzdEJsb2NrSGFzaBIeCgpkaWZmaWN1bHR5GAUgAS'
        'gBUgpkaWZmaWN1bHR5EhIKBHRpbWUYBiABKANSBHRpbWUSHwoLbWVkaWFuX3RpbWUYByABKANS'
        'Cm1lZGlhblRpbWUSMwoVdmVyaWZpY2F0aW9uX3Byb2dyZXNzGAggASgBUhR2ZXJpZmljYXRpb2'
        '5Qcm9ncmVzcxI0ChZpbml0aWFsX2Jsb2NrX2Rvd25sb2FkGAkgASgIUhRpbml0aWFsQmxvY2tE'
        'b3dubG9hZBIdCgpjaGFpbl93b3JrGAogASgJUgljaGFpbldvcmsSIAoMc2l6ZV9vbl9kaXNrGA'
        'sgASgDUgpzaXplT25EaXNrEhYKBnBydW5lZBgMIAEoCFIGcHJ1bmVk');

@$core.Deprecated('Use listHostedChainActivityRequestDescriptor instead')
const ListHostedChainActivityRequest$json = {
  '1': 'ListHostedChainActivityRequest',
};

/// Descriptor for `ListHostedChainActivityRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listHostedChainActivityRequestDescriptor =
    $convert.base64Decode('Ch5MaXN0SG9zdGVkQ2hhaW5BY3Rpdml0eVJlcXVlc3Q=');

@$core.Deprecated('Use hostedBlockDescriptor instead')
const HostedBlock$json = {
  '1': 'HostedBlock',
  '2': [
    {'1': 'height', '3': 1, '4': 1, '5': 13, '10': 'height'},
    {'1': 'hash', '3': 2, '4': 1, '5': 9, '10': 'hash'},
    {'1': 'prev_hash', '3': 3, '4': 1, '5': 9, '10': 'prevHash'},
    {'1': 'merkle_root', '3': 4, '4': 1, '5': 9, '10': 'merkleRoot'},
    {'1': 'block_time', '3': 5, '4': 1, '5': 3, '10': 'blockTime'},
    {'1': 'tx_count', '3': 6, '4': 1, '5': 13, '10': 'txCount'},
    {'1': 'size_bytes', '3': 7, '4': 1, '5': 3, '10': 'sizeBytes'},
    {'1': 'weight', '3': 8, '4': 1, '5': 3, '10': 'weight'},
    {'1': 'version', '3': 9, '4': 1, '5': 5, '10': 'version'},
    {'1': 'nonce', '3': 10, '4': 1, '5': 13, '10': 'nonce'},
    {'1': 'bits', '3': 11, '4': 1, '5': 13, '10': 'bits'},
    {'1': 'difficulty', '3': 12, '4': 1, '5': 1, '10': 'difficulty'},
  ],
};

/// Descriptor for `HostedBlock`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List hostedBlockDescriptor =
    $convert.base64Decode('CgtIb3N0ZWRCbG9jaxIWCgZoZWlnaHQYASABKA1SBmhlaWdodBISCgRoYXNoGAIgASgJUgRoYX'
        'NoEhsKCXByZXZfaGFzaBgDIAEoCVIIcHJldkhhc2gSHwoLbWVya2xlX3Jvb3QYBCABKAlSCm1l'
        'cmtsZVJvb3QSHQoKYmxvY2tfdGltZRgFIAEoA1IJYmxvY2tUaW1lEhkKCHR4X2NvdW50GAYgAS'
        'gNUgd0eENvdW50Eh0KCnNpemVfYnl0ZXMYByABKANSCXNpemVCeXRlcxIWCgZ3ZWlnaHQYCCAB'
        'KANSBndlaWdodBIYCgd2ZXJzaW9uGAkgASgFUgd2ZXJzaW9uEhQKBW5vbmNlGAogASgNUgVub2'
        '5jZRISCgRiaXRzGAsgASgNUgRiaXRzEh4KCmRpZmZpY3VsdHkYDCABKAFSCmRpZmZpY3VsdHk=');

@$core.Deprecated('Use hostedTransactionDescriptor instead')
const HostedTransaction$json = {
  '1': 'HostedTransaction',
  '2': [
    {'1': 'txid', '3': 1, '4': 1, '5': 9, '10': 'txid'},
    {'1': 'fee_sats', '3': 2, '4': 1, '5': 3, '10': 'feeSats'},
    {'1': 'vsize', '3': 3, '4': 1, '5': 13, '10': 'vsize'},
  ],
};

/// Descriptor for `HostedTransaction`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List hostedTransactionDescriptor =
    $convert.base64Decode('ChFIb3N0ZWRUcmFuc2FjdGlvbhISCgR0eGlkGAEgASgJUgR0eGlkEhkKCGZlZV9zYXRzGAIgAS'
        'gDUgdmZWVTYXRzEhQKBXZzaXplGAMgASgNUgV2c2l6ZQ==');

@$core.Deprecated('Use listHostedChainActivityResponseDescriptor instead')
const ListHostedChainActivityResponse$json = {
  '1': 'ListHostedChainActivityResponse',
  '2': [
    {'1': 'blocks', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.HostedBlock', '10': 'blocks'},
    {'1': 'transactions', '3': 2, '4': 3, '5': 11, '6': '.orchestrator.v1.HostedTransaction', '10': 'transactions'},
  ],
};

/// Descriptor for `ListHostedChainActivityResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List listHostedChainActivityResponseDescriptor =
    $convert.base64Decode('Ch9MaXN0SG9zdGVkQ2hhaW5BY3Rpdml0eVJlc3BvbnNlEjQKBmJsb2NrcxgBIAMoCzIcLm9yY2'
        'hlc3RyYXRvci52MS5Ib3N0ZWRCbG9ja1IGYmxvY2tzEkYKDHRyYW5zYWN0aW9ucxgCIAMoCzIi'
        'Lm9yY2hlc3RyYXRvci52MS5Ib3N0ZWRUcmFuc2FjdGlvblIMdHJhbnNhY3Rpb25z');

@$core.Deprecated('Use getEnforcerBlockchainInfoRequestDescriptor instead')
const GetEnforcerBlockchainInfoRequest$json = {
  '1': 'GetEnforcerBlockchainInfoRequest',
};

/// Descriptor for `GetEnforcerBlockchainInfoRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getEnforcerBlockchainInfoRequestDescriptor =
    $convert.base64Decode('CiBHZXRFbmZvcmNlckJsb2NrY2hhaW5JbmZvUmVxdWVzdA==');

@$core.Deprecated('Use getEnforcerBlockchainInfoResponseDescriptor instead')
const GetEnforcerBlockchainInfoResponse$json = {
  '1': 'GetEnforcerBlockchainInfoResponse',
  '2': [
    {'1': 'blocks', '3': 1, '4': 1, '5': 5, '10': 'blocks'},
    {'1': 'headers', '3': 2, '4': 1, '5': 5, '10': 'headers'},
    {'1': 'time', '3': 3, '4': 1, '5': 3, '10': 'time'},
  ],
};

/// Descriptor for `GetEnforcerBlockchainInfoResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getEnforcerBlockchainInfoResponseDescriptor =
    $convert.base64Decode('CiFHZXRFbmZvcmNlckJsb2NrY2hhaW5JbmZvUmVzcG9uc2USFgoGYmxvY2tzGAEgASgFUgZibG'
        '9ja3MSGAoHaGVhZGVycxgCIAEoBVIHaGVhZGVycxISCgR0aW1lGAMgASgDUgR0aW1l');

@$core.Deprecated('Use getSyncStatusRequestDescriptor instead')
const GetSyncStatusRequest$json = {
  '1': 'GetSyncStatusRequest',
};

/// Descriptor for `GetSyncStatusRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSyncStatusRequestDescriptor = $convert.base64Decode('ChRHZXRTeW5jU3RhdHVzUmVxdWVzdA==');

@$core.Deprecated('Use watchSyncStatusRequestDescriptor instead')
const WatchSyncStatusRequest$json = {
  '1': 'WatchSyncStatusRequest',
};

/// Descriptor for `WatchSyncStatusRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchSyncStatusRequestDescriptor =
    $convert.base64Decode('ChZXYXRjaFN5bmNTdGF0dXNSZXF1ZXN0');

@$core.Deprecated('Use watchSyncStatusResponseDescriptor instead')
const WatchSyncStatusResponse$json = {
  '1': 'WatchSyncStatusResponse',
  '2': [
    {'1': 'status', '3': 1, '4': 1, '5': 11, '6': '.orchestrator.v1.GetSyncStatusResponse', '10': 'status'},
    {'1': 'heartbeat', '3': 2, '4': 1, '5': 8, '10': 'heartbeat'},
  ],
};

/// Descriptor for `WatchSyncStatusResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchSyncStatusResponseDescriptor =
    $convert.base64Decode('ChdXYXRjaFN5bmNTdGF0dXNSZXNwb25zZRI+CgZzdGF0dXMYASABKAsyJi5vcmNoZXN0cmF0b3'
        'IudjEuR2V0U3luY1N0YXR1c1Jlc3BvbnNlUgZzdGF0dXMSHAoJaGVhcnRiZWF0GAIgASgIUglo'
        'ZWFydGJlYXQ=');

@$core.Deprecated('Use getSyncStatusResponseDescriptor instead')
const GetSyncStatusResponse$json = {
  '1': 'GetSyncStatusResponse',
  '2': [
    {'1': 'mainchain', '3': 1, '4': 1, '5': 11, '6': '.orchestrator.v1.ChainSync', '10': 'mainchain'},
    {'1': 'enforcer', '3': 2, '4': 1, '5': 11, '6': '.orchestrator.v1.ChainSync', '10': 'enforcer'},
    {'1': 'sidechains', '3': 3, '4': 3, '5': 11, '6': '.orchestrator.v1.SidechainStatus', '10': 'sidechains'},
    {'1': 'wallet_sync_status', '3': 4, '4': 1, '5': 9, '10': 'walletSyncStatus'},
    {'1': 'chain_source', '3': 6, '4': 1, '5': 11, '6': '.orchestrator.v1.ChainSync', '10': 'chainSource'},
  ],
  '9': [
    {'1': 5, '2': 6},
  ],
  '10': ['enforcer_wallet'],
};

/// Descriptor for `GetSyncStatusResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSyncStatusResponseDescriptor =
    $convert.base64Decode('ChVHZXRTeW5jU3RhdHVzUmVzcG9uc2USOAoJbWFpbmNoYWluGAEgASgLMhoub3JjaGVzdHJhdG'
        '9yLnYxLkNoYWluU3luY1IJbWFpbmNoYWluEjYKCGVuZm9yY2VyGAIgASgLMhoub3JjaGVzdHJh'
        'dG9yLnYxLkNoYWluU3luY1IIZW5mb3JjZXISQAoKc2lkZWNoYWlucxgDIAMoCzIgLm9yY2hlc3'
        'RyYXRvci52MS5TaWRlY2hhaW5TdGF0dXNSCnNpZGVjaGFpbnMSLAoSd2FsbGV0X3N5bmNfc3Rh'
        'dHVzGAQgASgJUhB3YWxsZXRTeW5jU3RhdHVzEj0KDGNoYWluX3NvdXJjZRgGIAEoCzIaLm9yY2'
        'hlc3RyYXRvci52MS5DaGFpblN5bmNSC2NoYWluU291cmNlSgQIBRAGUg9lbmZvcmNlcl93YWxs'
        'ZXQ=');

@$core.Deprecated('Use sidechainStatusDescriptor instead')
const SidechainStatus$json = {
  '1': 'SidechainStatus',
  '2': [
    {'1': 'type', '3': 1, '4': 1, '5': 14, '6': '.orchestrator.v1.SidechainType', '10': 'type'},
    {'1': 'sync', '3': 2, '4': 1, '5': 11, '6': '.orchestrator.v1.ChainSync', '10': 'sync'},
  ],
};

/// Descriptor for `SidechainStatus`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List sidechainStatusDescriptor =
    $convert.base64Decode('Cg9TaWRlY2hhaW5TdGF0dXMSMgoEdHlwZRgBIAEoDjIeLm9yY2hlc3RyYXRvci52MS5TaWRlY2'
        'hhaW5UeXBlUgR0eXBlEi4KBHN5bmMYAiABKAsyGi5vcmNoZXN0cmF0b3IudjEuQ2hhaW5TeW5j'
        'UgRzeW5j');

@$core.Deprecated('Use chainSyncDescriptor instead')
const ChainSync$json = {
  '1': 'ChainSync',
  '2': [
    {'1': 'blocks', '3': 1, '4': 1, '5': 5, '10': 'blocks'},
    {'1': 'headers', '3': 2, '4': 1, '5': 5, '10': 'headers'},
    {'1': 'time', '3': 3, '4': 1, '5': 3, '10': 'time'},
    {'1': 'error', '3': 4, '4': 1, '5': 9, '10': 'error'},
    {'1': 'verified_blocks', '3': 8, '4': 1, '5': 5, '10': 'verifiedBlocks'},
    {'1': 'verified_goal', '3': 9, '4': 1, '5': 5, '10': 'verifiedGoal'},
    {
      '1': 'mainchain_sync_phase',
      '3': 10,
      '4': 1,
      '5': 14,
      '6': '.orchestrator.v1.MainchainSyncPhase',
      '10': 'mainchainSyncPhase'
    },
    {'1': 'mainchain_tip_height', '3': 11, '4': 1, '5': 5, '10': 'mainchainTipHeight'},
    {'1': 'hash', '3': 12, '4': 1, '5': 9, '10': 'hash'},
  ],
  '9': [
    {'1': 5, '2': 6},
    {'1': 6, '2': 7},
    {'1': 7, '2': 8},
  ],
  '10': ['peer_best_height', 'rejected_branch', 'refused_branch_start'],
};

/// Descriptor for `ChainSync`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chainSyncDescriptor =
    $convert.base64Decode('CglDaGFpblN5bmMSFgoGYmxvY2tzGAEgASgFUgZibG9ja3MSGAoHaGVhZGVycxgCIAEoBVIHaG'
        'VhZGVycxISCgR0aW1lGAMgASgDUgR0aW1lEhQKBWVycm9yGAQgASgJUgVlcnJvchInCg92ZXJp'
        'ZmllZF9ibG9ja3MYCCABKAVSDnZlcmlmaWVkQmxvY2tzEiMKDXZlcmlmaWVkX2dvYWwYCSABKA'
        'VSDHZlcmlmaWVkR29hbBJVChRtYWluY2hhaW5fc3luY19waGFzZRgKIAEoDjIjLm9yY2hlc3Ry'
        'YXRvci52MS5NYWluY2hhaW5TeW5jUGhhc2VSEm1haW5jaGFpblN5bmNQaGFzZRIwChRtYWluY2'
        'hhaW5fdGlwX2hlaWdodBgLIAEoBVISbWFpbmNoYWluVGlwSGVpZ2h0EhIKBGhhc2gYDCABKAlS'
        'BGhhc2hKBAgFEAZKBAgGEAdKBAgHEAhSEHBlZXJfYmVzdF9oZWlnaHRSD3JlamVjdGVkX2JyYW'
        '5jaFIUcmVmdXNlZF9icmFuY2hfc3RhcnQ=');

@$core.Deprecated('Use getDownloadStatusRequestDescriptor instead')
const GetDownloadStatusRequest$json = {
  '1': 'GetDownloadStatusRequest',
};

/// Descriptor for `GetDownloadStatusRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getDownloadStatusRequestDescriptor =
    $convert.base64Decode('ChhHZXREb3dubG9hZFN0YXR1c1JlcXVlc3Q=');

@$core.Deprecated('Use getDownloadStatusResponseDescriptor instead')
const GetDownloadStatusResponse$json = {
  '1': 'GetDownloadStatusResponse',
  '2': [
    {'1': 'downloads', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.DownloadStatus', '10': 'downloads'},
  ],
};

/// Descriptor for `GetDownloadStatusResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getDownloadStatusResponseDescriptor =
    $convert.base64Decode('ChlHZXREb3dubG9hZFN0YXR1c1Jlc3BvbnNlEj0KCWRvd25sb2FkcxgBIAMoCzIfLm9yY2hlc3'
        'RyYXRvci52MS5Eb3dubG9hZFN0YXR1c1IJZG93bmxvYWRz');

@$core.Deprecated('Use watchDownloadStatusRequestDescriptor instead')
const WatchDownloadStatusRequest$json = {
  '1': 'WatchDownloadStatusRequest',
};

/// Descriptor for `WatchDownloadStatusRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchDownloadStatusRequestDescriptor =
    $convert.base64Decode('ChpXYXRjaERvd25sb2FkU3RhdHVzUmVxdWVzdA==');

@$core.Deprecated('Use watchDownloadStatusResponseDescriptor instead')
const WatchDownloadStatusResponse$json = {
  '1': 'WatchDownloadStatusResponse',
  '2': [
    {'1': 'downloads', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.DownloadStatus', '10': 'downloads'},
    {'1': 'heartbeat', '3': 2, '4': 1, '5': 8, '10': 'heartbeat'},
  ],
};

/// Descriptor for `WatchDownloadStatusResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List watchDownloadStatusResponseDescriptor =
    $convert.base64Decode('ChtXYXRjaERvd25sb2FkU3RhdHVzUmVzcG9uc2USPQoJZG93bmxvYWRzGAEgAygLMh8ub3JjaG'
        'VzdHJhdG9yLnYxLkRvd25sb2FkU3RhdHVzUglkb3dubG9hZHMSHAoJaGVhcnRiZWF0GAIgASgI'
        'UgloZWFydGJlYXQ=');

@$core.Deprecated('Use downloadStatusDescriptor instead')
const DownloadStatus$json = {
  '1': 'DownloadStatus',
  '2': [
    {'1': 'binary', '3': 1, '4': 1, '5': 14, '6': '.orchestrator.v1.BinaryType', '10': 'binary'},
    {'1': 'mb_downloaded', '3': 2, '4': 1, '5': 3, '10': 'mbDownloaded'},
    {'1': 'mb_total', '3': 3, '4': 1, '5': 3, '10': 'mbTotal'},
    {'1': 'message', '3': 4, '4': 1, '5': 9, '10': 'message'},
  ],
};

/// Descriptor for `DownloadStatus`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List downloadStatusDescriptor =
    $convert.base64Decode('Cg5Eb3dubG9hZFN0YXR1cxIzCgZiaW5hcnkYASABKA4yGy5vcmNoZXN0cmF0b3IudjEuQmluYX'
        'J5VHlwZVIGYmluYXJ5EiMKDW1iX2Rvd25sb2FkZWQYAiABKANSDG1iRG93bmxvYWRlZBIZCght'
        'Yl90b3RhbBgDIAEoA1IHbWJUb3RhbBIYCgdtZXNzYWdlGAQgASgJUgdtZXNzYWdl');

@$core.Deprecated('Use getMainchainBalanceRequestDescriptor instead')
const GetMainchainBalanceRequest$json = {
  '1': 'GetMainchainBalanceRequest',
};

/// Descriptor for `GetMainchainBalanceRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getMainchainBalanceRequestDescriptor =
    $convert.base64Decode('ChpHZXRNYWluY2hhaW5CYWxhbmNlUmVxdWVzdA==');

@$core.Deprecated('Use getMainchainBalanceResponseDescriptor instead')
const GetMainchainBalanceResponse$json = {
  '1': 'GetMainchainBalanceResponse',
  '2': [
    {'1': 'confirmed', '3': 1, '4': 1, '5': 1, '10': 'confirmed'},
    {'1': 'unconfirmed', '3': 2, '4': 1, '5': 1, '10': 'unconfirmed'},
  ],
};

/// Descriptor for `GetMainchainBalanceResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getMainchainBalanceResponseDescriptor =
    $convert.base64Decode('ChtHZXRNYWluY2hhaW5CYWxhbmNlUmVzcG9uc2USHAoJY29uZmlybWVkGAEgASgBUgljb25maX'
        'JtZWQSIAoLdW5jb25maXJtZWQYAiABKAFSC3VuY29uZmlybWVk');

@$core.Deprecated('Use getSidechainBalanceRequestDescriptor instead')
const GetSidechainBalanceRequest$json = {
  '1': 'GetSidechainBalanceRequest',
  '2': [
    {'1': 'sidechain', '3': 1, '4': 1, '5': 14, '6': '.orchestrator.v1.BinaryType', '10': 'sidechain'},
  ],
};

/// Descriptor for `GetSidechainBalanceRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSidechainBalanceRequestDescriptor =
    $convert.base64Decode('ChpHZXRTaWRlY2hhaW5CYWxhbmNlUmVxdWVzdBI5CglzaWRlY2hhaW4YASABKA4yGy5vcmNoZX'
        'N0cmF0b3IudjEuQmluYXJ5VHlwZVIJc2lkZWNoYWlu');

@$core.Deprecated('Use getSidechainBalanceResponseDescriptor instead')
const GetSidechainBalanceResponse$json = {
  '1': 'GetSidechainBalanceResponse',
  '2': [
    {'1': 'confirmed_sats', '3': 1, '4': 1, '5': 4, '10': 'confirmedSats'},
    {'1': 'pending_sats', '3': 2, '4': 1, '5': 4, '10': 'pendingSats'},
  ],
};

/// Descriptor for `GetSidechainBalanceResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getSidechainBalanceResponseDescriptor =
    $convert.base64Decode('ChtHZXRTaWRlY2hhaW5CYWxhbmNlUmVzcG9uc2USJQoOY29uZmlybWVkX3NhdHMYASABKARSDW'
        'NvbmZpcm1lZFNhdHMSIQoMcGVuZGluZ19zYXRzGAIgASgEUgtwZW5kaW5nU2F0cw==');

@$core.Deprecated('Use singleDeletionDescriptor instead')
const SingleDeletion$json = {
  '1': 'SingleDeletion',
  '2': [
    {'1': 'binary', '3': 1, '4': 1, '5': 14, '6': '.orchestrator.v1.BinaryType', '10': 'binary'},
    {'1': 'deletions', '3': 2, '4': 3, '5': 14, '6': '.orchestrator.v1.DeletionType', '10': 'deletions'},
  ],
};

/// Descriptor for `SingleDeletion`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List singleDeletionDescriptor =
    $convert.base64Decode('Cg5TaW5nbGVEZWxldGlvbhIzCgZiaW5hcnkYASABKA4yGy5vcmNoZXN0cmF0b3IudjEuQmluYX'
        'J5VHlwZVIGYmluYXJ5EjsKCWRlbGV0aW9ucxgCIAMoDjIdLm9yY2hlc3RyYXRvci52MS5EZWxl'
        'dGlvblR5cGVSCWRlbGV0aW9ucw==');

@$core.Deprecated('Use gatherFilesToDeleteRequestDescriptor instead')
const GatherFilesToDeleteRequest$json = {
  '1': 'GatherFilesToDeleteRequest',
  '2': [
    {'1': 'items', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.SingleDeletion', '10': 'items'},
  ],
};

/// Descriptor for `GatherFilesToDeleteRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List gatherFilesToDeleteRequestDescriptor =
    $convert.base64Decode('ChpHYXRoZXJGaWxlc1RvRGVsZXRlUmVxdWVzdBI1CgVpdGVtcxgBIAMoCzIfLm9yY2hlc3RyYX'
        'Rvci52MS5TaW5nbGVEZWxldGlvblIFaXRlbXM=');

@$core.Deprecated('Use gatherFilesToDeleteResponseDescriptor instead')
const GatherFilesToDeleteResponse$json = {
  '1': 'GatherFilesToDeleteResponse',
  '2': [
    {'1': 'files', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.ResetFileInfo', '10': 'files'},
  ],
};

/// Descriptor for `GatherFilesToDeleteResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List gatherFilesToDeleteResponseDescriptor =
    $convert.base64Decode('ChtHYXRoZXJGaWxlc1RvRGVsZXRlUmVzcG9uc2USNAoFZmlsZXMYASADKAsyHi5vcmNoZXN0cm'
        'F0b3IudjEuUmVzZXRGaWxlSW5mb1IFZmlsZXM=');

@$core.Deprecated('Use resetFileInfoDescriptor instead')
const ResetFileInfo$json = {
  '1': 'ResetFileInfo',
  '2': [
    {'1': 'path', '3': 1, '4': 1, '5': 9, '10': 'path'},
    {'1': 'deletion_type', '3': 2, '4': 1, '5': 14, '6': '.orchestrator.v1.DeletionType', '10': 'deletionType'},
    {'1': 'binary', '3': 3, '4': 1, '5': 14, '6': '.orchestrator.v1.BinaryType', '10': 'binary'},
    {'1': 'size_bytes', '3': 4, '4': 1, '5': 3, '10': 'sizeBytes'},
    {'1': 'is_directory', '3': 5, '4': 1, '5': 8, '10': 'isDirectory'},
  ],
};

/// Descriptor for `ResetFileInfo`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List resetFileInfoDescriptor =
    $convert.base64Decode('Cg1SZXNldEZpbGVJbmZvEhIKBHBhdGgYASABKAlSBHBhdGgSQgoNZGVsZXRpb25fdHlwZRgCIA'
        'EoDjIdLm9yY2hlc3RyYXRvci52MS5EZWxldGlvblR5cGVSDGRlbGV0aW9uVHlwZRIzCgZiaW5h'
        'cnkYAyABKA4yGy5vcmNoZXN0cmF0b3IudjEuQmluYXJ5VHlwZVIGYmluYXJ5Eh0KCnNpemVfYn'
        'l0ZXMYBCABKANSCXNpemVCeXRlcxIhCgxpc19kaXJlY3RvcnkYBSABKAhSC2lzRGlyZWN0b3J5');

@$core.Deprecated('Use deleteFilesRequestDescriptor instead')
const DeleteFilesRequest$json = {
  '1': 'DeleteFilesRequest',
  '2': [
    {'1': 'items', '3': 1, '4': 3, '5': 11, '6': '.orchestrator.v1.SingleDeletion', '10': 'items'},
    {'1': 'except', '3': 2, '4': 3, '5': 9, '10': 'except'},
  ],
};

/// Descriptor for `DeleteFilesRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deleteFilesRequestDescriptor =
    $convert.base64Decode('ChJEZWxldGVGaWxlc1JlcXVlc3QSNQoFaXRlbXMYASADKAsyHy5vcmNoZXN0cmF0b3IudjEuU2'
        'luZ2xlRGVsZXRpb25SBWl0ZW1zEhYKBmV4Y2VwdBgCIAMoCVIGZXhjZXB0');

@$core.Deprecated('Use deleteFilesResponseDescriptor instead')
const DeleteFilesResponse$json = {
  '1': 'DeleteFilesResponse',
  '2': [
    {'1': 'path', '3': 1, '4': 1, '5': 9, '10': 'path'},
    {'1': 'error', '3': 2, '4': 1, '5': 9, '10': 'error'},
  ],
};

/// Descriptor for `DeleteFilesResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deleteFilesResponseDescriptor =
    $convert.base64Decode('ChNEZWxldGVGaWxlc1Jlc3BvbnNlEhIKBHBhdGgYASABKAlSBHBhdGgSFAoFZXJyb3IYAiABKA'
        'lSBWVycm9y');

@$core.Deprecated('Use rejectBlockRequestDescriptor instead')
const RejectBlockRequest$json = {
  '1': 'RejectBlockRequest',
  '2': [
    {'1': 'block_hash', '3': 1, '4': 1, '5': 9, '10': 'blockHash'},
    {'1': 'enforcer_wait_seconds', '3': 2, '4': 1, '5': 13, '10': 'enforcerWaitSeconds'},
  ],
};

/// Descriptor for `RejectBlockRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List rejectBlockRequestDescriptor =
    $convert.base64Decode('ChJSZWplY3RCbG9ja1JlcXVlc3QSHQoKYmxvY2tfaGFzaBgBIAEoCVIJYmxvY2tIYXNoEjIKFW'
        'VuZm9yY2VyX3dhaXRfc2Vjb25kcxgCIAEoDVITZW5mb3JjZXJXYWl0U2Vjb25kcw==');

@$core.Deprecated('Use rejectBlockResponseDescriptor instead')
const RejectBlockResponse$json = {
  '1': 'RejectBlockResponse',
  '2': [
    {'1': 'core_height', '3': 1, '4': 1, '5': 13, '10': 'coreHeight'},
    {'1': 'core_tip_hash', '3': 2, '4': 1, '5': 9, '10': 'coreTipHash'},
    {'1': 'outcome', '3': 3, '4': 1, '5': 14, '6': '.orchestrator.v1.RejectOutcome', '10': 'outcome'},
    {'1': 'enforcer_height', '3': 4, '4': 1, '5': 13, '10': 'enforcerHeight'},
    {'1': 'enforcer_rebuilt', '3': 5, '4': 1, '5': 8, '10': 'enforcerRebuilt'},
    {'1': 'enforcer_error', '3': 6, '4': 1, '5': 9, '10': 'enforcerError'},
    {'1': 'enforcer_checked', '3': 7, '4': 1, '5': 8, '10': 'enforcerChecked'},
  ],
};

/// Descriptor for `RejectBlockResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List rejectBlockResponseDescriptor =
    $convert.base64Decode('ChNSZWplY3RCbG9ja1Jlc3BvbnNlEh8KC2NvcmVfaGVpZ2h0GAEgASgNUgpjb3JlSGVpZ2h0Ei'
        'IKDWNvcmVfdGlwX2hhc2gYAiABKAlSC2NvcmVUaXBIYXNoEjgKB291dGNvbWUYAyABKA4yHi5v'
        'cmNoZXN0cmF0b3IudjEuUmVqZWN0T3V0Y29tZVIHb3V0Y29tZRInCg9lbmZvcmNlcl9oZWlnaH'
        'QYBCABKA1SDmVuZm9yY2VySGVpZ2h0EikKEGVuZm9yY2VyX3JlYnVpbHQYBSABKAhSD2VuZm9y'
        'Y2VyUmVidWlsdBIlCg5lbmZvcmNlcl9lcnJvchgGIAEoCVINZW5mb3JjZXJFcnJvchIpChBlbm'
        'ZvcmNlcl9jaGVja2VkGAcgASgIUg9lbmZvcmNlckNoZWNrZWQ=');

@$core.Deprecated('Use acceptBlockRequestDescriptor instead')
const AcceptBlockRequest$json = {
  '1': 'AcceptBlockRequest',
  '2': [
    {'1': 'block_hash', '3': 1, '4': 1, '5': 9, '10': 'blockHash'},
    {'1': 'enforcer_wait_seconds', '3': 2, '4': 1, '5': 13, '10': 'enforcerWaitSeconds'},
  ],
};

/// Descriptor for `AcceptBlockRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List acceptBlockRequestDescriptor =
    $convert.base64Decode('ChJBY2NlcHRCbG9ja1JlcXVlc3QSHQoKYmxvY2tfaGFzaBgBIAEoCVIJYmxvY2tIYXNoEjIKFW'
        'VuZm9yY2VyX3dhaXRfc2Vjb25kcxgCIAEoDVITZW5mb3JjZXJXYWl0U2Vjb25kcw==');

@$core.Deprecated('Use acceptBlockResponseDescriptor instead')
const AcceptBlockResponse$json = {
  '1': 'AcceptBlockResponse',
  '2': [
    {'1': 'core_height', '3': 1, '4': 1, '5': 13, '10': 'coreHeight'},
    {'1': 'core_tip_hash', '3': 2, '4': 1, '5': 9, '10': 'coreTipHash'},
    {'1': 'enforcer_height', '3': 3, '4': 1, '5': 13, '10': 'enforcerHeight'},
    {'1': 'enforcer_rebuilt', '3': 4, '4': 1, '5': 8, '10': 'enforcerRebuilt'},
    {'1': 'enforcer_error', '3': 5, '4': 1, '5': 9, '10': 'enforcerError'},
    {'1': 'enforcer_checked', '3': 6, '4': 1, '5': 8, '10': 'enforcerChecked'},
  ],
};

/// Descriptor for `AcceptBlockResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List acceptBlockResponseDescriptor =
    $convert.base64Decode('ChNBY2NlcHRCbG9ja1Jlc3BvbnNlEh8KC2NvcmVfaGVpZ2h0GAEgASgNUgpjb3JlSGVpZ2h0Ei'
        'IKDWNvcmVfdGlwX2hhc2gYAiABKAlSC2NvcmVUaXBIYXNoEicKD2VuZm9yY2VyX2hlaWdodBgD'
        'IAEoDVIOZW5mb3JjZXJIZWlnaHQSKQoQZW5mb3JjZXJfcmVidWlsdBgEIAEoCFIPZW5mb3JjZX'
        'JSZWJ1aWx0EiUKDmVuZm9yY2VyX2Vycm9yGAUgASgJUg1lbmZvcmNlckVycm9yEikKEGVuZm9y'
        'Y2VyX2NoZWNrZWQYBiABKAhSD2VuZm9yY2VyQ2hlY2tlZA==');

@$core.Deprecated('Use resetToBlockRequestDescriptor instead')
const ResetToBlockRequest$json = {
  '1': 'ResetToBlockRequest',
  '2': [
    {'1': 'target', '3': 1, '4': 1, '5': 9, '10': 'target'},
    {'1': 'enforcer_wait_seconds', '3': 2, '4': 1, '5': 13, '10': 'enforcerWaitSeconds'},
  ],
};

/// Descriptor for `ResetToBlockRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List resetToBlockRequestDescriptor =
    $convert.base64Decode('ChNSZXNldFRvQmxvY2tSZXF1ZXN0EhYKBnRhcmdldBgBIAEoCVIGdGFyZ2V0EjIKFWVuZm9yY2'
        'VyX3dhaXRfc2Vjb25kcxgCIAEoDVITZW5mb3JjZXJXYWl0U2Vjb25kcw==');

@$core.Deprecated('Use resetToBlockResponseDescriptor instead')
const ResetToBlockResponse$json = {
  '1': 'ResetToBlockResponse',
  '2': [
    {'1': 'phase', '3': 1, '4': 1, '5': 14, '6': '.orchestrator.v1.ResetPhase', '10': 'phase'},
    {'1': 'message', '3': 2, '4': 1, '5': 9, '10': 'message'},
    {'1': 'target_height', '3': 3, '4': 1, '5': 13, '10': 'targetHeight'},
    {'1': 'target_hash', '3': 4, '4': 1, '5': 9, '10': 'targetHash'},
    {'1': 'core_height', '3': 5, '4': 1, '5': 13, '10': 'coreHeight'},
    {'1': 'tip_height', '3': 6, '4': 1, '5': 13, '10': 'tipHeight'},
    {'1': 'blocks_done', '3': 7, '4': 1, '5': 13, '10': 'blocksDone'},
    {'1': 'blocks_total', '3': 8, '4': 1, '5': 13, '10': 'blocksTotal'},
    {'1': 'enforcer_height', '3': 9, '4': 1, '5': 13, '10': 'enforcerHeight'},
    {'1': 'enforcer_checked', '3': 10, '4': 1, '5': 8, '10': 'enforcerChecked'},
    {'1': 'enforcer_rebuilt', '3': 11, '4': 1, '5': 8, '10': 'enforcerRebuilt'},
    {'1': 'enforcer_error', '3': 12, '4': 1, '5': 9, '10': 'enforcerError'},
    {'1': 'done', '3': 13, '4': 1, '5': 8, '10': 'done'},
  ],
};

/// Descriptor for `ResetToBlockResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List resetToBlockResponseDescriptor =
    $convert.base64Decode('ChRSZXNldFRvQmxvY2tSZXNwb25zZRIxCgVwaGFzZRgBIAEoDjIbLm9yY2hlc3RyYXRvci52MS'
        '5SZXNldFBoYXNlUgVwaGFzZRIYCgdtZXNzYWdlGAIgASgJUgdtZXNzYWdlEiMKDXRhcmdldF9o'
        'ZWlnaHQYAyABKA1SDHRhcmdldEhlaWdodBIfCgt0YXJnZXRfaGFzaBgEIAEoCVIKdGFyZ2V0SG'
        'FzaBIfCgtjb3JlX2hlaWdodBgFIAEoDVIKY29yZUhlaWdodBIdCgp0aXBfaGVpZ2h0GAYgASgN'
        'Ugl0aXBIZWlnaHQSHwoLYmxvY2tzX2RvbmUYByABKA1SCmJsb2Nrc0RvbmUSIQoMYmxvY2tzX3'
        'RvdGFsGAggASgNUgtibG9ja3NUb3RhbBInCg9lbmZvcmNlcl9oZWlnaHQYCSABKA1SDmVuZm9y'
        'Y2VySGVpZ2h0EikKEGVuZm9yY2VyX2NoZWNrZWQYCiABKAhSD2VuZm9yY2VyQ2hlY2tlZBIpCh'
        'BlbmZvcmNlcl9yZWJ1aWx0GAsgASgIUg9lbmZvcmNlclJlYnVpbHQSJQoOZW5mb3JjZXJfZXJy'
        'b3IYDCABKAlSDWVuZm9yY2VyRXJyb3ISEgoEZG9uZRgNIAEoCFIEZG9uZQ==');

@$core.Deprecated('Use getCoreMempoolInfoRequestDescriptor instead')
const GetCoreMempoolInfoRequest$json = {
  '1': 'GetCoreMempoolInfoRequest',
};

/// Descriptor for `GetCoreMempoolInfoRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getCoreMempoolInfoRequestDescriptor =
    $convert.base64Decode('ChlHZXRDb3JlTWVtcG9vbEluZm9SZXF1ZXN0');

@$core.Deprecated('Use getCoreMempoolInfoResponseDescriptor instead')
const GetCoreMempoolInfoResponse$json = {
  '1': 'GetCoreMempoolInfoResponse',
  '2': [
    {'1': 'loaded', '3': 1, '4': 1, '5': 8, '10': 'loaded'},
    {'1': 'size', '3': 2, '4': 1, '5': 3, '10': 'size'},
    {'1': 'bytes', '3': 3, '4': 1, '5': 3, '10': 'bytes'},
    {'1': 'usage', '3': 4, '4': 1, '5': 3, '10': 'usage'},
    {'1': 'total_fee', '3': 5, '4': 1, '5': 1, '10': 'totalFee'},
    {'1': 'max_mempool', '3': 6, '4': 1, '5': 3, '10': 'maxMempool'},
    {'1': 'mempool_min_fee', '3': 7, '4': 1, '5': 1, '10': 'mempoolMinFee'},
    {'1': 'min_relay_tx_fee', '3': 8, '4': 1, '5': 1, '10': 'minRelayTxFee'},
    {'1': 'incremental_relay_fee', '3': 9, '4': 1, '5': 1, '10': 'incrementalRelayFee'},
    {'1': 'unbroadcast_count', '3': 10, '4': 1, '5': 3, '10': 'unbroadcastCount'},
    {'1': 'full_rbf', '3': 11, '4': 1, '5': 8, '10': 'fullRbf'},
  ],
};

/// Descriptor for `GetCoreMempoolInfoResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getCoreMempoolInfoResponseDescriptor =
    $convert.base64Decode('ChpHZXRDb3JlTWVtcG9vbEluZm9SZXNwb25zZRIWCgZsb2FkZWQYASABKAhSBmxvYWRlZBISCg'
        'RzaXplGAIgASgDUgRzaXplEhQKBWJ5dGVzGAMgASgDUgVieXRlcxIUCgV1c2FnZRgEIAEoA1IF'
        'dXNhZ2USGwoJdG90YWxfZmVlGAUgASgBUgh0b3RhbEZlZRIfCgttYXhfbWVtcG9vbBgGIAEoA1'
        'IKbWF4TWVtcG9vbBImCg9tZW1wb29sX21pbl9mZWUYByABKAFSDW1lbXBvb2xNaW5GZWUSJwoQ'
        'bWluX3JlbGF5X3R4X2ZlZRgIIAEoAVINbWluUmVsYXlUeEZlZRIyChVpbmNyZW1lbnRhbF9yZW'
        'xheV9mZWUYCSABKAFSE2luY3JlbWVudGFsUmVsYXlGZWUSKwoRdW5icm9hZGNhc3RfY291bnQY'
        'CiABKANSEHVuYnJvYWRjYXN0Q291bnQSGQoIZnVsbF9yYmYYCyABKAhSB2Z1bGxSYmY=');

@$core.Deprecated('Use getBmmContextRequestDescriptor instead')
const GetBmmContextRequest$json = {
  '1': 'GetBmmContextRequest',
};

/// Descriptor for `GetBmmContextRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBmmContextRequestDescriptor = $convert.base64Decode('ChRHZXRCbW1Db250ZXh0UmVxdWVzdA==');

@$core.Deprecated('Use getBmmContextResponseDescriptor instead')
const GetBmmContextResponse$json = {
  '1': 'GetBmmContextResponse',
  '2': [
    {'1': 'mainchain_height', '3': 1, '4': 1, '5': 5, '10': 'mainchainHeight'},
    {'1': 'mainchain_tip', '3': 2, '4': 1, '5': 9, '10': 'mainchainTip'},
    {'1': 'fee_rate_sat_vb', '3': 3, '4': 1, '5': 1, '10': 'feeRateSatVb'},
    {'1': 'mempool_txns', '3': 4, '4': 1, '5': 3, '10': 'mempoolTxns'},
    {'1': 'warnings', '3': 5, '4': 1, '5': 9, '10': 'warnings'},
  ],
};

/// Descriptor for `GetBmmContextResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getBmmContextResponseDescriptor =
    $convert.base64Decode('ChVHZXRCbW1Db250ZXh0UmVzcG9uc2USKQoQbWFpbmNoYWluX2hlaWdodBgBIAEoBVIPbWFpbm'
        'NoYWluSGVpZ2h0EiMKDW1haW5jaGFpbl90aXAYAiABKAlSDG1haW5jaGFpblRpcBIlCg9mZWVf'
        'cmF0ZV9zYXRfdmIYAyABKAFSDGZlZVJhdGVTYXRWYhIhCgxtZW1wb29sX3R4bnMYBCABKANSC2'
        '1lbXBvb2xUeG5zEhoKCHdhcm5pbmdzGAUgASgJUgh3YXJuaW5ncw==');

@$core.Deprecated('Use coreRawCallRequestDescriptor instead')
const CoreRawCallRequest$json = {
  '1': 'CoreRawCallRequest',
  '2': [
    {'1': 'method', '3': 1, '4': 1, '5': 9, '10': 'method'},
    {'1': 'params_json', '3': 2, '4': 1, '5': 9, '10': 'paramsJson'},
    {'1': 'wallet', '3': 3, '4': 1, '5': 9, '10': 'wallet'},
  ],
};

/// Descriptor for `CoreRawCallRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List coreRawCallRequestDescriptor =
    $convert.base64Decode('ChJDb3JlUmF3Q2FsbFJlcXVlc3QSFgoGbWV0aG9kGAEgASgJUgZtZXRob2QSHwoLcGFyYW1zX2'
        'pzb24YAiABKAlSCnBhcmFtc0pzb24SFgoGd2FsbGV0GAMgASgJUgZ3YWxsZXQ=');

@$core.Deprecated('Use coreRawCallResponseDescriptor instead')
const CoreRawCallResponse$json = {
  '1': 'CoreRawCallResponse',
  '2': [
    {'1': 'result_json', '3': 1, '4': 1, '5': 9, '10': 'resultJson'},
  ],
};

/// Descriptor for `CoreRawCallResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List coreRawCallResponseDescriptor =
    $convert.base64Decode('ChNDb3JlUmF3Q2FsbFJlc3BvbnNlEh8KC3Jlc3VsdF9qc29uGAEgASgJUgpyZXN1bHRKc29u');

@$core.Deprecated('Use reportCoreCallRequestDescriptor instead')
const ReportCoreCallRequest$json = {
  '1': 'ReportCoreCallRequest',
  '2': [
    {'1': 'method', '3': 1, '4': 1, '5': 9, '10': 'method'},
  ],
};

/// Descriptor for `ReportCoreCallRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List reportCoreCallRequestDescriptor =
    $convert.base64Decode('ChVSZXBvcnRDb3JlQ2FsbFJlcXVlc3QSFgoGbWV0aG9kGAEgASgJUgZtZXRob2Q=');

@$core.Deprecated('Use reportCoreCallResponseDescriptor instead')
const ReportCoreCallResponse$json = {
  '1': 'ReportCoreCallResponse',
};

/// Descriptor for `ReportCoreCallResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List reportCoreCallResponseDescriptor =
    $convert.base64Decode('ChZSZXBvcnRDb3JlQ2FsbFJlc3BvbnNl');

@$core.Deprecated('Use getForkStatusRequestDescriptor instead')
const GetForkStatusRequest$json = {
  '1': 'GetForkStatusRequest',
};

/// Descriptor for `GetForkStatusRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getForkStatusRequestDescriptor = $convert.base64Decode('ChRHZXRGb3JrU3RhdHVzUmVxdWVzdA==');

@$core.Deprecated('Use getForkStatusResponseDescriptor instead')
const GetForkStatusResponse$json = {
  '1': 'GetForkStatusResponse',
  '2': [
    {'1': 'fork_height', '3': 1, '4': 1, '5': 5, '10': 'forkHeight'},
    {'1': 'current_height', '3': 2, '4': 1, '5': 5, '10': 'currentHeight'},
    {'1': 'current_headers', '3': 4, '4': 1, '5': 5, '10': 'currentHeaders'},
    {'1': 'claim_boundary', '3': 5, '4': 1, '5': 5, '10': 'claimBoundary'},
    {'1': 'simulated', '3': 6, '4': 1, '5': 8, '10': 'simulated'},
    {'1': 'has_funds_to_claim', '3': 7, '4': 1, '5': 8, '10': 'hasFundsToClaim'},
    {'1': 'show_countdown', '3': 8, '4': 1, '5': 8, '10': 'showCountdown'},
    {'1': 'claims', '3': 9, '4': 3, '5': 11, '6': '.orchestrator.v1.ForkWalletClaim', '10': 'claims'},
    {'1': 'network_name', '3': 10, '4': 1, '5': 9, '10': 'networkName'},
    {'1': 'replay_lock_time', '3': 11, '4': 1, '5': 13, '10': 'replayLockTime'},
  ],
  '9': [
    {'1': 3, '2': 4},
  ],
};

/// Descriptor for `GetForkStatusResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getForkStatusResponseDescriptor =
    $convert.base64Decode('ChVHZXRGb3JrU3RhdHVzUmVzcG9uc2USHwoLZm9ya19oZWlnaHQYASABKAVSCmZvcmtIZWlnaH'
        'QSJQoOY3VycmVudF9oZWlnaHQYAiABKAVSDWN1cnJlbnRIZWlnaHQSJwoPY3VycmVudF9oZWFk'
        'ZXJzGAQgASgFUg5jdXJyZW50SGVhZGVycxIlCg5jbGFpbV9ib3VuZGFyeRgFIAEoBVINY2xhaW'
        '1Cb3VuZGFyeRIcCglzaW11bGF0ZWQYBiABKAhSCXNpbXVsYXRlZBIrChJoYXNfZnVuZHNfdG9f'
        'Y2xhaW0YByABKAhSD2hhc0Z1bmRzVG9DbGFpbRIlCg5zaG93X2NvdW50ZG93bhgIIAEoCFINc2'
        'hvd0NvdW50ZG93bhI4CgZjbGFpbXMYCSADKAsyIC5vcmNoZXN0cmF0b3IudjEuRm9ya1dhbGxl'
        'dENsYWltUgZjbGFpbXMSIQoMbmV0d29ya19uYW1lGAogASgJUgtuZXR3b3JrTmFtZRIoChByZX'
        'BsYXlfbG9ja190aW1lGAsgASgNUg5yZXBsYXlMb2NrVGltZUoECAMQBA==');

@$core.Deprecated('Use forkWalletClaimDescriptor instead')
const ForkWalletClaim$json = {
  '1': 'ForkWalletClaim',
  '2': [
    {'1': 'wallet_id', '3': 1, '4': 1, '5': 9, '10': 'walletId'},
    {'1': 'wallet_name', '3': 2, '4': 1, '5': 9, '10': 'walletName'},
    {'1': 'claimable_sats', '3': 3, '4': 1, '5': 4, '10': 'claimableSats'},
    {'1': 'utxos', '3': 4, '4': 3, '5': 11, '6': '.orchestrator.v1.ForkClaimUtxo', '10': 'utxos'},
  ],
  '9': [
    {'1': 5, '2': 6},
  ],
  '10': ['replay_protectable'],
};

/// Descriptor for `ForkWalletClaim`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List forkWalletClaimDescriptor =
    $convert.base64Decode('Cg9Gb3JrV2FsbGV0Q2xhaW0SGwoJd2FsbGV0X2lkGAEgASgJUgh3YWxsZXRJZBIfCgt3YWxsZX'
        'RfbmFtZRgCIAEoCVIKd2FsbGV0TmFtZRIlCg5jbGFpbWFibGVfc2F0cxgDIAEoBFINY2xhaW1h'
        'YmxlU2F0cxI0CgV1dHhvcxgEIAMoCzIeLm9yY2hlc3RyYXRvci52MS5Gb3JrQ2xhaW1VdHhvUg'
        'V1dHhvc0oECAUQBlIScmVwbGF5X3Byb3RlY3RhYmxl');

@$core.Deprecated('Use forkClaimUtxoDescriptor instead')
const ForkClaimUtxo$json = {
  '1': 'ForkClaimUtxo',
  '2': [
    {'1': 'outpoint', '3': 1, '4': 1, '5': 9, '10': 'outpoint'},
    {'1': 'address', '3': 2, '4': 1, '5': 9, '10': 'address'},
    {'1': 'sats', '3': 3, '4': 1, '5': 4, '10': 'sats'},
    {'1': 'label', '3': 4, '4': 1, '5': 9, '10': 'label'},
    {'1': 'splittable', '3': 5, '4': 1, '5': 8, '9': 0, '10': 'splittable', '17': true},
    {'1': 'height', '3': 6, '4': 1, '5': 5, '10': 'height'},
  ],
  '8': [
    {'1': '_splittable'},
  ],
};

/// Descriptor for `ForkClaimUtxo`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List forkClaimUtxoDescriptor =
    $convert.base64Decode('Cg1Gb3JrQ2xhaW1VdHhvEhoKCG91dHBvaW50GAEgASgJUghvdXRwb2ludBIYCgdhZGRyZXNzGA'
        'IgASgJUgdhZGRyZXNzEhIKBHNhdHMYAyABKARSBHNhdHMSFAoFbGFiZWwYBCABKAlSBWxhYmVs'
        'EiMKCnNwbGl0dGFibGUYBSABKAhIAFIKc3BsaXR0YWJsZYgBARIWCgZoZWlnaHQYBiABKAVSBm'
        'hlaWdodEINCgtfc3BsaXR0YWJsZQ==');

@$core.Deprecated('Use shutdownRequestDescriptor instead')
const ShutdownRequest$json = {
  '1': 'ShutdownRequest',
  '2': [
    {'1': 'only_if_last', '3': 1, '4': 1, '5': 8, '10': 'onlyIfLast'},
    {'1': 'keep_l1', '3': 2, '4': 1, '5': 8, '10': 'keepL1'},
  ],
};

/// Descriptor for `ShutdownRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List shutdownRequestDescriptor =
    $convert.base64Decode('Cg9TaHV0ZG93blJlcXVlc3QSIAoMb25seV9pZl9sYXN0GAEgASgIUgpvbmx5SWZMYXN0EhcKB2'
        'tlZXBfbDEYAiABKAhSBmtlZXBMMQ==');

@$core.Deprecated('Use shutdownResponseDescriptor instead')
const ShutdownResponse$json = {
  '1': 'ShutdownResponse',
};

/// Descriptor for `ShutdownResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List shutdownResponseDescriptor = $convert.base64Decode('ChBTaHV0ZG93blJlc3BvbnNl');

@$core.Deprecated('Use adoptOwnerRequestDescriptor instead')
const AdoptOwnerRequest$json = {
  '1': 'AdoptOwnerRequest',
  '2': [
    {'1': 'owner_pid', '3': 1, '4': 1, '5': 5, '10': 'ownerPid'},
  ],
};

/// Descriptor for `AdoptOwnerRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List adoptOwnerRequestDescriptor =
    $convert.base64Decode('ChFBZG9wdE93bmVyUmVxdWVzdBIbCglvd25lcl9waWQYASABKAVSCG93bmVyUGlk');

@$core.Deprecated('Use adoptOwnerResponseDescriptor instead')
const AdoptOwnerResponse$json = {
  '1': 'AdoptOwnerResponse',
  '2': [
    {'1': 'canceled_exit', '3': 1, '4': 1, '5': 8, '10': 'canceledExit'},
  ],
};

/// Descriptor for `AdoptOwnerResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List adoptOwnerResponseDescriptor =
    $convert.base64Decode('ChJBZG9wdE93bmVyUmVzcG9uc2USIwoNY2FuY2VsZWRfZXhpdBgBIAEoCFIMY2FuY2VsZWRFeG'
        'l0');

@$core.Deprecated('Use getParanoidModeRequestDescriptor instead')
const GetParanoidModeRequest$json = {
  '1': 'GetParanoidModeRequest',
};

/// Descriptor for `GetParanoidModeRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getParanoidModeRequestDescriptor =
    $convert.base64Decode('ChZHZXRQYXJhbm9pZE1vZGVSZXF1ZXN0');

@$core.Deprecated('Use getParanoidModeResponseDescriptor instead')
const GetParanoidModeResponse$json = {
  '1': 'GetParanoidModeResponse',
  '2': [
    {'1': 'enabled', '3': 1, '4': 1, '5': 8, '10': 'enabled'},
  ],
};

/// Descriptor for `GetParanoidModeResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List getParanoidModeResponseDescriptor =
    $convert.base64Decode('ChdHZXRQYXJhbm9pZE1vZGVSZXNwb25zZRIYCgdlbmFibGVkGAEgASgIUgdlbmFibGVk');

@$core.Deprecated('Use setParanoidModeRequestDescriptor instead')
const SetParanoidModeRequest$json = {
  '1': 'SetParanoidModeRequest',
  '2': [
    {'1': 'enabled', '3': 1, '4': 1, '5': 8, '10': 'enabled'},
  ],
};

/// Descriptor for `SetParanoidModeRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setParanoidModeRequestDescriptor =
    $convert.base64Decode('ChZTZXRQYXJhbm9pZE1vZGVSZXF1ZXN0EhgKB2VuYWJsZWQYASABKAhSB2VuYWJsZWQ=');

@$core.Deprecated('Use setParanoidModeResponseDescriptor instead')
const SetParanoidModeResponse$json = {
  '1': 'SetParanoidModeResponse',
};

/// Descriptor for `SetParanoidModeResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List setParanoidModeResponseDescriptor =
    $convert.base64Decode('ChdTZXRQYXJhbm9pZE1vZGVSZXNwb25zZQ==');

const $core.Map<$core.String, $core.dynamic> OrchestratorServiceBase$json = {
  '1': 'OrchestratorService',
  '2': [
    {'1': 'ListBinaries', '2': '.orchestrator.v1.ListBinariesRequest', '3': '.orchestrator.v1.ListBinariesResponse'},
    {
      '1': 'WatchBinaries',
      '2': '.orchestrator.v1.WatchBinariesRequest',
      '3': '.orchestrator.v1.WatchBinariesResponse',
      '6': true
    },
    {
      '1': 'WatchConnections',
      '2': '.orchestrator.v1.WatchConnectionsRequest',
      '3': '.orchestrator.v1.WatchConnectionsResponse',
      '6': true
    },
    {
      '1': 'GetBinaryStatus',
      '2': '.orchestrator.v1.GetBinaryStatusRequest',
      '3': '.orchestrator.v1.GetBinaryStatusResponse'
    },
    {'1': 'SetBinaryPath', '2': '.orchestrator.v1.SetBinaryPathRequest', '3': '.orchestrator.v1.SetBinaryPathResponse'},
    {
      '1': 'GetBinaryVersion',
      '2': '.orchestrator.v1.GetBinaryVersionRequest',
      '3': '.orchestrator.v1.GetBinaryVersionResponse'
    },
    {
      '1': 'DownloadBinary',
      '2': '.orchestrator.v1.DownloadBinaryRequest',
      '3': '.orchestrator.v1.DownloadBinaryResponse'
    },
    {'1': 'StartBinary', '2': '.orchestrator.v1.StartBinaryRequest', '3': '.orchestrator.v1.StartBinaryResponse'},
    {'1': 'StopBinary', '2': '.orchestrator.v1.StopBinaryRequest', '3': '.orchestrator.v1.StopBinaryResponse'},
    {
      '1': 'StreamLogs',
      '2': '.orchestrator.v1.StreamLogsRequest',
      '3': '.orchestrator.v1.StreamLogsResponse',
      '6': true
    },
    {
      '1': 'StreamLogFile',
      '2': '.orchestrator.v1.StreamLogFileRequest',
      '3': '.orchestrator.v1.StreamLogFileResponse',
      '6': true
    },
    {'1': 'StartWithL1', '2': '.orchestrator.v1.StartWithL1Request', '3': '.orchestrator.v1.StartWithL1Response'},
    {'1': 'RestartDaemon', '2': '.orchestrator.v1.RestartDaemonRequest', '3': '.orchestrator.v1.RestartDaemonResponse'},
    {'1': 'RestartL1', '2': '.orchestrator.v1.RestartL1Request', '3': '.orchestrator.v1.RestartL1Response'},
    {
      '1': 'ApplyUTXOSnapshot',
      '2': '.orchestrator.v1.ApplyUTXOSnapshotRequest',
      '3': '.orchestrator.v1.ApplyUTXOSnapshotResponse',
      '6': true
    },
    {
      '1': 'GetSnapshotStatus',
      '2': '.orchestrator.v1.GetSnapshotStatusRequest',
      '3': '.orchestrator.v1.GetSnapshotStatusResponse'
    },
    {
      '1': 'ShutdownAll',
      '2': '.orchestrator.v1.ShutdownAllRequest',
      '3': '.orchestrator.v1.ShutdownAllResponse',
      '6': true
    },
    {'1': 'Shutdown', '2': '.orchestrator.v1.ShutdownRequest', '3': '.orchestrator.v1.ShutdownResponse'},
    {'1': 'AdoptOwner', '2': '.orchestrator.v1.AdoptOwnerRequest', '3': '.orchestrator.v1.AdoptOwnerResponse'},
    {'1': 'GetBTCPrice', '2': '.orchestrator.v1.GetBTCPriceRequest', '3': '.orchestrator.v1.GetBTCPriceResponse'},
    {
      '1': 'GetMainchainBlockchainInfo',
      '2': '.orchestrator.v1.GetMainchainBlockchainInfoRequest',
      '3': '.orchestrator.v1.GetMainchainBlockchainInfoResponse'
    },
    {
      '1': 'ListHostedChainActivity',
      '2': '.orchestrator.v1.ListHostedChainActivityRequest',
      '3': '.orchestrator.v1.ListHostedChainActivityResponse'
    },
    {
      '1': 'GetEnforcerBlockchainInfo',
      '2': '.orchestrator.v1.GetEnforcerBlockchainInfoRequest',
      '3': '.orchestrator.v1.GetEnforcerBlockchainInfoResponse'
    },
    {'1': 'GetSyncStatus', '2': '.orchestrator.v1.GetSyncStatusRequest', '3': '.orchestrator.v1.GetSyncStatusResponse'},
    {
      '1': 'WatchSyncStatus',
      '2': '.orchestrator.v1.WatchSyncStatusRequest',
      '3': '.orchestrator.v1.WatchSyncStatusResponse',
      '6': true
    },
    {
      '1': 'GetDownloadStatus',
      '2': '.orchestrator.v1.GetDownloadStatusRequest',
      '3': '.orchestrator.v1.GetDownloadStatusResponse'
    },
    {
      '1': 'WatchDownloadStatus',
      '2': '.orchestrator.v1.WatchDownloadStatusRequest',
      '3': '.orchestrator.v1.WatchDownloadStatusResponse',
      '6': true
    },
    {
      '1': 'GetMainchainBalance',
      '2': '.orchestrator.v1.GetMainchainBalanceRequest',
      '3': '.orchestrator.v1.GetMainchainBalanceResponse'
    },
    {
      '1': 'GetSidechainBalance',
      '2': '.orchestrator.v1.GetSidechainBalanceRequest',
      '3': '.orchestrator.v1.GetSidechainBalanceResponse'
    },
    {
      '1': 'GatherFilesToDelete',
      '2': '.orchestrator.v1.GatherFilesToDeleteRequest',
      '3': '.orchestrator.v1.GatherFilesToDeleteResponse'
    },
    {
      '1': 'DeleteFiles',
      '2': '.orchestrator.v1.DeleteFilesRequest',
      '3': '.orchestrator.v1.DeleteFilesResponse',
      '6': true
    },
    {'1': 'RejectBlock', '2': '.orchestrator.v1.RejectBlockRequest', '3': '.orchestrator.v1.RejectBlockResponse'},
    {'1': 'AcceptBlock', '2': '.orchestrator.v1.AcceptBlockRequest', '3': '.orchestrator.v1.AcceptBlockResponse'},
    {
      '1': 'ResetToBlock',
      '2': '.orchestrator.v1.ResetToBlockRequest',
      '3': '.orchestrator.v1.ResetToBlockResponse',
      '6': true
    },
    {
      '1': 'GetCoreMempoolInfo',
      '2': '.orchestrator.v1.GetCoreMempoolInfoRequest',
      '3': '.orchestrator.v1.GetCoreMempoolInfoResponse'
    },
    {'1': 'GetBmmContext', '2': '.orchestrator.v1.GetBmmContextRequest', '3': '.orchestrator.v1.GetBmmContextResponse'},
    {'1': 'CoreRawCall', '2': '.orchestrator.v1.CoreRawCallRequest', '3': '.orchestrator.v1.CoreRawCallResponse'},
    {
      '1': 'ReportCoreCall',
      '2': '.orchestrator.v1.ReportCoreCallRequest',
      '3': '.orchestrator.v1.ReportCoreCallResponse'
    },
    {'1': 'GetForkStatus', '2': '.orchestrator.v1.GetForkStatusRequest', '3': '.orchestrator.v1.GetForkStatusResponse'},
    {
      '1': 'GetDatadirNetwork',
      '2': '.orchestrator.v1.GetDatadirNetworkRequest',
      '3': '.orchestrator.v1.GetDatadirNetworkResponse'
    },
    {
      '1': 'WatchAppRuns',
      '2': '.orchestrator.v1.WatchAppRunsRequest',
      '3': '.orchestrator.v1.WatchAppRunsResponse',
      '6': true
    },
    {
      '1': 'ReportAppRunExit',
      '2': '.orchestrator.v1.ReportAppRunExitRequest',
      '3': '.orchestrator.v1.ReportAppRunExitResponse'
    },
    {
      '1': 'GetSidechainAutoStart',
      '2': '.orchestrator.v1.GetSidechainAutoStartRequest',
      '3': '.orchestrator.v1.GetSidechainAutoStartResponse'
    },
    {
      '1': 'SetSidechainAutoStart',
      '2': '.orchestrator.v1.SetSidechainAutoStartRequest',
      '3': '.orchestrator.v1.SetSidechainAutoStartResponse'
    },
    {
      '1': 'GetBallotAutoReveal',
      '2': '.orchestrator.v1.GetBallotAutoRevealRequest',
      '3': '.orchestrator.v1.GetBallotAutoRevealResponse'
    },
    {
      '1': 'SetBallotAutoReveal',
      '2': '.orchestrator.v1.SetBallotAutoRevealRequest',
      '3': '.orchestrator.v1.SetBallotAutoRevealResponse'
    },
    {
      '1': 'GetParanoidMode',
      '2': '.orchestrator.v1.GetParanoidModeRequest',
      '3': '.orchestrator.v1.GetParanoidModeResponse'
    },
    {
      '1': 'SetParanoidMode',
      '2': '.orchestrator.v1.SetParanoidModeRequest',
      '3': '.orchestrator.v1.SetParanoidModeResponse'
    },
  ],
};

@$core.Deprecated('Use orchestratorServiceDescriptor instead')
const $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> OrchestratorServiceBase$messageJson = {
  '.orchestrator.v1.ListBinariesRequest': ListBinariesRequest$json,
  '.orchestrator.v1.ListBinariesResponse': ListBinariesResponse$json,
  '.orchestrator.v1.BinaryStatusMsg': BinaryStatusMsg$json,
  '.orchestrator.v1.StartupLogEntryMsg': StartupLogEntryMsg$json,
  '.orchestrator.v1.WatchBinariesRequest': WatchBinariesRequest$json,
  '.orchestrator.v1.WatchBinariesResponse': WatchBinariesResponse$json,
  '.orchestrator.v1.WatchConnectionsRequest': WatchConnectionsRequest$json,
  '.orchestrator.v1.WatchConnectionsResponse': WatchConnectionsResponse$json,
  '.orchestrator.v1.BinaryConnection': BinaryConnection$json,
  '.orchestrator.v1.GetBinaryStatusRequest': GetBinaryStatusRequest$json,
  '.orchestrator.v1.GetBinaryStatusResponse': GetBinaryStatusResponse$json,
  '.orchestrator.v1.SetBinaryPathRequest': SetBinaryPathRequest$json,
  '.orchestrator.v1.SetBinaryPathResponse': SetBinaryPathResponse$json,
  '.orchestrator.v1.GetBinaryVersionRequest': GetBinaryVersionRequest$json,
  '.orchestrator.v1.GetBinaryVersionResponse': GetBinaryVersionResponse$json,
  '.orchestrator.v1.DownloadBinaryRequest': DownloadBinaryRequest$json,
  '.orchestrator.v1.DownloadBinaryResponse': DownloadBinaryResponse$json,
  '.orchestrator.v1.StartBinaryRequest': StartBinaryRequest$json,
  '.orchestrator.v1.StartBinaryRequest.EnvEntry': StartBinaryRequest_EnvEntry$json,
  '.orchestrator.v1.StartBinaryResponse': StartBinaryResponse$json,
  '.orchestrator.v1.StopBinaryRequest': StopBinaryRequest$json,
  '.orchestrator.v1.StopBinaryResponse': StopBinaryResponse$json,
  '.orchestrator.v1.StreamLogsRequest': StreamLogsRequest$json,
  '.orchestrator.v1.StreamLogsResponse': StreamLogsResponse$json,
  '.orchestrator.v1.StreamLogFileRequest': StreamLogFileRequest$json,
  '.orchestrator.v1.StreamLogFileResponse': StreamLogFileResponse$json,
  '.orchestrator.v1.StartWithL1Request': StartWithL1Request$json,
  '.orchestrator.v1.StartWithL1Request.TargetEnvEntry': StartWithL1Request_TargetEnvEntry$json,
  '.orchestrator.v1.StartWithL1Response': StartWithL1Response$json,
  '.orchestrator.v1.RestartDaemonRequest': RestartDaemonRequest$json,
  '.orchestrator.v1.RestartDaemonResponse': RestartDaemonResponse$json,
  '.orchestrator.v1.RestartL1Request': RestartL1Request$json,
  '.orchestrator.v1.RestartL1Response': RestartL1Response$json,
  '.orchestrator.v1.ApplyUTXOSnapshotRequest': ApplyUTXOSnapshotRequest$json,
  '.orchestrator.v1.ApplyUTXOSnapshotResponse': ApplyUTXOSnapshotResponse$json,
  '.orchestrator.v1.GetSnapshotStatusRequest': GetSnapshotStatusRequest$json,
  '.orchestrator.v1.GetSnapshotStatusResponse': GetSnapshotStatusResponse$json,
  '.orchestrator.v1.ShutdownAllRequest': ShutdownAllRequest$json,
  '.orchestrator.v1.ShutdownAllResponse': ShutdownAllResponse$json,
  '.orchestrator.v1.ShutdownRequest': ShutdownRequest$json,
  '.orchestrator.v1.ShutdownResponse': ShutdownResponse$json,
  '.orchestrator.v1.AdoptOwnerRequest': AdoptOwnerRequest$json,
  '.orchestrator.v1.AdoptOwnerResponse': AdoptOwnerResponse$json,
  '.orchestrator.v1.GetBTCPriceRequest': GetBTCPriceRequest$json,
  '.orchestrator.v1.GetBTCPriceResponse': GetBTCPriceResponse$json,
  '.orchestrator.v1.GetMainchainBlockchainInfoRequest': GetMainchainBlockchainInfoRequest$json,
  '.orchestrator.v1.GetMainchainBlockchainInfoResponse': GetMainchainBlockchainInfoResponse$json,
  '.orchestrator.v1.ListHostedChainActivityRequest': ListHostedChainActivityRequest$json,
  '.orchestrator.v1.ListHostedChainActivityResponse': ListHostedChainActivityResponse$json,
  '.orchestrator.v1.HostedBlock': HostedBlock$json,
  '.orchestrator.v1.HostedTransaction': HostedTransaction$json,
  '.orchestrator.v1.GetEnforcerBlockchainInfoRequest': GetEnforcerBlockchainInfoRequest$json,
  '.orchestrator.v1.GetEnforcerBlockchainInfoResponse': GetEnforcerBlockchainInfoResponse$json,
  '.orchestrator.v1.GetSyncStatusRequest': GetSyncStatusRequest$json,
  '.orchestrator.v1.GetSyncStatusResponse': GetSyncStatusResponse$json,
  '.orchestrator.v1.ChainSync': ChainSync$json,
  '.orchestrator.v1.SidechainStatus': SidechainStatus$json,
  '.orchestrator.v1.WatchSyncStatusRequest': WatchSyncStatusRequest$json,
  '.orchestrator.v1.WatchSyncStatusResponse': WatchSyncStatusResponse$json,
  '.orchestrator.v1.GetDownloadStatusRequest': GetDownloadStatusRequest$json,
  '.orchestrator.v1.GetDownloadStatusResponse': GetDownloadStatusResponse$json,
  '.orchestrator.v1.DownloadStatus': DownloadStatus$json,
  '.orchestrator.v1.WatchDownloadStatusRequest': WatchDownloadStatusRequest$json,
  '.orchestrator.v1.WatchDownloadStatusResponse': WatchDownloadStatusResponse$json,
  '.orchestrator.v1.GetMainchainBalanceRequest': GetMainchainBalanceRequest$json,
  '.orchestrator.v1.GetMainchainBalanceResponse': GetMainchainBalanceResponse$json,
  '.orchestrator.v1.GetSidechainBalanceRequest': GetSidechainBalanceRequest$json,
  '.orchestrator.v1.GetSidechainBalanceResponse': GetSidechainBalanceResponse$json,
  '.orchestrator.v1.GatherFilesToDeleteRequest': GatherFilesToDeleteRequest$json,
  '.orchestrator.v1.SingleDeletion': SingleDeletion$json,
  '.orchestrator.v1.GatherFilesToDeleteResponse': GatherFilesToDeleteResponse$json,
  '.orchestrator.v1.ResetFileInfo': ResetFileInfo$json,
  '.orchestrator.v1.DeleteFilesRequest': DeleteFilesRequest$json,
  '.orchestrator.v1.DeleteFilesResponse': DeleteFilesResponse$json,
  '.orchestrator.v1.RejectBlockRequest': RejectBlockRequest$json,
  '.orchestrator.v1.RejectBlockResponse': RejectBlockResponse$json,
  '.orchestrator.v1.AcceptBlockRequest': AcceptBlockRequest$json,
  '.orchestrator.v1.AcceptBlockResponse': AcceptBlockResponse$json,
  '.orchestrator.v1.ResetToBlockRequest': ResetToBlockRequest$json,
  '.orchestrator.v1.ResetToBlockResponse': ResetToBlockResponse$json,
  '.orchestrator.v1.GetCoreMempoolInfoRequest': GetCoreMempoolInfoRequest$json,
  '.orchestrator.v1.GetCoreMempoolInfoResponse': GetCoreMempoolInfoResponse$json,
  '.orchestrator.v1.GetBmmContextRequest': GetBmmContextRequest$json,
  '.orchestrator.v1.GetBmmContextResponse': GetBmmContextResponse$json,
  '.orchestrator.v1.CoreRawCallRequest': CoreRawCallRequest$json,
  '.orchestrator.v1.CoreRawCallResponse': CoreRawCallResponse$json,
  '.orchestrator.v1.ReportCoreCallRequest': ReportCoreCallRequest$json,
  '.orchestrator.v1.ReportCoreCallResponse': ReportCoreCallResponse$json,
  '.orchestrator.v1.GetForkStatusRequest': GetForkStatusRequest$json,
  '.orchestrator.v1.GetForkStatusResponse': GetForkStatusResponse$json,
  '.orchestrator.v1.ForkWalletClaim': ForkWalletClaim$json,
  '.orchestrator.v1.ForkClaimUtxo': ForkClaimUtxo$json,
  '.orchestrator.v1.GetDatadirNetworkRequest': GetDatadirNetworkRequest$json,
  '.orchestrator.v1.GetDatadirNetworkResponse': GetDatadirNetworkResponse$json,
  '.orchestrator.v1.WatchAppRunsRequest': WatchAppRunsRequest$json,
  '.orchestrator.v1.WatchAppRunsResponse': WatchAppRunsResponse$json,
  '.orchestrator.v1.AppRun': AppRun$json,
  '.orchestrator.v1.AppRun.EnvEntry': AppRun_EnvEntry$json,
  '.orchestrator.v1.ReportAppRunExitRequest': ReportAppRunExitRequest$json,
  '.orchestrator.v1.ReportAppRunExitResponse': ReportAppRunExitResponse$json,
  '.orchestrator.v1.GetSidechainAutoStartRequest': GetSidechainAutoStartRequest$json,
  '.orchestrator.v1.GetSidechainAutoStartResponse': GetSidechainAutoStartResponse$json,
  '.orchestrator.v1.SetSidechainAutoStartRequest': SetSidechainAutoStartRequest$json,
  '.orchestrator.v1.SetSidechainAutoStartResponse': SetSidechainAutoStartResponse$json,
  '.orchestrator.v1.GetBallotAutoRevealRequest': GetBallotAutoRevealRequest$json,
  '.orchestrator.v1.GetBallotAutoRevealResponse': GetBallotAutoRevealResponse$json,
  '.orchestrator.v1.SetBallotAutoRevealRequest': SetBallotAutoRevealRequest$json,
  '.orchestrator.v1.SetBallotAutoRevealResponse': SetBallotAutoRevealResponse$json,
  '.orchestrator.v1.GetParanoidModeRequest': GetParanoidModeRequest$json,
  '.orchestrator.v1.GetParanoidModeResponse': GetParanoidModeResponse$json,
  '.orchestrator.v1.SetParanoidModeRequest': SetParanoidModeRequest$json,
  '.orchestrator.v1.SetParanoidModeResponse': SetParanoidModeResponse$json,
};

/// Descriptor for `OrchestratorService`. Decode as a `google.protobuf.ServiceDescriptorProto`.
final $typed_data.Uint8List orchestratorServiceDescriptor =
    $convert.base64Decode('ChNPcmNoZXN0cmF0b3JTZXJ2aWNlElsKDExpc3RCaW5hcmllcxIkLm9yY2hlc3RyYXRvci52MS'
        '5MaXN0QmluYXJpZXNSZXF1ZXN0GiUub3JjaGVzdHJhdG9yLnYxLkxpc3RCaW5hcmllc1Jlc3Bv'
        'bnNlEmAKDVdhdGNoQmluYXJpZXMSJS5vcmNoZXN0cmF0b3IudjEuV2F0Y2hCaW5hcmllc1JlcX'
        'Vlc3QaJi5vcmNoZXN0cmF0b3IudjEuV2F0Y2hCaW5hcmllc1Jlc3BvbnNlMAESaQoQV2F0Y2hD'
        'b25uZWN0aW9ucxIoLm9yY2hlc3RyYXRvci52MS5XYXRjaENvbm5lY3Rpb25zUmVxdWVzdBopLm'
        '9yY2hlc3RyYXRvci52MS5XYXRjaENvbm5lY3Rpb25zUmVzcG9uc2UwARJkCg9HZXRCaW5hcnlT'
        'dGF0dXMSJy5vcmNoZXN0cmF0b3IudjEuR2V0QmluYXJ5U3RhdHVzUmVxdWVzdBooLm9yY2hlc3'
        'RyYXRvci52MS5HZXRCaW5hcnlTdGF0dXNSZXNwb25zZRJeCg1TZXRCaW5hcnlQYXRoEiUub3Jj'
        'aGVzdHJhdG9yLnYxLlNldEJpbmFyeVBhdGhSZXF1ZXN0GiYub3JjaGVzdHJhdG9yLnYxLlNldE'
        'JpbmFyeVBhdGhSZXNwb25zZRJnChBHZXRCaW5hcnlWZXJzaW9uEigub3JjaGVzdHJhdG9yLnYx'
        'LkdldEJpbmFyeVZlcnNpb25SZXF1ZXN0Gikub3JjaGVzdHJhdG9yLnYxLkdldEJpbmFyeVZlcn'
        'Npb25SZXNwb25zZRJhCg5Eb3dubG9hZEJpbmFyeRImLm9yY2hlc3RyYXRvci52MS5Eb3dubG9h'
        'ZEJpbmFyeVJlcXVlc3QaJy5vcmNoZXN0cmF0b3IudjEuRG93bmxvYWRCaW5hcnlSZXNwb25zZR'
        'JYCgtTdGFydEJpbmFyeRIjLm9yY2hlc3RyYXRvci52MS5TdGFydEJpbmFyeVJlcXVlc3QaJC5v'
        'cmNoZXN0cmF0b3IudjEuU3RhcnRCaW5hcnlSZXNwb25zZRJVCgpTdG9wQmluYXJ5EiIub3JjaG'
        'VzdHJhdG9yLnYxLlN0b3BCaW5hcnlSZXF1ZXN0GiMub3JjaGVzdHJhdG9yLnYxLlN0b3BCaW5h'
        'cnlSZXNwb25zZRJXCgpTdHJlYW1Mb2dzEiIub3JjaGVzdHJhdG9yLnYxLlN0cmVhbUxvZ3NSZX'
        'F1ZXN0GiMub3JjaGVzdHJhdG9yLnYxLlN0cmVhbUxvZ3NSZXNwb25zZTABEmAKDVN0cmVhbUxv'
        'Z0ZpbGUSJS5vcmNoZXN0cmF0b3IudjEuU3RyZWFtTG9nRmlsZVJlcXVlc3QaJi5vcmNoZXN0cm'
        'F0b3IudjEuU3RyZWFtTG9nRmlsZVJlc3BvbnNlMAESWAoLU3RhcnRXaXRoTDESIy5vcmNoZXN0'
        'cmF0b3IudjEuU3RhcnRXaXRoTDFSZXF1ZXN0GiQub3JjaGVzdHJhdG9yLnYxLlN0YXJ0V2l0aE'
        'wxUmVzcG9uc2USXgoNUmVzdGFydERhZW1vbhIlLm9yY2hlc3RyYXRvci52MS5SZXN0YXJ0RGFl'
        'bW9uUmVxdWVzdBomLm9yY2hlc3RyYXRvci52MS5SZXN0YXJ0RGFlbW9uUmVzcG9uc2USUgoJUm'
        'VzdGFydEwxEiEub3JjaGVzdHJhdG9yLnYxLlJlc3RhcnRMMVJlcXVlc3QaIi5vcmNoZXN0cmF0'
        'b3IudjEuUmVzdGFydEwxUmVzcG9uc2USbAoRQXBwbHlVVFhPU25hcHNob3QSKS5vcmNoZXN0cm'
        'F0b3IudjEuQXBwbHlVVFhPU25hcHNob3RSZXF1ZXN0Gioub3JjaGVzdHJhdG9yLnYxLkFwcGx5'
        'VVRYT1NuYXBzaG90UmVzcG9uc2UwARJqChFHZXRTbmFwc2hvdFN0YXR1cxIpLm9yY2hlc3RyYX'
        'Rvci52MS5HZXRTbmFwc2hvdFN0YXR1c1JlcXVlc3QaKi5vcmNoZXN0cmF0b3IudjEuR2V0U25h'
        'cHNob3RTdGF0dXNSZXNwb25zZRJaCgtTaHV0ZG93bkFsbBIjLm9yY2hlc3RyYXRvci52MS5TaH'
        'V0ZG93bkFsbFJlcXVlc3QaJC5vcmNoZXN0cmF0b3IudjEuU2h1dGRvd25BbGxSZXNwb25zZTAB'
        'Ek8KCFNodXRkb3duEiAub3JjaGVzdHJhdG9yLnYxLlNodXRkb3duUmVxdWVzdBohLm9yY2hlc3'
        'RyYXRvci52MS5TaHV0ZG93blJlc3BvbnNlElUKCkFkb3B0T3duZXISIi5vcmNoZXN0cmF0b3Iu'
        'djEuQWRvcHRPd25lclJlcXVlc3QaIy5vcmNoZXN0cmF0b3IudjEuQWRvcHRPd25lclJlc3Bvbn'
        'NlElgKC0dldEJUQ1ByaWNlEiMub3JjaGVzdHJhdG9yLnYxLkdldEJUQ1ByaWNlUmVxdWVzdBok'
        'Lm9yY2hlc3RyYXRvci52MS5HZXRCVENQcmljZVJlc3BvbnNlEoUBChpHZXRNYWluY2hhaW5CbG'
        '9ja2NoYWluSW5mbxIyLm9yY2hlc3RyYXRvci52MS5HZXRNYWluY2hhaW5CbG9ja2NoYWluSW5m'
        'b1JlcXVlc3QaMy5vcmNoZXN0cmF0b3IudjEuR2V0TWFpbmNoYWluQmxvY2tjaGFpbkluZm9SZX'
        'Nwb25zZRJ8ChdMaXN0SG9zdGVkQ2hhaW5BY3Rpdml0eRIvLm9yY2hlc3RyYXRvci52MS5MaXN0'
        'SG9zdGVkQ2hhaW5BY3Rpdml0eVJlcXVlc3QaMC5vcmNoZXN0cmF0b3IudjEuTGlzdEhvc3RlZE'
        'NoYWluQWN0aXZpdHlSZXNwb25zZRKCAQoZR2V0RW5mb3JjZXJCbG9ja2NoYWluSW5mbxIxLm9y'
        'Y2hlc3RyYXRvci52MS5HZXRFbmZvcmNlckJsb2NrY2hhaW5JbmZvUmVxdWVzdBoyLm9yY2hlc3'
        'RyYXRvci52MS5HZXRFbmZvcmNlckJsb2NrY2hhaW5JbmZvUmVzcG9uc2USXgoNR2V0U3luY1N0'
        'YXR1cxIlLm9yY2hlc3RyYXRvci52MS5HZXRTeW5jU3RhdHVzUmVxdWVzdBomLm9yY2hlc3RyYX'
        'Rvci52MS5HZXRTeW5jU3RhdHVzUmVzcG9uc2USZgoPV2F0Y2hTeW5jU3RhdHVzEicub3JjaGVz'
        'dHJhdG9yLnYxLldhdGNoU3luY1N0YXR1c1JlcXVlc3QaKC5vcmNoZXN0cmF0b3IudjEuV2F0Y2'
        'hTeW5jU3RhdHVzUmVzcG9uc2UwARJqChFHZXREb3dubG9hZFN0YXR1cxIpLm9yY2hlc3RyYXRv'
        'ci52MS5HZXREb3dubG9hZFN0YXR1c1JlcXVlc3QaKi5vcmNoZXN0cmF0b3IudjEuR2V0RG93bm'
        'xvYWRTdGF0dXNSZXNwb25zZRJyChNXYXRjaERvd25sb2FkU3RhdHVzEisub3JjaGVzdHJhdG9y'
        'LnYxLldhdGNoRG93bmxvYWRTdGF0dXNSZXF1ZXN0Giwub3JjaGVzdHJhdG9yLnYxLldhdGNoRG'
        '93bmxvYWRTdGF0dXNSZXNwb25zZTABEnAKE0dldE1haW5jaGFpbkJhbGFuY2USKy5vcmNoZXN0'
        'cmF0b3IudjEuR2V0TWFpbmNoYWluQmFsYW5jZVJlcXVlc3QaLC5vcmNoZXN0cmF0b3IudjEuR2'
        'V0TWFpbmNoYWluQmFsYW5jZVJlc3BvbnNlEnAKE0dldFNpZGVjaGFpbkJhbGFuY2USKy5vcmNo'
        'ZXN0cmF0b3IudjEuR2V0U2lkZWNoYWluQmFsYW5jZVJlcXVlc3QaLC5vcmNoZXN0cmF0b3Iudj'
        'EuR2V0U2lkZWNoYWluQmFsYW5jZVJlc3BvbnNlEnAKE0dhdGhlckZpbGVzVG9EZWxldGUSKy5v'
        'cmNoZXN0cmF0b3IudjEuR2F0aGVyRmlsZXNUb0RlbGV0ZVJlcXVlc3QaLC5vcmNoZXN0cmF0b3'
        'IudjEuR2F0aGVyRmlsZXNUb0RlbGV0ZVJlc3BvbnNlEloKC0RlbGV0ZUZpbGVzEiMub3JjaGVz'
        'dHJhdG9yLnYxLkRlbGV0ZUZpbGVzUmVxdWVzdBokLm9yY2hlc3RyYXRvci52MS5EZWxldGVGaW'
        'xlc1Jlc3BvbnNlMAESWAoLUmVqZWN0QmxvY2sSIy5vcmNoZXN0cmF0b3IudjEuUmVqZWN0Qmxv'
        'Y2tSZXF1ZXN0GiQub3JjaGVzdHJhdG9yLnYxLlJlamVjdEJsb2NrUmVzcG9uc2USWAoLQWNjZX'
        'B0QmxvY2sSIy5vcmNoZXN0cmF0b3IudjEuQWNjZXB0QmxvY2tSZXF1ZXN0GiQub3JjaGVzdHJh'
        'dG9yLnYxLkFjY2VwdEJsb2NrUmVzcG9uc2USXQoMUmVzZXRUb0Jsb2NrEiQub3JjaGVzdHJhdG'
        '9yLnYxLlJlc2V0VG9CbG9ja1JlcXVlc3QaJS5vcmNoZXN0cmF0b3IudjEuUmVzZXRUb0Jsb2Nr'
        'UmVzcG9uc2UwARJtChJHZXRDb3JlTWVtcG9vbEluZm8SKi5vcmNoZXN0cmF0b3IudjEuR2V0Q2'
        '9yZU1lbXBvb2xJbmZvUmVxdWVzdBorLm9yY2hlc3RyYXRvci52MS5HZXRDb3JlTWVtcG9vbElu'
        'Zm9SZXNwb25zZRJeCg1HZXRCbW1Db250ZXh0EiUub3JjaGVzdHJhdG9yLnYxLkdldEJtbUNvbn'
        'RleHRSZXF1ZXN0GiYub3JjaGVzdHJhdG9yLnYxLkdldEJtbUNvbnRleHRSZXNwb25zZRJYCgtD'
        'b3JlUmF3Q2FsbBIjLm9yY2hlc3RyYXRvci52MS5Db3JlUmF3Q2FsbFJlcXVlc3QaJC5vcmNoZX'
        'N0cmF0b3IudjEuQ29yZVJhd0NhbGxSZXNwb25zZRJhCg5SZXBvcnRDb3JlQ2FsbBImLm9yY2hl'
        'c3RyYXRvci52MS5SZXBvcnRDb3JlQ2FsbFJlcXVlc3QaJy5vcmNoZXN0cmF0b3IudjEuUmVwb3'
        'J0Q29yZUNhbGxSZXNwb25zZRJeCg1HZXRGb3JrU3RhdHVzEiUub3JjaGVzdHJhdG9yLnYxLkdl'
        'dEZvcmtTdGF0dXNSZXF1ZXN0GiYub3JjaGVzdHJhdG9yLnYxLkdldEZvcmtTdGF0dXNSZXNwb2'
        '5zZRJqChFHZXREYXRhZGlyTmV0d29yaxIpLm9yY2hlc3RyYXRvci52MS5HZXREYXRhZGlyTmV0'
        'd29ya1JlcXVlc3QaKi5vcmNoZXN0cmF0b3IudjEuR2V0RGF0YWRpck5ldHdvcmtSZXNwb25zZR'
        'JdCgxXYXRjaEFwcFJ1bnMSJC5vcmNoZXN0cmF0b3IudjEuV2F0Y2hBcHBSdW5zUmVxdWVzdBol'
        'Lm9yY2hlc3RyYXRvci52MS5XYXRjaEFwcFJ1bnNSZXNwb25zZTABEmcKEFJlcG9ydEFwcFJ1bk'
        'V4aXQSKC5vcmNoZXN0cmF0b3IudjEuUmVwb3J0QXBwUnVuRXhpdFJlcXVlc3QaKS5vcmNoZXN0'
        'cmF0b3IudjEuUmVwb3J0QXBwUnVuRXhpdFJlc3BvbnNlEnYKFUdldFNpZGVjaGFpbkF1dG9TdG'
        'FydBItLm9yY2hlc3RyYXRvci52MS5HZXRTaWRlY2hhaW5BdXRvU3RhcnRSZXF1ZXN0Gi4ub3Jj'
        'aGVzdHJhdG9yLnYxLkdldFNpZGVjaGFpbkF1dG9TdGFydFJlc3BvbnNlEnYKFVNldFNpZGVjaG'
        'FpbkF1dG9TdGFydBItLm9yY2hlc3RyYXRvci52MS5TZXRTaWRlY2hhaW5BdXRvU3RhcnRSZXF1'
        'ZXN0Gi4ub3JjaGVzdHJhdG9yLnYxLlNldFNpZGVjaGFpbkF1dG9TdGFydFJlc3BvbnNlEnAKE0'
        'dldEJhbGxvdEF1dG9SZXZlYWwSKy5vcmNoZXN0cmF0b3IudjEuR2V0QmFsbG90QXV0b1JldmVh'
        'bFJlcXVlc3QaLC5vcmNoZXN0cmF0b3IudjEuR2V0QmFsbG90QXV0b1JldmVhbFJlc3BvbnNlEn'
        'AKE1NldEJhbGxvdEF1dG9SZXZlYWwSKy5vcmNoZXN0cmF0b3IudjEuU2V0QmFsbG90QXV0b1Jl'
        'dmVhbFJlcXVlc3QaLC5vcmNoZXN0cmF0b3IudjEuU2V0QmFsbG90QXV0b1JldmVhbFJlc3Bvbn'
        'NlEmQKD0dldFBhcmFub2lkTW9kZRInLm9yY2hlc3RyYXRvci52MS5HZXRQYXJhbm9pZE1vZGVS'
        'ZXF1ZXN0Gigub3JjaGVzdHJhdG9yLnYxLkdldFBhcmFub2lkTW9kZVJlc3BvbnNlEmQKD1NldF'
        'BhcmFub2lkTW9kZRInLm9yY2hlc3RyYXRvci52MS5TZXRQYXJhbm9pZE1vZGVSZXF1ZXN0Gigu'
        'b3JjaGVzdHJhdG9yLnYxLlNldFBhcmFub2lkTW9kZVJlc3BvbnNl');
