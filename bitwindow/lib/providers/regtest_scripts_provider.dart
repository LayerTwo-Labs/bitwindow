import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:connectrpc/connect.dart' show Code, ConnectException;
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/cusf/mainchain/v1/block_producer.pb.dart';

enum RegtestScript {
  resetEnvironment(
    'Reset Environment',
    'Delete all regtest data and start again at block 0, then mine 101 blocks.',
  ),
  mine5000('Mine 5000 Blocks', 'Generate 5000 blocks to your wallet.'),
  activateThunder(
    'Activate Thunder',
    'Propose and activate Thunder (slot 9), deposit 0.21 BTC, then withdraw 0.18 BTC back.',
  ),
  activateCoinShift(
    'Activate CoinShift',
    'Propose and activate CoinShift (slot 15), deposit 0.21 BTC, withdraw 0.18 BTC back, '
        'then start the BTC guest chain and relay its headers to CoinShift.',
  ),
  btcGuestMine(
    'BTC Guest: Mine & Relay',
    'Mine 6 blocks on the BTC guest chain, relay the new headers to CoinShift and BMM them in.',
  ),
  btcGuestReorg(
    'BTC Guest: Reorg',
    'Replace the last 2 BTC guest blocks with 3 new ones, relay the heavier branch to CoinShift and BMM it in.',
  );

  const RegtestScript(this.title, this.description);

  final String title;
  final String description;
}

enum ScriptStatus { idle, running, done, failed }

class RegtestLogLine {
  final DateTime time;
  final String text;
  final bool error;

  const RegtestLogLine(this.time, this.text, {this.error = false});
}

/// A sidechain an activation script proposes, funds and withdraws from. CoinShift is a fork of Thunder.
class RegtestChain {
  final String name;
  final String title;
  final int slot;
  final BinaryType binary;

  const RegtestChain({required this.name, required this.title, required this.slot, required this.binary});

  static const thunder = RegtestChain(
    name: 'thunder',
    title: 'Thunder',
    slot: 9,
    binary: BinaryType.BINARY_TYPE_THUNDER,
  );
  static const coinshift = RegtestChain(
    name: 'coinshift',
    title: 'CoinShift',
    slot: 15,
    binary: BinaryType.BINARY_TYPE_COINSHIFT,
  );
}

typedef RegtestBid = ({String criticalHash, String blockJson});

/// ConnectBid's answer; [held]: the chain already holds the block, as when the BMM engine connected it first.
typedef BidConnect = ({bool connected, bool held});
typedef SidechainBalance = ({int totalSats, int availableSats});

/// One step of a regtest reset; [error] is empty on success.
typedef RegtestResetStep = ({String message, String error});

/// The BTC guest chain; [configured] is false when this install runs none.
typedef BtcGuest = ({bool configured, int height, String hash});

/// The BTC header tip of CoinShift.
typedef BtcTip = ({int height, String hash});

/// Every RPC the scripts make.
abstract class RegtestScriptsBackend {
  /// Deletes the regtest chain and starts Core and the enforcer at block 0.
  Stream<RegtestResetStep> resetRegtest();

  /// Heights of Core and the enforcer.
  Future<({int core, int enforcer})> chainHeights();

  /// Drops the chain every other screen shows.
  Future<void> clearChainState();
  Future<void> setPolicies();
  Future<bool> isActive(int slot);
  Future<bool> hasLiveProposal(int slot);
  Future<void> propose(RegtestChain chain);
  Future<void> startNode(RegtestChain chain);
  Future<void> stopAutoBmm(RegtestChain chain);
  Future<int> sidechainHeight(RegtestChain chain);

  /// Why the node process exited, or null while it runs or starts.
  String? nodeExitError(RegtestChain chain);
  Future<RegtestBid> createBid(RegtestChain chain, int bidSats);
  Future<BidConnect> connectBid(RegtestChain chain, RegtestBid bid);
  Future<String> walletId();
  Future<String> sideAddress(RegtestChain chain);
  Future<String> deposit(String walletId, RegtestChain chain, String address, int sats, int feeSats);
  Future<int> depositConfirmations(String walletId, RegtestChain chain, String txid);
  Future<SidechainBalance> balance(RegtestChain chain);
  Future<String> mainAddress(String walletId);
  Future<void> withdraw(RegtestChain chain, String address, int sats);
  Future<bool> hasPendingBundle(RegtestChain chain);

