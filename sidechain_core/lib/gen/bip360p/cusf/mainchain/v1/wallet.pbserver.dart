//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/wallet.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:async' as $async;
import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

import 'wallet.pb.dart' as $7;
import 'wallet.pbjson.dart';

export 'wallet.pb.dart';

abstract class WalletServiceBase extends $pb.GeneratedService {
  $async.Future<$7.CreateNewAddressResponse> createNewAddress($pb.ServerContext ctx, $7.CreateNewAddressRequest request);
  $async.Future<$7.CreateWalletResponse> createWallet($pb.ServerContext ctx, $7.CreateWalletRequest request);
  $async.Future<$7.FullScanResponse> fullScan($pb.ServerContext ctx, $7.FullScanRequest request);
  $async.Future<$7.GetBalanceResponse> getBalance($pb.ServerContext ctx, $7.GetBalanceRequest request);
  $async.Future<$7.ListTransactionsResponse> listTransactions($pb.ServerContext ctx, $7.ListTransactionsRequest request);
  $async.Future<$7.ListUnspentOutputsResponse> listUnspentOutputs($pb.ServerContext ctx, $7.ListUnspentOutputsRequest request);
  $async.Future<$7.GetInfoResponse> getInfo($pb.ServerContext ctx, $7.GetInfoRequest request);
  $async.Future<$7.SendTransactionResponse> sendTransaction($pb.ServerContext ctx, $7.SendTransactionRequest request);
  $async.Future<$7.UnlockWalletResponse> unlockWallet($pb.ServerContext ctx, $7.UnlockWalletRequest request);

  $pb.GeneratedMessage createRequest($core.String methodName) {
    switch (methodName) {
      case 'CreateNewAddress': return $7.CreateNewAddressRequest();
      case 'CreateWallet': return $7.CreateWalletRequest();
      case 'FullScan': return $7.FullScanRequest();
      case 'GetBalance': return $7.GetBalanceRequest();
      case 'ListTransactions': return $7.ListTransactionsRequest();
      case 'ListUnspentOutputs': return $7.ListUnspentOutputsRequest();
      case 'GetInfo': return $7.GetInfoRequest();
      case 'SendTransaction': return $7.SendTransactionRequest();
      case 'UnlockWallet': return $7.UnlockWalletRequest();
      default: throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $async.Future<$pb.GeneratedMessage> handleCall($pb.ServerContext ctx, $core.String methodName, $pb.GeneratedMessage request) {
    switch (methodName) {
      case 'CreateNewAddress': return this.createNewAddress(ctx, request as $7.CreateNewAddressRequest);
      case 'CreateWallet': return this.createWallet(ctx, request as $7.CreateWalletRequest);
      case 'FullScan': return this.fullScan(ctx, request as $7.FullScanRequest);
      case 'GetBalance': return this.getBalance(ctx, request as $7.GetBalanceRequest);
      case 'ListTransactions': return this.listTransactions(ctx, request as $7.ListTransactionsRequest);
      case 'ListUnspentOutputs': return this.listUnspentOutputs(ctx, request as $7.ListUnspentOutputsRequest);
      case 'GetInfo': return this.getInfo(ctx, request as $7.GetInfoRequest);
      case 'SendTransaction': return this.sendTransaction(ctx, request as $7.SendTransactionRequest);
      case 'UnlockWallet': return this.unlockWallet(ctx, request as $7.UnlockWalletRequest);
      default: throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $core.Map<$core.String, $core.dynamic> get $json => WalletServiceBase$json;
  $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> get $messageJson => WalletServiceBase$messageJson;
}

