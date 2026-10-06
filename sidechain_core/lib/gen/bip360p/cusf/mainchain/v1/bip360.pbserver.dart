//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/bip360.proto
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

import 'bip360.pb.dart' as $3;
import 'bip360.pbjson.dart';

export 'bip360.pb.dart';

abstract class Bip360ServiceBase extends $pb.GeneratedService {
  $async.Future<$3.SetP2qhRootResponse> setP2qhRoot($pb.ServerContext ctx, $3.SetP2qhRootRequest request);
  $async.Future<$3.RescanP2qhResponse> rescanP2qh($pb.ServerContext ctx, $3.RescanP2qhRequest request);
  $async.Future<$3.GetP2qhStatusResponse> getP2qhStatus($pb.ServerContext ctx, $3.GetP2qhStatusRequest request);
  $async.Future<$3.CreateP2qhAddressResponse> createP2qhAddress($pb.ServerContext ctx, $3.CreateP2qhAddressRequest request);
  $async.Future<$3.ListP2qhOutputsResponse> listP2qhOutputs($pb.ServerContext ctx, $3.ListP2qhOutputsRequest request);
  $async.Future<$3.SpendP2qhResponse> spendP2qh($pb.ServerContext ctx, $3.SpendP2qhRequest request);
  $async.Future<$3.GetVaultInfoResponse> getVaultInfo($pb.ServerContext ctx, $3.GetVaultInfoRequest request);
  $async.Future<$3.ConfigureVaultResponse> configureVault($pb.ServerContext ctx, $3.ConfigureVaultRequest request);
  $async.Future<$3.TriggerUnvaultResponse> triggerUnvault($pb.ServerContext ctx, $3.TriggerUnvaultRequest request);
  $async.Future<$3.CompleteUnvaultResponse> completeUnvault($pb.ServerContext ctx, $3.CompleteUnvaultRequest request);
  $async.Future<$3.RecoverVaultResponse> recoverVault($pb.ServerContext ctx, $3.RecoverVaultRequest request);

  $pb.GeneratedMessage createRequest($core.String methodName) {
    switch (methodName) {
      case 'SetP2qhRoot': return $3.SetP2qhRootRequest();
      case 'RescanP2qh': return $3.RescanP2qhRequest();
      case 'GetP2qhStatus': return $3.GetP2qhStatusRequest();
      case 'CreateP2qhAddress': return $3.CreateP2qhAddressRequest();
      case 'ListP2qhOutputs': return $3.ListP2qhOutputsRequest();
      case 'SpendP2qh': return $3.SpendP2qhRequest();
      case 'GetVaultInfo': return $3.GetVaultInfoRequest();
      case 'ConfigureVault': return $3.ConfigureVaultRequest();
      case 'TriggerUnvault': return $3.TriggerUnvaultRequest();
      case 'CompleteUnvault': return $3.CompleteUnvaultRequest();
      case 'RecoverVault': return $3.RecoverVaultRequest();
      default: throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $async.Future<$pb.GeneratedMessage> handleCall($pb.ServerContext ctx, $core.String methodName, $pb.GeneratedMessage request) {
    switch (methodName) {
      case 'SetP2qhRoot': return this.setP2qhRoot(ctx, request as $3.SetP2qhRootRequest);
      case 'RescanP2qh': return this.rescanP2qh(ctx, request as $3.RescanP2qhRequest);
      case 'GetP2qhStatus': return this.getP2qhStatus(ctx, request as $3.GetP2qhStatusRequest);
      case 'CreateP2qhAddress': return this.createP2qhAddress(ctx, request as $3.CreateP2qhAddressRequest);
      case 'ListP2qhOutputs': return this.listP2qhOutputs(ctx, request as $3.ListP2qhOutputsRequest);
      case 'SpendP2qh': return this.spendP2qh(ctx, request as $3.SpendP2qhRequest);
      case 'GetVaultInfo': return this.getVaultInfo(ctx, request as $3.GetVaultInfoRequest);
      case 'ConfigureVault': return this.configureVault(ctx, request as $3.ConfigureVaultRequest);
      case 'TriggerUnvault': return this.triggerUnvault(ctx, request as $3.TriggerUnvaultRequest);
      case 'CompleteUnvault': return this.completeUnvault(ctx, request as $3.CompleteUnvaultRequest);
      case 'RecoverVault': return this.recoverVault(ctx, request as $3.RecoverVaultRequest);
      default: throw $core.ArgumentError('Unknown method: $methodName');
    }
  }

  $core.Map<$core.String, $core.dynamic> get $json => Bip360ServiceBase$json;
  $core.Map<$core.String, $core.Map<$core.String, $core.dynamic>> get $messageJson => Bip360ServiceBase$messageJson;
}