  /// Withdrawal bundles of [slot] on the mainchain: m6id to status.
  Future<Map<String, String>> bundles(int slot);

  Future<BtcGuest> btcGuest();
  Future<BtcGuest> startBtcGuest();
  Future<BtcGuest> mineBtcGuest(int blocks);

  /// Replaces the last [depth] guest blocks with [blocks] new ones; [oldTip] is the replaced tip.
  Future<({BtcGuest guest, String oldTip})> reorgBtcGuest(int depth, int blocks);
  Future<RelayBtcHeadersResult> relayBtcHeaders();
  Future<BtcTip> btcHeaderTip();
}

class _Cancelled implements Exception {}

/// Runs the regtest scripts, one at a time, holding the regtest miner meanwhile.
class RegtestScriptsProvider extends ChangeNotifier implements NetworkScoped {
  static const chunkBlocks = 100;
  static const chunks = 50;
  static const bidSats = 1000;
  static const depositSats = 21000000;
  static const depositFeeSats = 1000000;
  static const withdrawSats = 18000000;
  static const withdrawMainFeeSats = 1000000;

  /// A side fee adds a coinbase output, so building the bundle leaves no empty utreexo root.
  static const withdrawSideFeeSats = 1000000;
  static const maturityBlocks = 50;
  static const activationMaxBlocks = 12;
  static const bundleMaxBmms = 10;
  static const payoutMaxBlocks = 13;
  static const retries = 60;
  static const nodeRetries = 300;

  /// Polls in a row that see the node exited before the script gives up; a restart clears it sooner.
  static const nodeExitPolls = 3;

  static const guestInitialBlocks = 10;
  static const guestMineBlocks = 6;
  static const guestReorgDepth = 2;
  static const guestReorgBlocks = 3;
  static const relayMaxBmms = 3;

  RegtestScriptsProvider({
    RegtestScriptsBackend? backend,
    RegtestMiningProvider? miner,
    Future<void> Function(Duration)? sleep,
  }) : _api = backend ?? LiveRegtestScriptsBackend(),
       _minerOverride = miner,
       _sleep = sleep ?? Future.delayed;

  final RegtestScriptsBackend _api;
  final RegtestMiningProvider? _minerOverride;
  final Future<void> Function(Duration) _sleep;

  RegtestMiningProvider get _miner => _minerOverride ?? GetIt.I.get<RegtestMiningProvider>();

  final Map<RegtestScript, ScriptStatus> status = {for (final s in RegtestScript.values) s: ScriptStatus.idle};
  final List<RegtestLogLine> log = [];
  RegtestScript? running;

  /// Share of the blocks the running script mines, 0 to 1.
  double progress = 0;
  bool _cancel = false;
  int _generation = 0;

  bool get busy => running != null;
  bool get cancelling => busy && _cancel;

  Future<void> run(RegtestScript script) async {
    if (busy) {
      return;
    }
    final generation = _generation;
    running = script;
    _cancel = false;
    progress = 0;
    status[script] = ScriptStatus.running;
    _log('${script.title}: started');
    var held = false;
    try {
      await _miner.hold();
      held = true;
      switch (script) {
        case RegtestScript.resetEnvironment:
          await _resetEnvironment();
        case RegtestScript.mine5000:
          await _mine5000();
        case RegtestScript.activateThunder:
          await _activate(RegtestChain.thunder);
        case RegtestScript.activateCoinShift:
          await _activate(RegtestChain.coinshift);
        case RegtestScript.btcGuestMine:
          await _btcGuestMine();
        case RegtestScript.btcGuestReorg:
          await _btcGuestReorg();
      }
      _finish(generation, script, ScriptStatus.done, '${script.title}: done');
    } on _Cancelled {
      _finish(generation, script, ScriptStatus.idle, '${script.title}: cancelled');
    } catch (e, stackTrace) {
      GetIt.I.get<Logger>().e('regtest script ${script.name}', error: e, stackTrace: stackTrace);
      _finish(
        generation,
        script,
        ScriptStatus.failed,
        '${script.title} failed: ${extractConnectException(e).replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (held) {
        _miner.release();
      }
      running = null;
      _cancel = false;
      notifyListeners();
    }
  }

  /// Stops the running script before its next step.
  void cancel() {
    if (!busy || _cancel) {
      return;
    }
    _cancel = true;
    _log('Cancelling after the current step');
  }

