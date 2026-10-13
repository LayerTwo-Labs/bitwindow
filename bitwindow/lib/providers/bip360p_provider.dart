import 'dart:async';

import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/env.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/bip360.pb.dart' as b360;
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/validator.pb.dart' as b360v;
import 'package:sidechain_core/gen/bip360p/cusf/common/v1/common.pb.dart' as b360c;
import 'package:sidechain_core/gen/bip360p/google/protobuf/wrappers.pb.dart' as wkt;
import 'package:sidechain_core/gen/bip360p/google/protobuf/wrappers.pb.dart' as wkts;

/// Fee of a sweep or deposit sent from the BitWindow wallet, and of the final
/// vault withdrawal.
const int bip360FeeSats = 1000;

/// Two weeks of blocks.
const int defaultSpendDelayBlocks = 2016;

/// The BIP360+ enforcer's P2QH outputs and vault. Coins come from the
/// BitWindow wallet: the enforcer holds only P2QH and vault keys.
class Bip360pProvider extends ChangeNotifier implements NetworkScoped {
  Logger get log => GetIt.I.get<Logger>();
  Bip360pEnforcerRPC get rpc => GetIt.I.get<Bip360pEnforcerRPC>();
  OrchestratorRPC get _orchestrator => GetIt.I.get<OrchestratorRPC>();
  WalletReaderProvider get _walletReader => GetIt.I.get<WalletReaderProvider>();
  TransactionProvider get _transactions => GetIt.I.get<TransactionProvider>();
  SyncProvider get _sync => GetIt.I.get<SyncProvider>();

  /// The validator is still syncing headers and answers nothing else yet.
  bool headerSync = false;

  /// Whether drivechaind runs the enforcer with the L1 stack.
  bool enabled = false;

  /// False in light mode or when no enforcer is configured.
  bool available = false;
  bool settingBusy = false;

  b360.GetVaultInfoResponse? vault;
  String? error;

  /// The enforcer's view of the wallet's post-quantum keys.
  wmpb.GetP2qhStatusResponse? status;

  /// Default Key #2, delay menu and the vault recorded for the wallet.
  wmpb.GetVaultDefaultsResponse? vaultDefaults;

  bool get recovering => status?.recovering ?? false;
  int get recoveredOutputs => status?.recoveredOutputs ?? 0;
  int get pendingSpends => status?.pendingSpends ?? 0;

  /// The quantum-resistant address the Receive tab currently shows.
  b360.CreateP2qhAddressResponse? receiveAddress;

  Timer? _timer;
  Future<void>? _inflight;

