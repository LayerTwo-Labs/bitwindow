//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/bip360.proto
//

import "package:connectrpc/connect.dart" as connect;
import "bip360.pb.dart" as cusfmainchainv1bip360;
import "bip360.connect.spec.dart" as specs;

extension type Bip360ServiceClient (connect.Transport _transport) {
  /// Install the root every P2QH key and vault Key #1 derives from. Idempotent
  /// for the same root. A root this data dir has not seen before starts a
  /// recovery scan of the derived keys against every P2QH output the validator
  /// has seen; `GetP2qhStatus` reports its progress. A different root switches
  /// to that root's own key and vault stores.
  Future<cusfmainchainv1bip360.SetP2qhRootResponse> setP2qhRoot(
    cusfmainchainv1bip360.SetP2qhRootRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.setP2qhRoot,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Walk the derived keys from index 0 again, past `gap` unused indices.
  Future<cusfmainchainv1bip360.RescanP2qhResponse> rescanP2qh(
    cusfmainchainv1bip360.RescanP2qhRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.rescanP2qh,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  Future<cusfmainchainv1bip360.GetP2qhStatusResponse> getP2qhStatus(
    cusfmainchainv1bip360.GetP2qhStatusRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.getP2qhStatus,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Create a new P2QH address for one of the supported spend schemes. The key
  /// is the next derived index for that scheme; funds paid to the returned
  /// address can later be spent via `SpendP2qh`.
  Future<cusfmainchainv1bip360.CreateP2qhAddressResponse> createP2qhAddress(
    cusfmainchainv1bip360.CreateP2qhAddressRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.createP2qhAddress,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// List the confirmed P2QH outputs the enforcer knows about, each flagged with
  /// whether the installed root holds the key to spend it.
  Future<cusfmainchainv1bip360.ListP2qhOutputsResponse> listP2qhOutputs(
    cusfmainchainv1bip360.ListP2qhOutputsRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.listP2qhOutputs,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Spend a confirmed P2QH output the root controls. The nonstandard spend is
  /// injected into the enforcer's own block template and mined via submitblock
  /// (stock Core will not relay it).
  Future<cusfmainchainv1bip360.SpendP2qhResponse> spendP2qh(
    cusfmainchainv1bip360.SpendP2qhRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.spendP2qh,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// BIP 345 (OP_VAULT) lifecycle. One vault: coins paid to the vault address
  /// leave only through a delayed, cancellable withdrawal (Key #1, derived from
  /// the root) or an immediate sweep to the recovery key (Key #2).
  Future<cusfmainchainv1bip360.GetVaultInfoResponse> getVaultInfo(
    cusfmainchainv1bip360.GetVaultInfoRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.getVaultInfo,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Set the recovery key and spend delay. New parameters mint a new vault
  /// address (coins already vaulted keep their old parameters); the same
  /// parameters reuse the existing vault. Either way the node's UTXO set is
  /// scanned for outputs already paying the vault address, so restoring the
  /// root and calling this with the original parameters brings the vaulted
  /// coins back.
  Future<cusfmainchainv1bip360.ConfigureVaultResponse> configureVault(
    cusfmainchainv1bip360.ConfigureVaultRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.configureVault,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Start a withdrawal: moves a vaulted output into a trigger output that can
  /// be completed after the spend delay, or cancelled with the recovery key.
  Future<cusfmainchainv1bip360.TriggerUnvaultResponse> triggerUnvault(
    cusfmainchainv1bip360.TriggerUnvaultRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.triggerUnvault,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Finish a matured withdrawal to the destination fixed at trigger time.
  Future<cusfmainchainv1bip360.CompleteUnvaultResponse> completeUnvault(
    cusfmainchainv1bip360.CompleteUnvaultRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.completeUnvault,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Sweep a vaulted or unvaulting output to the recovery address immediately.
  Future<cusfmainchainv1bip360.RecoverVaultResponse> recoverVault(
    cusfmainchainv1bip360.RecoverVaultRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.Bip360Service.recoverVault,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }
}