  void _finish(int generation, RegtestScript script, ScriptStatus result, String line) {
    if (generation != _generation) {
      return;
    }
    status[script] = result;
    _log(line, error: result == ScriptStatus.failed);
  }

  void _log(String text, {bool error = false}) {
    log.add(RegtestLogLine(DateTime.now(), text, error: error));
    notifyListeners();
  }

  void _check() {
    if (_cancel) {
      throw _Cancelled();
    }
  }

  Future<void> _mine(int blocks) => _miner.mineHeld(blocks);

  Future<void> _mine5000() async {
    for (var i = 1; i <= chunks; i++) {
      _check();
      await _mine(chunkBlocks);
      progress = i / chunks;
      if (i % 10 == 0) {
        _log('Mined ${i * chunkBlocks} of ${chunks * chunkBlocks} blocks');
      } else {
        notifyListeners();
      }
    }
  }

  Future<void> _resetEnvironment() async {
    final failed = <String>[];
    await for (final step in _api.resetRegtest()) {
      if (step.error.isEmpty) {
        _log(step.message);
      } else {
        failed.add(step.message);
        _log('${step.message}: ${step.error}', error: true);
      }
    }
    // A reset that stops short of 101 blocks leaves them to the miner's bootstrap.
    _miner.rearmBootstrap();
    if (failed.isNotEmpty) {
      throw Exception(failed.length == 1 ? failed.first : '${failed.first}, and ${failed.length - 1} more steps');
    }
    await _api.clearChainState();
    await _waitForEmptyChain();
    final guest = await _api.btcGuest();
    if (guest.configured) {
      _log('The BTC guest chain is at block ${guest.height}');
    }

    _check();
    // A new address makes Core load the wallet on the new chain.
    await _api.mainAddress(await _api.walletId());
    _log('The wallet is ready on the new chain');
    for (var mined = 0; mined < RegtestMiningProvider.coinbaseMaturity;) {
      _check();
      final blocks = min(RegtestMiningProvider.bootstrapChunk, RegtestMiningProvider.coinbaseMaturity - mined);
      await _mine(blocks);
      mined += blocks;
      progress = mined / RegtestMiningProvider.coinbaseMaturity;
      notifyListeners();
    }
    _log('Mined ${RegtestMiningProvider.coinbaseMaturity} blocks');
    await _api.clearChainState();
  }

  Future<void> _waitForEmptyChain() async {
    var said = false;
    for (var i = 0; i < nodeRetries; i++) {
      _check();
      ({int core, int enforcer})? heights;
      try {
        heights = await _api.chainHeights();
      } catch (_) {
        // Still starting.
      }
      if (heights != null) {
        if (heights.core > 0 || heights.enforcer > 0) {
          throw Exception('the chain is at block ${max(heights.core, heights.enforcer)}, not 0, after the reset');
        }
        _log('Bitcoin Core and the enforcer are at block 0');
        return;
      }
      if (!said) {
        said = true;
        _log('Waiting for Bitcoin Core and the enforcer');
      }
      await _sleep(const Duration(seconds: 2));
    }
    throw Exception('Bitcoin Core and the enforcer did not start');
  }

  Future<void> _activate(RegtestChain chain) async {
    final title = chain.title;
    final follow = chain == RegtestChain.coinshift && await _startGuest();
    _check();
    try {
      await _api.stopAutoBmm(chain);
    } catch (_) {
      // No BMM engine ran.
    }
    _log('Starting the $title node');
    await _api.startNode(chain);

    _check();
    await _api.setPolicies();
    _log('Set the enforcer to ACK new sidechains and known withdrawal bundles');
    await _activateSlot(chain);

    _check();
    await _waitForNode(chain);
    await _bmm(chain);
    _log('$title is at height ${await _api.sidechainHeight(chain)}');

    _check();
    final before = await _api.balance(chain);
    final walletId = await _api.walletId();
    final side = await _api.sideAddress(chain);
    final txid = await _api.deposit(walletId, chain, side, depositSats, depositFeeSats);
    _log('Deposited ${_btc(depositSats)} BTC to $title ($txid)');
    // The enforcer must see the deposit in its mempool before the block.
    await _sleep(const Duration(seconds: 1));
    await _mine(1);
    if (!await _confirmed(walletId, chain, txid)) {
      await _mine(1);
      if (!await _confirmed(walletId, chain, txid)) {
        throw Exception('the deposit did not confirm');
      }
    }
    await _bmmUntil(chain, (b) => b.totalSats >= before.totalSats + depositSats, 'credit the deposit');
    _log('$title credited the deposit');

    _check();
    const need = withdrawSats + withdrawMainFeeSats + withdrawSideFeeSats;
    await _mine(maturityBlocks);
    _log('Mined $maturityBlocks blocks so the deposit matures');
    await _bmmUntil(chain, (b) => b.availableSats >= need, 'make ${_btc(need)} BTC spendable');

    _check();
    final main = await _api.mainAddress(walletId);
    final known = await _api.bundles(chain.slot);
    await _api.withdraw(chain, main, withdrawSats);
    _log('Requested a withdrawal of ${_btc(withdrawSats)} BTC to $main');
    await _waitForBundle(chain);
    _log('$title built a withdrawal bundle');

    await _payout(chain, known);
    _log('Withdrawal paid: ${_btc(withdrawSats)} BTC to $main');
    await _bmm(chain);

    if (follow) {
      _check();
      await _followGuest(chain);
    }
  }