  Bip360pProvider() {
    rpc.addListener(fetch);
    fetch();
    fetchConfig();
    if (!Environment.isInTest) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) {
        fetch();
        // drivechaind may not have answered when this was constructed.
        if (!available) {
          fetchConfig();
        }
      });
    }
  }

  /// Enforcer height against bitcoind's, from drivechaind's sync status.
  SyncInfo? get syncInfo => _sync.bip360pSyncInfo;

  bool get synced => syncInfo?.isSynced ?? false;

  Future<void> fetchConfig() async {
    try {
      final cfg = await _orchestrator.getBip360pConfig();
      enabled = cfg.enabled;
      available = cfg.available;
    } catch (e) {
      log.w('bip360p config: $e');
    }
    notifyListeners();
  }

  /// Turn the enforcer on or off; drivechaind starts or stops it to match.
  Future<void> setEnabled(bool value) async {
    settingBusy = true;
    notifyListeners();
    try {
      await _orchestrator.setBip360pConfig(value);
      await fetchConfig();
    } finally {
      settingBusy = false;
      notifyListeners();
    }
  }

  @override
  Future<void> onNetworkChanged() async {
    headerSync = false;
    vault = null;
    status = null;
    vaultDefaults = null;
    error = null;
    notifyListeners();
    await fetchConfig();
  }

  /// Refresh from the enforcer; a call made while one runs joins it.
  Future<void> fetch() {
    if (!rpc.connected) {
      return Future.value();
    }
    return _inflight ??= _fetch().whenComplete(() => _inflight = null);
  }

  Future<void> _fetch() async {
    try {
      try {
        await rpc.validator.getChainTip(b360v.GetChainTipRequest());
        headerSync = false;
      } catch (e) {
        if (!e.toString().toLowerCase().contains('not synced')) {
          rethrow;
        }
        // Nothing else answers until the validator catches up.
        headerSync = true;
        error = null;
        return;
      }
      vault = await rpc.bip360.getVaultInfo(b360.GetVaultInfoRequest());
      status = await _orchestrator.wallet.getP2qhStatus();
      error = null;
    } catch (e) {
      error = e.toString();
    } finally {
      notifyListeners();
    }
    await fetchVaultDefaults();
  }

  Future<void> fetchVaultDefaults() async {
    try {
      vaultDefaults = await _orchestrator.wallet.getVaultDefaults();
    } catch (e) {
      log.d('vault defaults: $e');
      vaultDefaults = null;
    }
    notifyListeners();
  }

  /// Walk the derived keys again for coins the enforcer missed.
  Future<int> rescan() async {
    final res = await rpc.bip360.rescanP2qh(b360.RescanP2qhRequest());
    await _transactions.fetch();
    await fetch();
    return res.recoveredOutputs;
  }

  String get _walletId {
    final id = _walletReader.activeWalletId;
    if (id == null) {
      throw Exception('no active BitWindow wallet');
    }
    return id;
  }

  /// Pay [amountSats] from the BitWindow wallet to [address].
  Future<String> _send(String address, Int64 amountSats, {List<UnspentOutput> requiredInputs = const []}) async {
    final res = await _orchestrator.wallet.sendTransaction(
      walletId: _walletId,
      destinations: {address: amountSats.toInt()},
      fixedFeeSats: bip360FeeSats,
      requiredInputs: requiredInputs,
    );
    return res.txid;
  }

  /// Move one BitWindow wallet UTXO into a fresh P2QH output of [scheme].
  Future<String> sweep(UnspentOutput utxo, b360.P2qhScheme scheme) async {
    final amount = utxo.valueSats - Int64(bip360FeeSats);
    if (amount <= Int64.ZERO) {
      throw Exception('UTXO is too small to sweep');
    }
    final address = await rpc.bip360.createP2qhAddress(b360.CreateP2qhAddressRequest(scheme: scheme));
    final txid = await _send(address.address, amount, requiredInputs: [utxo]);
    await _transactions.fetch();
    await fetch();
    return txid;
  }

  /// Mint the next derived P2QH address of [scheme] for the Receive tab.
  Future<void> newReceiveAddress(b360.P2qhScheme scheme) async {
    if (!rpc.connected) {
      throw Exception('start the BIP360+ enforcer on the CUSF II tab to receive to a quantum-resistant address');
    }
    receiveAddress = await rpc.bip360.createP2qhAddress(b360.CreateP2qhAddressRequest(scheme: scheme));
    notifyListeners();
  }

  /// Spend the P2QH output `txid:vout` to [destination].
  Future<String> spendP2qh(String txid, int vout, String destination, Int64 amountSats) async {
    final res = await rpc.bip360.spendP2qh(
      b360.SpendP2qhRequest(
        txid: b360c.ReverseHex(hex: wkts.StringValue(value: txid)),
        vout: vout,
        destination: destination,
        amountSats: amountSats,
      ),
    );
    await _transactions.fetch();
    return res.txid.hex.value;
  }

  /// Configure the vault in the enforcer and record it in the wallet file.
  Future<void> configureVault(String recoveryKey, int spendDelayBlocks) async {
    await rpc.bip360.configureVault(
      b360.ConfigureVaultRequest(recoveryKey: recoveryKey, spendDelayBlocks: spendDelayBlocks),
    );
    await _orchestrator.wallet.setVaultConfig(recoveryKey, spendDelayBlocks);
    await fetch();
  }

  /// Pay [amountSats] from the BitWindow wallet into the vault.
  Future<String> deposit(Int64 amountSats) async {
    final address = vault?.config.vaultAddress;
    if (address == null || address.isEmpty) {
      throw Exception('configure the vault first');
    }
    final txid = await _send(address, amountSats);
    await _transactions.fetch();
    return txid;
  }

  Future<String> triggerUnvault(b360.VaultOutput output, String destination, Int64 amountSats) async {
    final res = await rpc.bip360.triggerUnvault(
      b360.TriggerUnvaultRequest(
        txid: output.txid,
        vout: output.vout,
        destination: destination,
        amountSats: amountSats,
        withdrawalFeeSats: wkt.UInt64Value(value: Int64(bip360FeeSats)),
      ),
    );
    await fetch();
    return res.txid.hex.value;
  }

  Future<String> completeUnvault(b360.VaultOutput output) async {
    final res = await rpc.bip360.completeUnvault(b360.CompleteUnvaultRequest(txid: output.txid, vout: output.vout));
    await fetch();
    return res.txid.hex.value;
  }

  Future<String> recover(b360.VaultOutput output) async {
    final res = await rpc.bip360.recoverVault(b360.RecoverVaultRequest(txid: output.txid, vout: output.vout));
    await fetch();
    return res.txid.hex.value;
  }

  @override
  void dispose() {
    _timer?.cancel();
    rpc.removeListener(fetch);
    super.dispose();
  }
}
