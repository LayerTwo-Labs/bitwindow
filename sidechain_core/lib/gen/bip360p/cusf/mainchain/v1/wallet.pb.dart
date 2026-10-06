//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/wallet.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import '../../../google/protobuf/timestamp.pb.dart' as $6;
import '../../../google/protobuf/wrappers.pb.dart' as $0;
import '../../common/v1/common.pb.dart' as $1;
import 'wallet.pbenum.dart';

export 'wallet.pbenum.dart';

class WalletTransaction_Confirmation extends $pb.GeneratedMessage {
  factory WalletTransaction_Confirmation({
    $core.int? height,
    $1.ReverseHex? blockHash,
    $6.Timestamp? timestamp,
  }) {
    final $result = create();
    if (height != null) {
      $result.height = height;
    }
    if (blockHash != null) {
      $result.blockHash = blockHash;
    }
    if (timestamp != null) {
      $result.timestamp = timestamp;
    }
    return $result;
  }
  WalletTransaction_Confirmation._() : super();
  factory WalletTransaction_Confirmation.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory WalletTransaction_Confirmation.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'WalletTransaction.Confirmation', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'height', $pb.PbFieldType.OU3)
    ..aOM<$1.ReverseHex>(2, _omitFieldNames ? '' : 'blockHash', subBuilder: $1.ReverseHex.create)
    ..aOM<$6.Timestamp>(3, _omitFieldNames ? '' : 'timestamp', subBuilder: $6.Timestamp.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  WalletTransaction_Confirmation clone() => WalletTransaction_Confirmation()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  WalletTransaction_Confirmation copyWith(void Function(WalletTransaction_Confirmation) updates) => super.copyWith((message) => updates(message as WalletTransaction_Confirmation)) as WalletTransaction_Confirmation;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static WalletTransaction_Confirmation create() => WalletTransaction_Confirmation._();
  WalletTransaction_Confirmation createEmptyInstance() => create();
  static $pb.PbList<WalletTransaction_Confirmation> createRepeated() => $pb.PbList<WalletTransaction_Confirmation>();
  @$core.pragma('dart2js:noInline')
  static WalletTransaction_Confirmation getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<WalletTransaction_Confirmation>(create);
  static WalletTransaction_Confirmation? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get height => $_getIZ(0);
  @$pb.TagNumber(1)
  set height($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasHeight() => $_has(0);
  @$pb.TagNumber(1)
  void clearHeight() => clearField(1);

  @$pb.TagNumber(2)
  $1.ReverseHex get blockHash => $_getN(1);
  @$pb.TagNumber(2)
  set blockHash($1.ReverseHex v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasBlockHash() => $_has(1);
  @$pb.TagNumber(2)
  void clearBlockHash() => clearField(2);
  @$pb.TagNumber(2)
  $1.ReverseHex ensureBlockHash() => $_ensure(1);

  @$pb.TagNumber(3)
  $6.Timestamp get timestamp => $_getN(2);
  @$pb.TagNumber(3)
  set timestamp($6.Timestamp v) { setField(3, v); }
  @$pb.TagNumber(3)
  $core.bool hasTimestamp() => $_has(2);
  @$pb.TagNumber(3)
  void clearTimestamp() => clearField(3);
  @$pb.TagNumber(3)
  $6.Timestamp ensureTimestamp() => $_ensure(2);
}

class WalletTransaction extends $pb.GeneratedMessage {
  factory WalletTransaction({
    $1.ReverseHex? txid,
    $fixnum.Int64? feeSats,
    $fixnum.Int64? receivedSats,
    $fixnum.Int64? sentSats,
    WalletTransaction_Confirmation? confirmationInfo,
    $1.ConsensusHex? rawTransaction,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (feeSats != null) {
      $result.feeSats = feeSats;
    }
    if (receivedSats != null) {
      $result.receivedSats = receivedSats;
    }
    if (sentSats != null) {
      $result.sentSats = sentSats;
    }
    if (confirmationInfo != null) {
      $result.confirmationInfo = confirmationInfo;
    }
    if (rawTransaction != null) {
      $result.rawTransaction = rawTransaction;
    }
    return $result;
  }
  WalletTransaction._() : super();
  factory WalletTransaction.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory WalletTransaction.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'WalletTransaction', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..a<$fixnum.Int64>(2, _omitFieldNames ? '' : 'feeSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(3, _omitFieldNames ? '' : 'receivedSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(4, _omitFieldNames ? '' : 'sentSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOM<WalletTransaction_Confirmation>(5, _omitFieldNames ? '' : 'confirmationInfo', subBuilder: WalletTransaction_Confirmation.create)
    ..aOM<$1.ConsensusHex>(6, _omitFieldNames ? '' : 'rawTransaction', subBuilder: $1.ConsensusHex.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  WalletTransaction clone() => WalletTransaction()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  WalletTransaction copyWith(void Function(WalletTransaction) updates) => super.copyWith((message) => updates(message as WalletTransaction)) as WalletTransaction;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static WalletTransaction create() => WalletTransaction._();
  WalletTransaction createEmptyInstance() => create();
  static $pb.PbList<WalletTransaction> createRepeated() => $pb.PbList<WalletTransaction>();
  @$core.pragma('dart2js:noInline')
  static WalletTransaction getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<WalletTransaction>(create);
  static WalletTransaction? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  @$pb.TagNumber(2)
  $fixnum.Int64 get feeSats => $_getI64(1);
  @$pb.TagNumber(2)
  set feeSats($fixnum.Int64 v) { $_setInt64(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasFeeSats() => $_has(1);
  @$pb.TagNumber(2)
  void clearFeeSats() => clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get receivedSats => $_getI64(2);
  @$pb.TagNumber(3)
  set receivedSats($fixnum.Int64 v) { $_setInt64(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasReceivedSats() => $_has(2);
  @$pb.TagNumber(3)
  void clearReceivedSats() => clearField(3);

  @$pb.TagNumber(4)
  $fixnum.Int64 get sentSats => $_getI64(3);
  @$pb.TagNumber(4)
  set sentSats($fixnum.Int64 v) { $_setInt64(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasSentSats() => $_has(3);
  @$pb.TagNumber(4)
  void clearSentSats() => clearField(4);

  @$pb.TagNumber(5)
  WalletTransaction_Confirmation get confirmationInfo => $_getN(4);
  @$pb.TagNumber(5)
  set confirmationInfo(WalletTransaction_Confirmation v) { setField(5, v); }
  @$pb.TagNumber(5)
  $core.bool hasConfirmationInfo() => $_has(4);
  @$pb.TagNumber(5)
  void clearConfirmationInfo() => clearField(5);
  @$pb.TagNumber(5)
  WalletTransaction_Confirmation ensureConfirmationInfo() => $_ensure(4);

  @$pb.TagNumber(6)
  $1.ConsensusHex get rawTransaction => $_getN(5);
  @$pb.TagNumber(6)
  set rawTransaction($1.ConsensusHex v) { setField(6, v); }
  @$pb.TagNumber(6)
  $core.bool hasRawTransaction() => $_has(5);
  @$pb.TagNumber(6)
  void clearRawTransaction() => clearField(6);
  @$pb.TagNumber(6)
  $1.ConsensusHex ensureRawTransaction() => $_ensure(5);
}

class CreateNewAddressRequest extends $pb.GeneratedMessage {
  factory CreateNewAddressRequest() => create();
  CreateNewAddressRequest._() : super();
  factory CreateNewAddressRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory CreateNewAddressRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'CreateNewAddressRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  CreateNewAddressRequest clone() => CreateNewAddressRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  CreateNewAddressRequest copyWith(void Function(CreateNewAddressRequest) updates) => super.copyWith((message) => updates(message as CreateNewAddressRequest)) as CreateNewAddressRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CreateNewAddressRequest create() => CreateNewAddressRequest._();
  CreateNewAddressRequest createEmptyInstance() => create();
  static $pb.PbList<CreateNewAddressRequest> createRepeated() => $pb.PbList<CreateNewAddressRequest>();
  @$core.pragma('dart2js:noInline')
  static CreateNewAddressRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CreateNewAddressRequest>(create);
  static CreateNewAddressRequest? _defaultInstance;
}

class CreateNewAddressResponse extends $pb.GeneratedMessage {
  factory CreateNewAddressResponse({
    $core.String? address,
  }) {
    final $result = create();
    if (address != null) {
      $result.address = address;
    }
    return $result;
  }
  CreateNewAddressResponse._() : super();
  factory CreateNewAddressResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory CreateNewAddressResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'CreateNewAddressResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'address')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  CreateNewAddressResponse clone() => CreateNewAddressResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  CreateNewAddressResponse copyWith(void Function(CreateNewAddressResponse) updates) => super.copyWith((message) => updates(message as CreateNewAddressResponse)) as CreateNewAddressResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CreateNewAddressResponse create() => CreateNewAddressResponse._();
  CreateNewAddressResponse createEmptyInstance() => create();
  static $pb.PbList<CreateNewAddressResponse> createRepeated() => $pb.PbList<CreateNewAddressResponse>();
  @$core.pragma('dart2js:noInline')
  static CreateNewAddressResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CreateNewAddressResponse>(create);
  static CreateNewAddressResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get address => $_getSZ(0);
  @$pb.TagNumber(1)
  set address($core.String v) { $_setString(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasAddress() => $_has(0);
  @$pb.TagNumber(1)
  void clearAddress() => clearField(1);
}

class CreateWalletRequest extends $pb.GeneratedMessage {
  factory CreateWalletRequest({
    $core.Iterable<$core.String>? mnemonicWords,
    $core.String? mnemonicPath,
    $core.String? password,
  }) {
    final $result = create();
    if (mnemonicWords != null) {
      $result.mnemonicWords.addAll(mnemonicWords);
    }
    if (mnemonicPath != null) {
      $result.mnemonicPath = mnemonicPath;
    }
    if (password != null) {
      $result.password = password;
    }
    return $result;
  }
  CreateWalletRequest._() : super();
  factory CreateWalletRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory CreateWalletRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'CreateWalletRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..pPS(1, _omitFieldNames ? '' : 'mnemonicWords')
    ..aOS(2, _omitFieldNames ? '' : 'mnemonicPath')
    ..aOS(3, _omitFieldNames ? '' : 'password')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  CreateWalletRequest clone() => CreateWalletRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  CreateWalletRequest copyWith(void Function(CreateWalletRequest) updates) => super.copyWith((message) => updates(message as CreateWalletRequest)) as CreateWalletRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CreateWalletRequest create() => CreateWalletRequest._();
  CreateWalletRequest createEmptyInstance() => create();
  static $pb.PbList<CreateWalletRequest> createRepeated() => $pb.PbList<CreateWalletRequest>();
  @$core.pragma('dart2js:noInline')
  static CreateWalletRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CreateWalletRequest>(create);
  static CreateWalletRequest? _defaultInstance;

  /// BIP39 mnemonic. 12 or 24 words.
  @$pb.TagNumber(1)
  $core.List<$core.String> get mnemonicWords => $_getList(0);

  /// Path to a file containing the mnemonic.
  @$pb.TagNumber(2)
  $core.String get mnemonicPath => $_getSZ(1);
  @$pb.TagNumber(2)
  set mnemonicPath($core.String v) { $_setString(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasMnemonicPath() => $_has(1);
  @$pb.TagNumber(2)
  void clearMnemonicPath() => clearField(2);

  /// Password for the wallet. Used to encrypt the mnemonic in storage.
  /// NOT a BIP39 passphrase.
  @$pb.TagNumber(3)
  $core.String get password => $_getSZ(2);
  @$pb.TagNumber(3)
  set password($core.String v) { $_setString(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasPassword() => $_has(2);
  @$pb.TagNumber(3)
  void clearPassword() => clearField(3);
}

class CreateWalletResponse extends $pb.GeneratedMessage {
  factory CreateWalletResponse() => create();
  CreateWalletResponse._() : super();
  factory CreateWalletResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory CreateWalletResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'CreateWalletResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  CreateWalletResponse clone() => CreateWalletResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  CreateWalletResponse copyWith(void Function(CreateWalletResponse) updates) => super.copyWith((message) => updates(message as CreateWalletResponse)) as CreateWalletResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static CreateWalletResponse create() => CreateWalletResponse._();
  CreateWalletResponse createEmptyInstance() => create();
  static $pb.PbList<CreateWalletResponse> createRepeated() => $pb.PbList<CreateWalletResponse>();
  @$core.pragma('dart2js:noInline')
  static CreateWalletResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<CreateWalletResponse>(create);
  static CreateWalletResponse? _defaultInstance;
}

class FullScanRequest extends $pb.GeneratedMessage {
  factory FullScanRequest() => create();
  FullScanRequest._() : super();
  factory FullScanRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory FullScanRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'FullScanRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  FullScanRequest clone() => FullScanRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  FullScanRequest copyWith(void Function(FullScanRequest) updates) => super.copyWith((message) => updates(message as FullScanRequest)) as FullScanRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FullScanRequest create() => FullScanRequest._();
  FullScanRequest createEmptyInstance() => create();
  static $pb.PbList<FullScanRequest> createRepeated() => $pb.PbList<FullScanRequest>();
  @$core.pragma('dart2js:noInline')
  static FullScanRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<FullScanRequest>(create);
  static FullScanRequest? _defaultInstance;
}

class FullScanResponse extends $pb.GeneratedMessage {
  factory FullScanResponse({
    $1.ReverseHex? tipHash,
  }) {
    final $result = create();
    if (tipHash != null) {
      $result.tipHash = tipHash;
    }
    return $result;
  }
  FullScanResponse._() : super();
  factory FullScanResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory FullScanResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'FullScanResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'tipHash', subBuilder: $1.ReverseHex.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  FullScanResponse clone() => FullScanResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  FullScanResponse copyWith(void Function(FullScanResponse) updates) => super.copyWith((message) => updates(message as FullScanResponse)) as FullScanResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static FullScanResponse create() => FullScanResponse._();
  FullScanResponse createEmptyInstance() => create();
  static $pb.PbList<FullScanResponse> createRepeated() => $pb.PbList<FullScanResponse>();
  @$core.pragma('dart2js:noInline')
  static FullScanResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<FullScanResponse>(create);
  static FullScanResponse? _defaultInstance;

  /// The chain tip the wallet is synced to after the scan.
  @$pb.TagNumber(1)
  $1.ReverseHex get tipHash => $_getN(0);
  @$pb.TagNumber(1)
  set tipHash($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTipHash() => $_has(0);
  @$pb.TagNumber(1)
  void clearTipHash() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTipHash() => $_ensure(0);
}

class GetBalanceRequest extends $pb.GeneratedMessage {
  factory GetBalanceRequest() => create();
  GetBalanceRequest._() : super();
  factory GetBalanceRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetBalanceRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetBalanceRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetBalanceRequest clone() => GetBalanceRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetBalanceRequest copyWith(void Function(GetBalanceRequest) updates) => super.copyWith((message) => updates(message as GetBalanceRequest)) as GetBalanceRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetBalanceRequest create() => GetBalanceRequest._();
  GetBalanceRequest createEmptyInstance() => create();
  static $pb.PbList<GetBalanceRequest> createRepeated() => $pb.PbList<GetBalanceRequest>();
  @$core.pragma('dart2js:noInline')
  static GetBalanceRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetBalanceRequest>(create);
  static GetBalanceRequest? _defaultInstance;
}

class GetBalanceResponse extends $pb.GeneratedMessage {
  factory GetBalanceResponse({
    $fixnum.Int64? confirmedSats,
    $fixnum.Int64? pendingSats,
    $core.bool? hasSynced,
  }) {
    final $result = create();
    if (confirmedSats != null) {
      $result.confirmedSats = confirmedSats;
    }
    if (pendingSats != null) {
      $result.pendingSats = pendingSats;
    }
    if (hasSynced != null) {
      $result.hasSynced = hasSynced;
    }
    return $result;
  }
  GetBalanceResponse._() : super();
  factory GetBalanceResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetBalanceResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetBalanceResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..a<$fixnum.Int64>(1, _omitFieldNames ? '' : 'confirmedSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(2, _omitFieldNames ? '' : 'pendingSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOB(3, _omitFieldNames ? '' : 'hasSynced')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetBalanceResponse clone() => GetBalanceResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetBalanceResponse copyWith(void Function(GetBalanceResponse) updates) => super.copyWith((message) => updates(message as GetBalanceResponse)) as GetBalanceResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetBalanceResponse create() => GetBalanceResponse._();
  GetBalanceResponse createEmptyInstance() => create();
  static $pb.PbList<GetBalanceResponse> createRepeated() => $pb.PbList<GetBalanceResponse>();
  @$core.pragma('dart2js:noInline')
  static GetBalanceResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetBalanceResponse>(create);
  static GetBalanceResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $fixnum.Int64 get confirmedSats => $_getI64(0);
  @$pb.TagNumber(1)
  set confirmedSats($fixnum.Int64 v) { $_setInt64(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasConfirmedSats() => $_has(0);
  @$pb.TagNumber(1)
  void clearConfirmedSats() => clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get pendingSats => $_getI64(1);
  @$pb.TagNumber(2)
  set pendingSats($fixnum.Int64 v) { $_setInt64(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasPendingSats() => $_has(1);
  @$pb.TagNumber(2)
  void clearPendingSats() => clearField(2);

  /// Whether the wallet has completed its initial sync.
  @$pb.TagNumber(3)
  $core.bool get hasSynced => $_getBF(2);
  @$pb.TagNumber(3)
  set hasSynced($core.bool v) { $_setBool(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasHasSynced() => $_has(2);
  @$pb.TagNumber(3)
  void clearHasSynced() => clearField(3);
}

class ListTransactionsRequest extends $pb.GeneratedMessage {
  factory ListTransactionsRequest() => create();
  ListTransactionsRequest._() : super();
  factory ListTransactionsRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ListTransactionsRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ListTransactionsRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ListTransactionsRequest clone() => ListTransactionsRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ListTransactionsRequest copyWith(void Function(ListTransactionsRequest) updates) => super.copyWith((message) => updates(message as ListTransactionsRequest)) as ListTransactionsRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListTransactionsRequest create() => ListTransactionsRequest._();
  ListTransactionsRequest createEmptyInstance() => create();
  static $pb.PbList<ListTransactionsRequest> createRepeated() => $pb.PbList<ListTransactionsRequest>();
  @$core.pragma('dart2js:noInline')
  static ListTransactionsRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ListTransactionsRequest>(create);
  static ListTransactionsRequest? _defaultInstance;
}

class ListTransactionsResponse extends $pb.GeneratedMessage {
  factory ListTransactionsResponse({
    $core.Iterable<WalletTransaction>? transactions,
  }) {
    final $result = create();
    if (transactions != null) {
      $result.transactions.addAll(transactions);
    }
    return $result;
  }
  ListTransactionsResponse._() : super();
  factory ListTransactionsResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ListTransactionsResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ListTransactionsResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..pc<WalletTransaction>(1, _omitFieldNames ? '' : 'transactions', $pb.PbFieldType.PM, subBuilder: WalletTransaction.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ListTransactionsResponse clone() => ListTransactionsResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ListTransactionsResponse copyWith(void Function(ListTransactionsResponse) updates) => super.copyWith((message) => updates(message as ListTransactionsResponse)) as ListTransactionsResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListTransactionsResponse create() => ListTransactionsResponse._();
  ListTransactionsResponse createEmptyInstance() => create();
  static $pb.PbList<ListTransactionsResponse> createRepeated() => $pb.PbList<ListTransactionsResponse>();
  @$core.pragma('dart2js:noInline')
  static ListTransactionsResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ListTransactionsResponse>(create);
  static ListTransactionsResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<WalletTransaction> get transactions => $_getList(0);
}

enum SendTransactionRequest_FeeRate_Fee {
  satPerVbyte, 
  sats, 
  notSet
}

class SendTransactionRequest_FeeRate extends $pb.GeneratedMessage {
  factory SendTransactionRequest_FeeRate({
    $fixnum.Int64? satPerVbyte,
    $fixnum.Int64? sats,
  }) {
    final $result = create();
    if (satPerVbyte != null) {
      $result.satPerVbyte = satPerVbyte;
    }
    if (sats != null) {
      $result.sats = sats;
    }
    return $result;
  }
  SendTransactionRequest_FeeRate._() : super();
  factory SendTransactionRequest_FeeRate.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SendTransactionRequest_FeeRate.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static const $core.Map<$core.int, SendTransactionRequest_FeeRate_Fee> _SendTransactionRequest_FeeRate_FeeByTag = {
    1 : SendTransactionRequest_FeeRate_Fee.satPerVbyte,
    2 : SendTransactionRequest_FeeRate_Fee.sats,
    0 : SendTransactionRequest_FeeRate_Fee.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SendTransactionRequest.FeeRate', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..oo(0, [1, 2])
    ..a<$fixnum.Int64>(1, _omitFieldNames ? '' : 'satPerVbyte', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(2, _omitFieldNames ? '' : 'sats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SendTransactionRequest_FeeRate clone() => SendTransactionRequest_FeeRate()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SendTransactionRequest_FeeRate copyWith(void Function(SendTransactionRequest_FeeRate) updates) => super.copyWith((message) => updates(message as SendTransactionRequest_FeeRate)) as SendTransactionRequest_FeeRate;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SendTransactionRequest_FeeRate create() => SendTransactionRequest_FeeRate._();
  SendTransactionRequest_FeeRate createEmptyInstance() => create();
  static $pb.PbList<SendTransactionRequest_FeeRate> createRepeated() => $pb.PbList<SendTransactionRequest_FeeRate>();
  @$core.pragma('dart2js:noInline')
  static SendTransactionRequest_FeeRate getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SendTransactionRequest_FeeRate>(create);
  static SendTransactionRequest_FeeRate? _defaultInstance;

  SendTransactionRequest_FeeRate_Fee whichFee() => _SendTransactionRequest_FeeRate_FeeByTag[$_whichOneof(0)]!;
  void clearFee() => clearField($_whichOneof(0));

  /// Fee rate, measured in sat/vbyte.
  @$pb.TagNumber(1)
  $fixnum.Int64 get satPerVbyte => $_getI64(0);
  @$pb.TagNumber(1)
  set satPerVbyte($fixnum.Int64 v) { $_setInt64(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasSatPerVbyte() => $_has(0);
  @$pb.TagNumber(1)
  void clearSatPerVbyte() => clearField(1);

  /// Fee amount, measured in sats.
  @$pb.TagNumber(2)
  $fixnum.Int64 get sats => $_getI64(1);
  @$pb.TagNumber(2)
  set sats($fixnum.Int64 v) { $_setInt64(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasSats() => $_has(1);
  @$pb.TagNumber(2)
  void clearSats() => clearField(2);
}

/// A previous unspent transaction output that must be included in the
/// transaction.
class SendTransactionRequest_RequiredUtxo extends $pb.GeneratedMessage {
  factory SendTransactionRequest_RequiredUtxo({
    $1.ReverseHex? txid,
    $core.int? vout,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (vout != null) {
      $result.vout = vout;
    }
    return $result;
  }
  SendTransactionRequest_RequiredUtxo._() : super();
  factory SendTransactionRequest_RequiredUtxo.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SendTransactionRequest_RequiredUtxo.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SendTransactionRequest.RequiredUtxo', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'vout', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SendTransactionRequest_RequiredUtxo clone() => SendTransactionRequest_RequiredUtxo()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SendTransactionRequest_RequiredUtxo copyWith(void Function(SendTransactionRequest_RequiredUtxo) updates) => super.copyWith((message) => updates(message as SendTransactionRequest_RequiredUtxo)) as SendTransactionRequest_RequiredUtxo;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SendTransactionRequest_RequiredUtxo create() => SendTransactionRequest_RequiredUtxo._();
  SendTransactionRequest_RequiredUtxo createEmptyInstance() => create();
  static $pb.PbList<SendTransactionRequest_RequiredUtxo> createRepeated() => $pb.PbList<SendTransactionRequest_RequiredUtxo>();
  @$core.pragma('dart2js:noInline')
  static SendTransactionRequest_RequiredUtxo getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SendTransactionRequest_RequiredUtxo>(create);
  static SendTransactionRequest_RequiredUtxo? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get vout => $_getIZ(1);
  @$pb.TagNumber(2)
  set vout($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasVout() => $_has(1);
  @$pb.TagNumber(2)
  void clearVout() => clearField(2);
}

class SendTransactionRequest extends $pb.GeneratedMessage {
  factory SendTransactionRequest({
    $core.Map<$core.String, $fixnum.Int64>? destinations,
    SendTransactionRequest_FeeRate? feeRate,
    $1.Hex? opReturnMessage,
    $core.Iterable<SendTransactionRequest_RequiredUtxo>? requiredUtxos,
    $core.String? drainWalletTo,
  }) {
    final $result = create();
    if (destinations != null) {
      $result.destinations.addAll(destinations);
    }
    if (feeRate != null) {
      $result.feeRate = feeRate;
    }
    if (opReturnMessage != null) {
      $result.opReturnMessage = opReturnMessage;
    }
    if (requiredUtxos != null) {
      $result.requiredUtxos.addAll(requiredUtxos);
    }
    if (drainWalletTo != null) {
      $result.drainWalletTo = drainWalletTo;
    }
    return $result;
  }
  SendTransactionRequest._() : super();
  factory SendTransactionRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SendTransactionRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SendTransactionRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..m<$core.String, $fixnum.Int64>(1, _omitFieldNames ? '' : 'destinations', entryClassName: 'SendTransactionRequest.DestinationsEntry', keyFieldType: $pb.PbFieldType.OS, valueFieldType: $pb.PbFieldType.OU6, packageName: const $pb.PackageName('cusf.mainchain.v1'))
    ..aOM<SendTransactionRequest_FeeRate>(2, _omitFieldNames ? '' : 'feeRate', subBuilder: SendTransactionRequest_FeeRate.create)
    ..aOM<$1.Hex>(3, _omitFieldNames ? '' : 'opReturnMessage', subBuilder: $1.Hex.create)
    ..pc<SendTransactionRequest_RequiredUtxo>(4, _omitFieldNames ? '' : 'requiredUtxos', $pb.PbFieldType.PM, subBuilder: SendTransactionRequest_RequiredUtxo.create)
    ..aOS(5, _omitFieldNames ? '' : 'drainWalletTo')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SendTransactionRequest clone() => SendTransactionRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SendTransactionRequest copyWith(void Function(SendTransactionRequest) updates) => super.copyWith((message) => updates(message as SendTransactionRequest)) as SendTransactionRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SendTransactionRequest create() => SendTransactionRequest._();
  SendTransactionRequest createEmptyInstance() => create();
  static $pb.PbList<SendTransactionRequest> createRepeated() => $pb.PbList<SendTransactionRequest>();
  @$core.pragma('dart2js:noInline')
  static SendTransactionRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SendTransactionRequest>(create);
  static SendTransactionRequest? _defaultInstance;

  /// Address -> satoshi amount
  @$pb.TagNumber(1)
  $core.Map<$core.String, $fixnum.Int64> get destinations => $_getMap(0);

  /// If not set, a reasonable rate is used by asking Core for an estimate.
  @$pb.TagNumber(2)
  SendTransactionRequest_FeeRate get feeRate => $_getN(1);
  @$pb.TagNumber(2)
  set feeRate(SendTransactionRequest_FeeRate v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasFeeRate() => $_has(1);
  @$pb.TagNumber(2)
  void clearFeeRate() => clearField(2);
  @$pb.TagNumber(2)
  SendTransactionRequest_FeeRate ensureFeeRate() => $_ensure(1);

  /// if set, the transaction will add a separate OP_RETURN output with this
  /// message.
  @$pb.TagNumber(3)
  $1.Hex get opReturnMessage => $_getN(2);
  @$pb.TagNumber(3)
  set opReturnMessage($1.Hex v) { setField(3, v); }
  @$pb.TagNumber(3)
  $core.bool hasOpReturnMessage() => $_has(2);
  @$pb.TagNumber(3)
  void clearOpReturnMessage() => clearField(3);
  @$pb.TagNumber(3)
  $1.Hex ensureOpReturnMessage() => $_ensure(2);

  /// UTXOs that must be included in the transaction. Incompatible with
  /// specifying a draining address.
  @$pb.TagNumber(4)
  $core.List<SendTransactionRequest_RequiredUtxo> get requiredUtxos => $_getList(3);

  /// If set, the transaction will send all UTXOs in the wallet to this address.
  /// Incompatible with specifying required UTXOs.
  @$pb.TagNumber(5)
  $core.String get drainWalletTo => $_getSZ(4);
  @$pb.TagNumber(5)
  set drainWalletTo($core.String v) { $_setString(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasDrainWalletTo() => $_has(4);
  @$pb.TagNumber(5)
  void clearDrainWalletTo() => clearField(5);
}

class SendTransactionResponse extends $pb.GeneratedMessage {
  factory SendTransactionResponse({
    $1.ReverseHex? txid,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    return $result;
  }
  SendTransactionResponse._() : super();
  factory SendTransactionResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SendTransactionResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SendTransactionResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SendTransactionResponse clone() => SendTransactionResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SendTransactionResponse copyWith(void Function(SendTransactionResponse) updates) => super.copyWith((message) => updates(message as SendTransactionResponse)) as SendTransactionResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SendTransactionResponse create() => SendTransactionResponse._();
  SendTransactionResponse createEmptyInstance() => create();
  static $pb.PbList<SendTransactionResponse> createRepeated() => $pb.PbList<SendTransactionResponse>();
  @$core.pragma('dart2js:noInline')
  static SendTransactionResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SendTransactionResponse>(create);
  static SendTransactionResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);
}

class UnlockWalletRequest extends $pb.GeneratedMessage {
  factory UnlockWalletRequest({
    $core.String? password,
  }) {
    final $result = create();
    if (password != null) {
      $result.password = password;
    }
    return $result;
  }
  UnlockWalletRequest._() : super();
  factory UnlockWalletRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory UnlockWalletRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'UnlockWalletRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'password')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  UnlockWalletRequest clone() => UnlockWalletRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  UnlockWalletRequest copyWith(void Function(UnlockWalletRequest) updates) => super.copyWith((message) => updates(message as UnlockWalletRequest)) as UnlockWalletRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static UnlockWalletRequest create() => UnlockWalletRequest._();
  UnlockWalletRequest createEmptyInstance() => create();
  static $pb.PbList<UnlockWalletRequest> createRepeated() => $pb.PbList<UnlockWalletRequest>();
  @$core.pragma('dart2js:noInline')
  static UnlockWalletRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<UnlockWalletRequest>(create);
  static UnlockWalletRequest? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get password => $_getSZ(0);
  @$pb.TagNumber(1)
  set password($core.String v) { $_setString(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasPassword() => $_has(0);
  @$pb.TagNumber(1)
  void clearPassword() => clearField(1);
}

class UnlockWalletResponse extends $pb.GeneratedMessage {
  factory UnlockWalletResponse() => create();
  UnlockWalletResponse._() : super();
  factory UnlockWalletResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory UnlockWalletResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'UnlockWalletResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  UnlockWalletResponse clone() => UnlockWalletResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  UnlockWalletResponse copyWith(void Function(UnlockWalletResponse) updates) => super.copyWith((message) => updates(message as UnlockWalletResponse)) as UnlockWalletResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static UnlockWalletResponse create() => UnlockWalletResponse._();
  UnlockWalletResponse createEmptyInstance() => create();
  static $pb.PbList<UnlockWalletResponse> createRepeated() => $pb.PbList<UnlockWalletResponse>();
  @$core.pragma('dart2js:noInline')
  static UnlockWalletResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<UnlockWalletResponse>(create);
  static UnlockWalletResponse? _defaultInstance;
}

class GetInfoRequest extends $pb.GeneratedMessage {
  factory GetInfoRequest() => create();
  GetInfoRequest._() : super();
  factory GetInfoRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetInfoRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetInfoRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetInfoRequest clone() => GetInfoRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetInfoRequest copyWith(void Function(GetInfoRequest) updates) => super.copyWith((message) => updates(message as GetInfoRequest)) as GetInfoRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetInfoRequest create() => GetInfoRequest._();
  GetInfoRequest createEmptyInstance() => create();
  static $pb.PbList<GetInfoRequest> createRepeated() => $pb.PbList<GetInfoRequest>();
  @$core.pragma('dart2js:noInline')
  static GetInfoRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetInfoRequest>(create);
  static GetInfoRequest? _defaultInstance;
}

class GetInfoResponse_Tip extends $pb.GeneratedMessage {
  factory GetInfoResponse_Tip({
    $core.int? height,
    $1.ReverseHex? hash,
  }) {
    final $result = create();
    if (height != null) {
      $result.height = height;
    }
    if (hash != null) {
      $result.hash = hash;
    }
    return $result;
  }
  GetInfoResponse_Tip._() : super();
  factory GetInfoResponse_Tip.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetInfoResponse_Tip.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetInfoResponse.Tip', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'height', $pb.PbFieldType.OU3)
    ..aOM<$1.ReverseHex>(2, _omitFieldNames ? '' : 'hash', subBuilder: $1.ReverseHex.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetInfoResponse_Tip clone() => GetInfoResponse_Tip()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetInfoResponse_Tip copyWith(void Function(GetInfoResponse_Tip) updates) => super.copyWith((message) => updates(message as GetInfoResponse_Tip)) as GetInfoResponse_Tip;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetInfoResponse_Tip create() => GetInfoResponse_Tip._();
  GetInfoResponse_Tip createEmptyInstance() => create();
  static $pb.PbList<GetInfoResponse_Tip> createRepeated() => $pb.PbList<GetInfoResponse_Tip>();
  @$core.pragma('dart2js:noInline')
  static GetInfoResponse_Tip getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetInfoResponse_Tip>(create);
  static GetInfoResponse_Tip? _defaultInstance;

  /// The height of the tip of the wallet.
  @$pb.TagNumber(1)
  $core.int get height => $_getIZ(0);
  @$pb.TagNumber(1)
  set height($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasHeight() => $_has(0);
  @$pb.TagNumber(1)
  void clearHeight() => clearField(1);

  /// The hash of the tip of the wallet.
  @$pb.TagNumber(2)
  $1.ReverseHex get hash => $_getN(1);
  @$pb.TagNumber(2)
  set hash($1.ReverseHex v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasHash() => $_has(1);
  @$pb.TagNumber(2)
  void clearHash() => clearField(2);
  @$pb.TagNumber(2)
  $1.ReverseHex ensureHash() => $_ensure(1);
}

class GetInfoResponse_SyncSource extends $pb.GeneratedMessage {
  factory GetInfoResponse_SyncSource({
    GetInfoResponse_SyncSource_Kind? kind,
    $core.String? endpoint,
    GetInfoResponse_SyncSource_State? state,
    $core.String? lastError,
    $6.Timestamp? lastSyncedAt,
  }) {
    final $result = create();
    if (kind != null) {
      $result.kind = kind;
    }
    if (endpoint != null) {
      $result.endpoint = endpoint;
    }
    if (state != null) {
      $result.state = state;
    }
    if (lastError != null) {
      $result.lastError = lastError;
    }
    if (lastSyncedAt != null) {
      $result.lastSyncedAt = lastSyncedAt;
    }
    return $result;
  }
  GetInfoResponse_SyncSource._() : super();
  factory GetInfoResponse_SyncSource.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetInfoResponse_SyncSource.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetInfoResponse.SyncSource', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..e<GetInfoResponse_SyncSource_Kind>(1, _omitFieldNames ? '' : 'kind', $pb.PbFieldType.OE, defaultOrMaker: GetInfoResponse_SyncSource_Kind.KIND_UNSPECIFIED, valueOf: GetInfoResponse_SyncSource_Kind.valueOf, enumValues: GetInfoResponse_SyncSource_Kind.values)
    ..aOS(2, _omitFieldNames ? '' : 'endpoint')
    ..e<GetInfoResponse_SyncSource_State>(3, _omitFieldNames ? '' : 'state', $pb.PbFieldType.OE, defaultOrMaker: GetInfoResponse_SyncSource_State.STATE_UNSPECIFIED, valueOf: GetInfoResponse_SyncSource_State.valueOf, enumValues: GetInfoResponse_SyncSource_State.values)
    ..aOS(4, _omitFieldNames ? '' : 'lastError')
    ..aOM<$6.Timestamp>(5, _omitFieldNames ? '' : 'lastSyncedAt', subBuilder: $6.Timestamp.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetInfoResponse_SyncSource clone() => GetInfoResponse_SyncSource()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetInfoResponse_SyncSource copyWith(void Function(GetInfoResponse_SyncSource) updates) => super.copyWith((message) => updates(message as GetInfoResponse_SyncSource)) as GetInfoResponse_SyncSource;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetInfoResponse_SyncSource create() => GetInfoResponse_SyncSource._();
  GetInfoResponse_SyncSource createEmptyInstance() => create();
  static $pb.PbList<GetInfoResponse_SyncSource> createRepeated() => $pb.PbList<GetInfoResponse_SyncSource>();
  @$core.pragma('dart2js:noInline')
  static GetInfoResponse_SyncSource getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetInfoResponse_SyncSource>(create);
  static GetInfoResponse_SyncSource? _defaultInstance;

  /// The kind of sync source.
  @$pb.TagNumber(1)
  GetInfoResponse_SyncSource_Kind get kind => $_getN(0);
  @$pb.TagNumber(1)
  set kind(GetInfoResponse_SyncSource_Kind v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasKind() => $_has(0);
  @$pb.TagNumber(1)
  void clearKind() => clearField(1);

  /// The sync backend endpoint: `host:port` for electrum, a URL (with any
  /// embedded credentials redacted) for esplora. Unset when the sync
  /// source is disabled.
  @$pb.TagNumber(2)
  $core.String get endpoint => $_getSZ(1);
  @$pb.TagNumber(2)
  set endpoint($core.String v) { $_setString(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasEndpoint() => $_has(1);
  @$pb.TagNumber(2)
  void clearEndpoint() => clearField(2);

  @$pb.TagNumber(3)
  GetInfoResponse_SyncSource_State get state => $_getN(2);
  @$pb.TagNumber(3)
  set state(GetInfoResponse_SyncSource_State v) { setField(3, v); }
  @$pb.TagNumber(3)
  $core.bool hasState() => $_has(2);
  @$pb.TagNumber(3)
  void clearState() => clearField(3);

  /// The most recent error from the sync backend: a failed connection
  /// attempt or a failed wallet sync. Unset if the backend is healthy.
  @$pb.TagNumber(4)
  $core.String get lastError => $_getSZ(3);
  @$pb.TagNumber(4)
  set lastError($core.String v) { $_setString(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasLastError() => $_has(3);
  @$pb.TagNumber(4)
  void clearLastError() => clearField(4);

  /// Time of the last successful wallet sync.
  @$pb.TagNumber(5)
  $6.Timestamp get lastSyncedAt => $_getN(4);
  @$pb.TagNumber(5)
  set lastSyncedAt($6.Timestamp v) { setField(5, v); }
  @$pb.TagNumber(5)
  $core.bool hasLastSyncedAt() => $_has(4);
  @$pb.TagNumber(5)
  void clearLastSyncedAt() => clearField(5);
  @$pb.TagNumber(5)
  $6.Timestamp ensureLastSyncedAt() => $_ensure(4);
}

class GetInfoResponse extends $pb.GeneratedMessage {
  factory GetInfoResponse({
    $core.String? network,
    $core.int? transactionCount,
    $core.int? unspentOutputCount,
    $core.Map<$core.String, $core.String>? descriptors,
    GetInfoResponse_Tip? tip,
    GetInfoResponse_SyncSource? syncSource,
  }) {
    final $result = create();
    if (network != null) {
      $result.network = network;
    }
    if (transactionCount != null) {
      $result.transactionCount = transactionCount;
    }
    if (unspentOutputCount != null) {
      $result.unspentOutputCount = unspentOutputCount;
    }
    if (descriptors != null) {
      $result.descriptors.addAll(descriptors);
    }
    if (tip != null) {
      $result.tip = tip;
    }
    if (syncSource != null) {
      $result.syncSource = syncSource;
    }
    return $result;
  }
  GetInfoResponse._() : super();
  factory GetInfoResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory GetInfoResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'GetInfoResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'network')
    ..a<$core.int>(2, _omitFieldNames ? '' : 'transactionCount', $pb.PbFieldType.OU3)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'unspentOutputCount', $pb.PbFieldType.OU3)
    ..m<$core.String, $core.String>(4, _omitFieldNames ? '' : 'descriptors', entryClassName: 'GetInfoResponse.DescriptorsEntry', keyFieldType: $pb.PbFieldType.OS, valueFieldType: $pb.PbFieldType.OS, packageName: const $pb.PackageName('cusf.mainchain.v1'))
    ..aOM<GetInfoResponse_Tip>(5, _omitFieldNames ? '' : 'tip', subBuilder: GetInfoResponse_Tip.create)
    ..aOM<GetInfoResponse_SyncSource>(6, _omitFieldNames ? '' : 'syncSource', subBuilder: GetInfoResponse_SyncSource.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  GetInfoResponse clone() => GetInfoResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  GetInfoResponse copyWith(void Function(GetInfoResponse) updates) => super.copyWith((message) => updates(message as GetInfoResponse)) as GetInfoResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static GetInfoResponse create() => GetInfoResponse._();
  GetInfoResponse createEmptyInstance() => create();
  static $pb.PbList<GetInfoResponse> createRepeated() => $pb.PbList<GetInfoResponse>();
  @$core.pragma('dart2js:noInline')
  static GetInfoResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<GetInfoResponse>(create);
  static GetInfoResponse? _defaultInstance;

  /// The network the wallet is on
  @$pb.TagNumber(1)
  $core.String get network => $_getSZ(0);
  @$pb.TagNumber(1)
  set network($core.String v) { $_setString(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasNetwork() => $_has(0);
  @$pb.TagNumber(1)
  void clearNetwork() => clearField(1);

  /// Total number of transactions in the wallet
  @$pb.TagNumber(2)
  $core.int get transactionCount => $_getIZ(1);
  @$pb.TagNumber(2)
  set transactionCount($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasTransactionCount() => $_has(1);
  @$pb.TagNumber(2)
  void clearTransactionCount() => clearField(2);

  /// Number of UTXOs in the wallet.
  @$pb.TagNumber(3)
  $core.int get unspentOutputCount => $_getIZ(2);
  @$pb.TagNumber(3)
  set unspentOutputCount($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasUnspentOutputCount() => $_has(2);
  @$pb.TagNumber(3)
  void clearUnspentOutputCount() => clearField(3);

  @$pb.TagNumber(4)
  $core.Map<$core.String, $core.String> get descriptors => $_getMap(3);

  /// The chain tip the wallet is synced to.
  @$pb.TagNumber(5)
  GetInfoResponse_Tip get tip => $_getN(4);
  @$pb.TagNumber(5)
  set tip(GetInfoResponse_Tip v) { setField(5, v); }
  @$pb.TagNumber(5)
  $core.bool hasTip() => $_has(4);
  @$pb.TagNumber(5)
  void clearTip() => clearField(5);
  @$pb.TagNumber(5)
  GetInfoResponse_Tip ensureTip() => $_ensure(4);

  /// The wallet's sync source and its status.
  @$pb.TagNumber(6)
  GetInfoResponse_SyncSource get syncSource => $_getN(5);
  @$pb.TagNumber(6)
  set syncSource(GetInfoResponse_SyncSource v) { setField(6, v); }
  @$pb.TagNumber(6)
  $core.bool hasSyncSource() => $_has(5);
  @$pb.TagNumber(6)
  void clearSyncSource() => clearField(6);
  @$pb.TagNumber(6)
  GetInfoResponse_SyncSource ensureSyncSource() => $_ensure(5);
}

class ListUnspentOutputsRequest extends $pb.GeneratedMessage {
  factory ListUnspentOutputsRequest() => create();
  ListUnspentOutputsRequest._() : super();
  factory ListUnspentOutputsRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ListUnspentOutputsRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ListUnspentOutputsRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ListUnspentOutputsRequest clone() => ListUnspentOutputsRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ListUnspentOutputsRequest copyWith(void Function(ListUnspentOutputsRequest) updates) => super.copyWith((message) => updates(message as ListUnspentOutputsRequest)) as ListUnspentOutputsRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListUnspentOutputsRequest create() => ListUnspentOutputsRequest._();
  ListUnspentOutputsRequest createEmptyInstance() => create();
  static $pb.PbList<ListUnspentOutputsRequest> createRepeated() => $pb.PbList<ListUnspentOutputsRequest>();
  @$core.pragma('dart2js:noInline')
  static ListUnspentOutputsRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ListUnspentOutputsRequest>(create);
  static ListUnspentOutputsRequest? _defaultInstance;
}

class ListUnspentOutputsResponse_Output extends $pb.GeneratedMessage {
  factory ListUnspentOutputsResponse_Output({
    $1.ReverseHex? txid,
    $core.int? vout,
    $fixnum.Int64? valueSats,
    $core.bool? isInternal,
    $core.bool? isConfirmed,
    $core.int? confirmedAtBlock,
    $6.Timestamp? confirmedAtTime,
    $1.ReverseHex? confirmedTransitively,
    $6.Timestamp? unconfirmedLastSeen,
    $0.StringValue? address,
  }) {
    final $result = create();
    if (txid != null) {
      $result.txid = txid;
    }
    if (vout != null) {
      $result.vout = vout;
    }
    if (valueSats != null) {
      $result.valueSats = valueSats;
    }
    if (isInternal != null) {
      $result.isInternal = isInternal;
    }
    if (isConfirmed != null) {
      $result.isConfirmed = isConfirmed;
    }
    if (confirmedAtBlock != null) {
      $result.confirmedAtBlock = confirmedAtBlock;
    }
    if (confirmedAtTime != null) {
      $result.confirmedAtTime = confirmedAtTime;
    }
    if (confirmedTransitively != null) {
      $result.confirmedTransitively = confirmedTransitively;
    }
    if (unconfirmedLastSeen != null) {
      $result.unconfirmedLastSeen = unconfirmedLastSeen;
    }
    if (address != null) {
      $result.address = address;
    }
    return $result;
  }
  ListUnspentOutputsResponse_Output._() : super();
  factory ListUnspentOutputsResponse_Output.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ListUnspentOutputsResponse_Output.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ListUnspentOutputsResponse.Output', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..aOM<$1.ReverseHex>(1, _omitFieldNames ? '' : 'txid', subBuilder: $1.ReverseHex.create)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'vout', $pb.PbFieldType.OU3)
    ..a<$fixnum.Int64>(3, _omitFieldNames ? '' : 'valueSats', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOB(4, _omitFieldNames ? '' : 'isInternal')
    ..aOB(5, _omitFieldNames ? '' : 'isConfirmed')
    ..a<$core.int>(6, _omitFieldNames ? '' : 'confirmedAtBlock', $pb.PbFieldType.OU3)
    ..aOM<$6.Timestamp>(7, _omitFieldNames ? '' : 'confirmedAtTime', subBuilder: $6.Timestamp.create)
    ..aOM<$1.ReverseHex>(8, _omitFieldNames ? '' : 'confirmedTransitively', subBuilder: $1.ReverseHex.create)
    ..aOM<$6.Timestamp>(9, _omitFieldNames ? '' : 'unconfirmedLastSeen', subBuilder: $6.Timestamp.create)
    ..aOM<$0.StringValue>(10, _omitFieldNames ? '' : 'address', subBuilder: $0.StringValue.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ListUnspentOutputsResponse_Output clone() => ListUnspentOutputsResponse_Output()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ListUnspentOutputsResponse_Output copyWith(void Function(ListUnspentOutputsResponse_Output) updates) => super.copyWith((message) => updates(message as ListUnspentOutputsResponse_Output)) as ListUnspentOutputsResponse_Output;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListUnspentOutputsResponse_Output create() => ListUnspentOutputsResponse_Output._();
  ListUnspentOutputsResponse_Output createEmptyInstance() => create();
  static $pb.PbList<ListUnspentOutputsResponse_Output> createRepeated() => $pb.PbList<ListUnspentOutputsResponse_Output>();
  @$core.pragma('dart2js:noInline')
  static ListUnspentOutputsResponse_Output getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ListUnspentOutputsResponse_Output>(create);
  static ListUnspentOutputsResponse_Output? _defaultInstance;

  @$pb.TagNumber(1)
  $1.ReverseHex get txid => $_getN(0);
  @$pb.TagNumber(1)
  set txid($1.ReverseHex v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasTxid() => $_has(0);
  @$pb.TagNumber(1)
  void clearTxid() => clearField(1);
  @$pb.TagNumber(1)
  $1.ReverseHex ensureTxid() => $_ensure(0);

  @$pb.TagNumber(2)
  $core.int get vout => $_getIZ(1);
  @$pb.TagNumber(2)
  set vout($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasVout() => $_has(1);
  @$pb.TagNumber(2)
  void clearVout() => clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get valueSats => $_getI64(2);
  @$pb.TagNumber(3)
  set valueSats($fixnum.Int64 v) { $_setInt64(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasValueSats() => $_has(2);
  @$pb.TagNumber(3)
  void clearValueSats() => clearField(3);

  /// An internal output is one that was created by the wallet itself
  /// as change output for a transaction.
  @$pb.TagNumber(4)
  $core.bool get isInternal => $_getBF(3);
  @$pb.TagNumber(4)
  set isInternal($core.bool v) { $_setBool(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasIsInternal() => $_has(3);
  @$pb.TagNumber(4)
  void clearIsInternal() => clearField(4);

  @$pb.TagNumber(5)
  $core.bool get isConfirmed => $_getBF(4);
  @$pb.TagNumber(5)
  set isConfirmed($core.bool v) { $_setBool(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasIsConfirmed() => $_has(4);
  @$pb.TagNumber(5)
  void clearIsConfirmed() => clearField(5);

  @$pb.TagNumber(6)
  $core.int get confirmedAtBlock => $_getIZ(5);
  @$pb.TagNumber(6)
  set confirmedAtBlock($core.int v) { $_setUnsignedInt32(5, v); }
  @$pb.TagNumber(6)
  $core.bool hasConfirmedAtBlock() => $_has(5);
  @$pb.TagNumber(6)
  void clearConfirmedAtBlock() => clearField(6);

  @$pb.TagNumber(7)
  $6.Timestamp get confirmedAtTime => $_getN(6);
  @$pb.TagNumber(7)
  set confirmedAtTime($6.Timestamp v) { setField(7, v); }
  @$pb.TagNumber(7)
  $core.bool hasConfirmedAtTime() => $_has(6);
  @$pb.TagNumber(7)
  void clearConfirmedAtTime() => clearField(7);
  @$pb.TagNumber(7)
  $6.Timestamp ensureConfirmedAtTime() => $_ensure(6);

  @$pb.TagNumber(8)
  $1.ReverseHex get confirmedTransitively => $_getN(7);
  @$pb.TagNumber(8)
  set confirmedTransitively($1.ReverseHex v) { setField(8, v); }
  @$pb.TagNumber(8)
  $core.bool hasConfirmedTransitively() => $_has(7);
  @$pb.TagNumber(8)
  void clearConfirmedTransitively() => clearField(8);
  @$pb.TagNumber(8)
  $1.ReverseHex ensureConfirmedTransitively() => $_ensure(7);

  @$pb.TagNumber(9)
  $6.Timestamp get unconfirmedLastSeen => $_getN(8);
  @$pb.TagNumber(9)
  set unconfirmedLastSeen($6.Timestamp v) { setField(9, v); }
  @$pb.TagNumber(9)
  $core.bool hasUnconfirmedLastSeen() => $_has(8);
  @$pb.TagNumber(9)
  void clearUnconfirmedLastSeen() => clearField(9);
  @$pb.TagNumber(9)
  $6.Timestamp ensureUnconfirmedLastSeen() => $_ensure(8);

  /// The address corresponding to this output. Empty if we're unable
  /// to represent it as an address.
  @$pb.TagNumber(10)
  $0.StringValue get address => $_getN(9);
  @$pb.TagNumber(10)
  set address($0.StringValue v) { setField(10, v); }
  @$pb.TagNumber(10)
  $core.bool hasAddress() => $_has(9);
  @$pb.TagNumber(10)
  void clearAddress() => clearField(10);
  @$pb.TagNumber(10)
  $0.StringValue ensureAddress() => $_ensure(9);
}

class ListUnspentOutputsResponse extends $pb.GeneratedMessage {
  factory ListUnspentOutputsResponse({
    $core.Iterable<ListUnspentOutputsResponse_Output>? outputs,
  }) {
    final $result = create();
    if (outputs != null) {
      $result.outputs.addAll(outputs);
    }
    return $result;
  }
  ListUnspentOutputsResponse._() : super();
  factory ListUnspentOutputsResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ListUnspentOutputsResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ListUnspentOutputsResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'cusf.mainchain.v1'), createEmptyInstance: create)
    ..pc<ListUnspentOutputsResponse_Output>(1, _omitFieldNames ? '' : 'outputs', $pb.PbFieldType.PM, subBuilder: ListUnspentOutputsResponse_Output.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ListUnspentOutputsResponse clone() => ListUnspentOutputsResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ListUnspentOutputsResponse copyWith(void Function(ListUnspentOutputsResponse) updates) => super.copyWith((message) => updates(message as ListUnspentOutputsResponse)) as ListUnspentOutputsResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ListUnspentOutputsResponse create() => ListUnspentOutputsResponse._();
  ListUnspentOutputsResponse createEmptyInstance() => create();
  static $pb.PbList<ListUnspentOutputsResponse> createRepeated() => $pb.PbList<ListUnspentOutputsResponse>();
  @$core.pragma('dart2js:noInline')
  static ListUnspentOutputsResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ListUnspentOutputsResponse>(create);
  static ListUnspentOutputsResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<ListUnspentOutputsResponse_Output> get outputs => $_getList(0);
}

class WalletServiceApi {
  $pb.RpcClient _client;
  WalletServiceApi(this._client);

  $async.Future<CreateNewAddressResponse> createNewAddress($pb.ClientContext? ctx, CreateNewAddressRequest request) =>
    _client.invoke<CreateNewAddressResponse>(ctx, 'WalletService', 'CreateNewAddress', request, CreateNewAddressResponse())
  ;
  $async.Future<CreateWalletResponse> createWallet($pb.ClientContext? ctx, CreateWalletRequest request) =>
    _client.invoke<CreateWalletResponse>(ctx, 'WalletService', 'CreateWallet', request, CreateWalletResponse())
  ;
  $async.Future<FullScanResponse> fullScan($pb.ClientContext? ctx, FullScanRequest request) =>
    _client.invoke<FullScanResponse>(ctx, 'WalletService', 'FullScan', request, FullScanResponse())
  ;
  $async.Future<GetBalanceResponse> getBalance($pb.ClientContext? ctx, GetBalanceRequest request) =>
    _client.invoke<GetBalanceResponse>(ctx, 'WalletService', 'GetBalance', request, GetBalanceResponse())
  ;
  $async.Future<ListTransactionsResponse> listTransactions($pb.ClientContext? ctx, ListTransactionsRequest request) =>
    _client.invoke<ListTransactionsResponse>(ctx, 'WalletService', 'ListTransactions', request, ListTransactionsResponse())
  ;
  $async.Future<ListUnspentOutputsResponse> listUnspentOutputs($pb.ClientContext? ctx, ListUnspentOutputsRequest request) =>
    _client.invoke<ListUnspentOutputsResponse>(ctx, 'WalletService', 'ListUnspentOutputs', request, ListUnspentOutputsResponse())
  ;
  $async.Future<GetInfoResponse> getInfo($pb.ClientContext? ctx, GetInfoRequest request) =>
    _client.invoke<GetInfoResponse>(ctx, 'WalletService', 'GetInfo', request, GetInfoResponse())
  ;
  $async.Future<SendTransactionResponse> sendTransaction($pb.ClientContext? ctx, SendTransactionRequest request) =>
    _client.invoke<SendTransactionResponse>(ctx, 'WalletService', 'SendTransaction', request, SendTransactionResponse())
  ;
  $async.Future<UnlockWalletResponse> unlockWallet($pb.ClientContext? ctx, UnlockWalletRequest request) =>
    _client.invoke<UnlockWalletResponse>(ctx, 'WalletService', 'UnlockWallet', request, UnlockWalletResponse())
  ;
}


const _omitFieldNames = $core.bool.fromEnvironment('protobuf.omit_field_names');
const _omitMessageNames = $core.bool.fromEnvironment('protobuf.omit_message_names');