  /// Starts the BTC guest and tops it up to [guestInitialBlocks]; false when this install runs none.
  Future<bool> _startGuest() async {
    if (!(await _api.btcGuest()).configured) {
      _log('BTC guest not configured; skipping the BTC header chain');
      return false;
    }
    _log('Starting the BTC guest chain');
    var guest = await _api.startBtcGuest();
    if (guest.height < guestInitialBlocks) {
      guest = await _api.mineBtcGuest(guestInitialBlocks - guest.height);
    }
    _log('BTC guest is at block ${guest.height}');
    return true;
  }

  /// Relays the guest headers and BMMs until CoinShift's BTC tip is the guest tip.
  Future<BtcTip> _followGuest(RegtestChain chain) async {
    final guest = await _api.btcGuest();
    // A fresh ECX block, so the new headers are not ahead of the ECX clock.
    await _mine(1);
    for (var i = 0; i < relayMaxBmms; i++) {
      _check();
      final r = await _api.relayBtcHeaders();
      if (r.txid != null) {
        _log('Relayed ${r.count} BTC headers (${r.firstHeight}–${r.lastHeight}) in ${r.txid}');
      } else if (r.pendingTxid != null) {
        _log('BTC headers already pending in ${r.pendingTxid}');
      } else if (r.note != null) {
        _log(r.note!);
      }
      await _bmm(chain);
      final tip = await _api.btcHeaderTip();
      if (tip.hash == guest.hash) {
        _log('${chain.title} follows BTC block ${tip.height} (${_short(tip.hash)})');
        return tip;
      }
    }
    throw Exception('${chain.title} did not reach BTC block ${guest.height}');
  }

  /// Fails unless CoinShift is active and this install runs a BTC guest.
  Future<void> _requireGuestChain(RegtestChain chain) async {
    if (!await _api.isActive(chain.slot)) {
      throw Exception('Run ${RegtestScript.activateCoinShift.title} first');
    }
    if (!(await _api.btcGuest()).configured) {
      throw Exception('BTC guest not configured');
    }
    // idempotent: brings back a guest whose start at boot failed
    await _api.startBtcGuest();
    // idempotent: brings back a node the user stopped
    await _api.startNode(chain);
    await _waitForNode(chain);
  }

  Future<void> _btcGuestMine() async {
    const chain = RegtestChain.coinshift;
    await _requireGuestChain(chain);
    _check();
    final guest = await _api.mineBtcGuest(guestMineBlocks);
    _log('Mined $guestMineBlocks BTC guest blocks: the guest is at block ${guest.height}');
    await _followGuest(chain);
  }

  Future<void> _btcGuestReorg() async {
    const chain = RegtestChain.coinshift;
    await _requireGuestChain(chain);
    _check();
    final reorg = await _api.reorgBtcGuest(guestReorgDepth, guestReorgBlocks);
    _log('BTC guest replaced ${_short(reorg.oldTip)} with a heavier branch at ${reorg.guest.height}');
    final tip = await _followGuest(chain);
    if (tip.hash == reorg.oldTip) {
      throw Exception('${chain.title} kept the replaced BTC tip');
    }
    _log('${chain.title} reorged to the heavier BTC branch');
  }

