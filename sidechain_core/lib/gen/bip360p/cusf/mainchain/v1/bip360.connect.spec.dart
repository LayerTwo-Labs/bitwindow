//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/bip360.proto
//

import "package:connectrpc/connect.dart" as connect;
import "bip360.pb.dart" as cusfmainchainv1bip360;

abstract final class Bip360Service {
  /// Fully-qualified name of the Bip360Service service.
  static const name = 'cusf.mainchain.v1.Bip360Service';

  /// Install the root every P2QH key and vault Key #1 derives from. Idempotent
  /// for the same root. A root this data dir has not seen before starts a
  /// recovery scan of the derived keys against every P2QH output the validator
  /// has seen; `GetP2qhStatus` reports its progress. A different root switches
  /// to that root's own key and vault stores.
  static const setP2qhRoot = connect.Spec(
    '/$name/SetP2qhRoot',
    connect.StreamType.unary,
    cusfmainchainv1bip360.SetP2qhRootRequest.new,
    cusfmainchainv1bip360.SetP2qhRootResponse.new,
  );

  /// Walk the derived keys from index 0 again, past `gap` unused indices.
  static const rescanP2qh = connect.Spec(
    '/$name/RescanP2qh',
    connect.StreamType.unary,
    cusfmainchainv1bip360.RescanP2qhRequest.new,
    cusfmainchainv1bip360.RescanP2qhResponse.new,
  );

  static const getP2qhStatus = connect.Spec(
    '/$name/GetP2qhStatus',
    connect.StreamType.unary,
    cusfmainchainv1bip360.GetP2qhStatusRequest.new,
    cusfmainchainv1bip360.GetP2qhStatusResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  /// Create a new P2QH address for one of the supported spend schemes. The key
  /// is the next derived index for that scheme; funds paid to the returned
  /// address can later be spent via `SpendP2qh`.
  static const createP2qhAddress = connect.Spec(
    '/$name/CreateP2qhAddress',
    connect.StreamType.unary,
    cusfmainchainv1bip360.CreateP2qhAddressRequest.new,
    cusfmainchainv1bip360.CreateP2qhAddressResponse.new,
  );

  /// List the confirmed P2QH outputs the enforcer knows about, each flagged with
  /// whether the installed root holds the key to spend it.
  static const listP2qhOutputs = connect.Spec(
    '/$name/ListP2qhOutputs',
    connect.StreamType.unary,
    cusfmainchainv1bip360.ListP2qhOutputsRequest.new,
    cusfmainchainv1bip360.ListP2qhOutputsResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  /// Spend a confirmed P2QH output the root controls. The nonstandard spend is
  /// injected into the enforcer's own block template and mined via submitblock
  /// (stock Core will not relay it).
  static const spendP2qh = connect.Spec(
    '/$name/SpendP2qh',
    connect.StreamType.unary,
    cusfmainchainv1bip360.SpendP2qhRequest.new,
    cusfmainchainv1bip360.SpendP2qhResponse.new,
  );

  /// BIP 345 (OP_VAULT) lifecycle. One vault: coins paid to the vault address
  /// leave only through a delayed, cancellable withdrawal (Key #1, derived from
  /// the root) or an immediate sweep to the recovery key (Key #2).
  static const getVaultInfo = connect.Spec(
    '/$name/GetVaultInfo',
    connect.StreamType.unary,
    cusfmainchainv1bip360.GetVaultInfoRequest.new,
    cusfmainchainv1bip360.GetVaultInfoResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  /// Set the recovery key and spend delay. New parameters mint a new vault
  /// address (coins already vaulted keep their old parameters); the same
  /// parameters reuse the existing vault. Either way the node's UTXO set is
  /// scanned for outputs already paying the vault address, so restoring the
  /// root and calling this with the original parameters brings the vaulted
  /// coins back.
  static const configureVault = connect.Spec(
    '/$name/ConfigureVault',
    connect.StreamType.unary,
    cusfmainchainv1bip360.ConfigureVaultRequest.new,
    cusfmainchainv1bip360.ConfigureVaultResponse.new,
  );

  /// Start a withdrawal: moves a vaulted output into a trigger output that can
  /// be completed after the spend delay, or cancelled with the recovery key.
  static const triggerUnvault = connect.Spec(
    '/$name/TriggerUnvault',
    connect.StreamType.unary,
    cusfmainchainv1bip360.TriggerUnvaultRequest.new,
    cusfmainchainv1bip360.TriggerUnvaultResponse.new,
  );

  /// Finish a matured withdrawal to the destination fixed at trigger time.
  static const completeUnvault = connect.Spec(
    '/$name/CompleteUnvault',
    connect.StreamType.unary,
    cusfmainchainv1bip360.CompleteUnvaultRequest.new,
    cusfmainchainv1bip360.CompleteUnvaultResponse.new,
  );

  /// Sweep a vaulted or unvaulting output to the recovery address immediately.
  static const recoverVault = connect.Spec(
    '/$name/RecoverVault',
    connect.StreamType.unary,
    cusfmainchainv1bip360.RecoverVaultRequest.new,
    cusfmainchainv1bip360.RecoverVaultResponse.new,
  );
}