  Future<void> _activateSlot(RegtestChain chain) async {
    final title = chain.title;
    if (await _api.isActive(chain.slot)) {
      _log('$title is already active in slot ${chain.slot}');
      return;
    }
    if (await _api.hasLiveProposal(chain.slot)) {
      _log('A proposal for slot ${chain.slot} is already pending');
    } else {
      _log('Proposing $title in slot ${chain.slot}');
      await _api.propose(chain);
    }
    for (var mined = 1; mined <= activationMaxBlocks; mined++) {
      _check();
      await _mine(1);
      if (await _api.isActive(chain.slot)) {
        _log('Mined $mined blocks: $title is active');
        return;
      }
    }
    throw Exception('$title did not activate after $activationMaxBlocks blocks');
  }

  /// Polls a few seconds, so the wallet can catch up with the new block.
  Future<bool> _confirmed(String walletId, RegtestChain chain, String txid) async {
    for (var i = 0; i < 5; i++) {
      if (await _api.depositConfirmations(walletId, chain, txid) > 0) {
        return true;
      }
      await _sleep(const Duration(seconds: 1));
    }
    return false;
  }

  Future<void> _waitForNode(RegtestChain chain) async {
    var said = false;
    var exits = 0;
    for (var i = 0; i < nodeRetries; i++) {
      _check();
      try {
        await _api.sidechainHeight(chain);
        return;
      } catch (_) {
        final exit = _api.nodeExitError(chain);
        if (exit != null && ++exits >= nodeExitPolls) {
          throw Exception('the ${chain.title} node exited: $exit');
        }
        if (exit == null) {
          exits = 0;
        }
        if (!said) {
          said = true;
          _log('Waiting for the ${chain.title} node to download and start');
        }
      }
      await _sleep(const Duration(seconds: 2));
    }
    throw Exception('the ${chain.title} node did not start');
  }

  /// Bids for one sidechain block, mines the mainchain block that takes it, and connects it.
  Future<void> _bmm(RegtestChain chain) async {
    for (var attempt = 1; ; attempt++) {
      final bid = await _bid(chain);
      if (hasEmptyRoot(bid.blockJson)) {
        throw Exception(
          '${chain.title} built a block with an empty utreexo root, which its connect_block cannot parse',
        );
      }
      // The enforcer must see the bid in its mempool before the block.
      await _sleep(const Duration(seconds: 1));
      await _mine(1);
      if (await _connect(chain, bid)) {
        return;
      }
      if (attempt >= 2) {
        throw Exception('${chain.title} did not connect its BMM block');
      }
      _log('${chain.title} did not connect its BMM block; bidding again');
    }
  }

  /// BMMs one block at a time, at most 3, until [done] holds for the balance.
  Future<void> _bmmUntil(RegtestChain chain, bool Function(SidechainBalance) done, String what) async {
    for (var i = 0; i < 3; i++) {
      _check();
      await _bmm(chain);
      if (done(await _api.balance(chain))) {
        return;
      }
    }
    throw Exception('${chain.title} did not $what');
  }

  Future<RegtestBid> _bid(RegtestChain chain) async {
    for (var i = 1; ; i++) {
      try {
        return await _api.createBid(chain, bidSats);
      } catch (e) {
        if (!_transient(e) || i >= retries) {
          rethrow;
        }
      }
      await _sleep(const Duration(seconds: 1));
    }
  }

  Future<bool> _connect(RegtestChain chain, RegtestBid bid) async {
    for (var i = 0; i < retries; i++) {
      try {
        // drivechaind's BMM engine also connects a won hand bid, and then this call only finds it held.
        final resp = await _api.connectBid(chain, bid);
        if (resp.connected || resp.held) {
          return true;
        }
      } catch (e) {
        if (!_transient(e)) {
          rethrow;
        }
      }
      await _sleep(const Duration(seconds: 1));
    }
    return false;
  }

  Future<void> _waitForBundle(RegtestChain chain) async {
    for (var i = 0; i < bundleMaxBmms; i++) {
      _check();
      await _bmm(chain);
      if (await _api.hasPendingBundle(chain)) {
        return;
      }
    }
    throw Exception('${chain.title} built no withdrawal bundle after $bundleMaxBmms blocks');
  }

  /// Mines until a new bundle of the slot succeeds.
  Future<void> _payout(RegtestChain chain, Map<String, String> known) async {
    String? submitted;
    for (var i = 0; i < payoutMaxBlocks; i++) {
      _check();
      await _mine(1);
      final bundles = await _api.bundles(chain.slot);
      for (final MapEntry(key: m6id, value: state) in bundles.entries) {
        if (known.containsKey(m6id)) {
          continue;
        }
        if (state == 'succeeded') {
          return;
        }
        if (state == 'failed') {
          throw Exception('withdrawal bundle $m6id failed');
        }
        if (submitted == null) {
          submitted = m6id;
          _log('Bundle $m6id is on the mainchain; voting on it');
        }
      }
    }
    throw Exception('the withdrawal was not paid after $payoutMaxBlocks blocks');
  }

  /// Thunder writes an empty utreexo root as "empty", which it cannot parse back.
  @visibleForTesting
  static bool hasEmptyRoot(String blockJson) {
    final block = jsonDecode(blockJson);
    final header = block is Map ? block['header'] : null;
    final roots = header is Map ? header['roots'] : null;
    return roots is List && roots.contains('empty');
  }

  static bool _transient(Object e) =>
      e is ConnectException && (e.code == Code.failedPrecondition || e.code == Code.unavailable);

  static String _btc(int sats) => satoshiToBTC(sats).toString();

  static String _short(String hash) => hash.length <= 8 ? hash : '${hash.substring(0, 8)}…';

  @override
  Future<void> onNetworkChanged() async {
    _generation++;
    if (busy) {
      _cancel = true;
    }
    log.clear();
    progress = 0;
    for (final s in RegtestScript.values) {
      status[s] = ScriptStatus.idle;
    }
    notifyListeners();
  }
}

class LiveRegtestScriptsBackend implements RegtestScriptsBackend {
  EnforcerRPC get _enforcer => GetIt.I.get<EnforcerRPC>();
  BitwindowRPC get _bitwindow => GetIt.I.get<BitwindowRPC>();
  OrchestratorRPC get _orchestrator => GetIt.I.get<OrchestratorRPC>();

  @override
  Stream<RegtestResetStep> resetRegtest() =>
      _orchestrator.resetRegtest().map((r) => (message: r.message, error: r.error));

  @override
  Future<({int core, int enforcer})> chainHeights() async {
    final core = await _orchestrator.getMainchainBlockchainInfo();
    final tip = await _enforcer.validator.getChainTip(GetChainTipRequest());
    return (core: core.blocks, enforcer: tip.blockHeaderInfo.height);
  }

  @override
  Future<void> clearChainState() => NetworkScopedRegistry.clearAll(
    except: [GetIt.I.get<RegtestScriptsProvider>(), GetIt.I.get<RegtestMiningProvider>()],
  );

  SidechainRPC _rpc(RegtestChain chain) => switch (chain.binary) {
    BinaryType.BINARY_TYPE_THUNDER => GetIt.I.get<ThunderRPC>(),
    _ => GetIt.I.get<CoinShiftRPC>(),
  };

  @override
  Future<void> setPolicies() async {
    await _enforcer.blockProducer.setAckAllProposals(
      SetAckAllProposalsRequest(policy: AckAllProposalsPolicy.ACK_ALL_PROPOSALS_POLICY_NEW_SLOTS),
    );
    await _enforcer.blockProducer.setWithdrawalBundlePolicy(
      SetWithdrawalBundlePolicyRequest(policy: WithdrawalBundlePolicy.WITHDRAWAL_BUNDLE_POLICY_KNOWN),
    );
  }

  @override
  Future<bool> isActive(int slot) async =>
      (await _bitwindow.drivechain.listSidechains()).any((sidechain) => sidechain.slot == slot);

  @override
  Future<bool> hasLiveProposal(int slot) async {
    final state = await _enforcer.blockProducer.getBlockProducerState(GetBlockProducerStateRequest());
    if (state.pendingProposals.any((p) => p.sidechainNumber.value == slot)) {
      return true;
    }
    final proposals = await _bitwindow.drivechain.listSidechainProposals();
    return proposals.any((p) => p.slot == slot && p.proposalAge <= 10);
  }

  @override
  Future<void> propose(RegtestChain chain) async {
    await _bitwindow.drivechain.proposeSidechain(
      slot: chain.slot,
      title: chain.title,
      description: '${chain.title} regtest',
    );
  }

  @override
  Future<void> startNode(RegtestChain chain) async {
    await _orchestrator.startWithL1(chain.name, forceBackend: true);
  }

  @override
  Future<void> stopAutoBmm(RegtestChain chain) => _orchestrator.bmm.stop(chain.binary);

  @override
  Future<int> sidechainHeight(RegtestChain chain) => _rpc(chain).getBlockCount();

  @override
  String? nodeExitError(RegtestChain chain) {
    final status = GetIt.I.get<BackendStateProvider>().binaries[chain.name];
    if (status == null || status.running || status.initializing || !status.connectionError.contains('exited')) {
      return null;
    }
    return status.connectionError;
  }

  @override
  Future<RegtestBid> createBid(RegtestChain chain, int bidSats) async {
    final bid = await _orchestrator.bmm.createBid(sidechain: chain.binary, bidSats: bidSats);
    return (criticalHash: bid.criticalHash, blockJson: bid.blockJson);
  }

  @override
  Future<BidConnect> connectBid(RegtestChain chain, RegtestBid bid) async {
    final resp = await _orchestrator.bmm.connectBid(
      sidechain: chain.binary,
      criticalHash: bid.criticalHash,
      blockJson: bid.blockJson,
    );
    return (connected: resp.connected, held: resp.held);
  }

  @override
  Future<String> walletId() async {
    final id = (await _orchestrator.wallet.getWalletStatus()).activeWalletId;
    if (id.isEmpty) {
      throw Exception('no active wallet');
    }
    return id;
  }

  @override
  Future<String> sideAddress(RegtestChain chain) => _rpc(chain).getSideAddress();

  @override
  Future<String> deposit(String walletId, RegtestChain chain, String address, int sats, int feeSats) {
    return _bitwindow.wallet.createSidechainDeposit(
      walletId,
      chain.slot,
      address,
      satoshiToBTC(sats),
      satoshiToBTC(feeSats),
    );
  }

  @override
  Future<int> depositConfirmations(String walletId, RegtestChain chain, String txid) async {
    final deposits = await _bitwindow.wallet.listSidechainDeposits(walletId, chain.slot);
    for (final deposit in deposits) {
      if (deposit.txid == txid) {
        return deposit.confirmations;
      }
    }
    return 0;
  }

  @override
  Future<SidechainBalance> balance(RegtestChain chain) async {
    final raw = await _rpc(chain).callRAW('balance') as Map<String, dynamic>;
    return (totalSats: (raw['total_sats'] as num).toInt(), availableSats: (raw['available_sats'] as num).toInt());
  }

  @override
  Future<String> mainAddress(String walletId) async => (await _orchestrator.wallet.getNewAddress(walletId)).address;

  @override
  Future<void> withdraw(RegtestChain chain, String address, int sats) async {
    await _rpc(chain).withdraw(
      address,
      sats,
      RegtestScriptsProvider.withdrawSideFeeSats,
      RegtestScriptsProvider.withdrawMainFeeSats,
    );
  }

  // Raw, as the typed bundle parser does not read Thunder's bundle JSON.
  @override
  Future<bool> hasPendingBundle(RegtestChain chain) async =>
      await _rpc(chain).callRAW('pending_withdrawal_bundle') != null;

  @override
  Future<Map<String, String>> bundles(int slot) async {
    final bundles = await _bitwindow.drivechain.listWithdrawals(sidechainId: slot);
    return {for (final b in bundles) b.m6id: b.status};
  }

  static BtcGuest _guest(BtcGuestStatus s) => (configured: s.configured, height: s.height.toInt(), hash: s.tipHash);

  @override
  Future<BtcGuest> btcGuest() async => _guest(await _orchestrator.getBtcGuest());

  @override
  Future<BtcGuest> startBtcGuest() async => _guest(await _orchestrator.startBtcGuest());

  @override
  Future<BtcGuest> mineBtcGuest(int blocks) async => _guest(await _orchestrator.mineBtcGuest(blocks));

  @override
  Future<({BtcGuest guest, String oldTip})> reorgBtcGuest(int depth, int blocks) async {
    final status = await _orchestrator.reorgBtcGuest(depth, blocks);
    return (guest: _guest(status), oldTip: status.oldTipHash);
  }

  @override
  Future<RelayBtcHeadersResult> relayBtcHeaders() => GetIt.I.get<CoinShiftRPC>().relayBtcHeaders();

  @override
  Future<BtcTip> btcHeaderTip() async {
    final tip = await GetIt.I.get<CoinShiftRPC>().getBtcHeaderTip();
    return (height: tip.height, hash: tip.hash);
  }
}
