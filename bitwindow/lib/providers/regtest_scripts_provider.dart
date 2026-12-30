import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/providers/bitdrive_provider.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:bitwindow/providers/regtest_truthcoin_bot.dart';
import 'package:bitwindow/widgets/create_multisig_modal.dart';
import 'package:connectrpc/connect.dart' show Code, ConnectException;
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/cusf/mainchain/v1/block_producer.pb.dart';
import 'package:sidechain_core/gen/multisiglounge/v1/multisiglounge.pb.dart' as mlpb;

/// A tab of the Regtest Scripts page.
enum RegtestTab {
  basic('Basic'),
  thunder('Thunder'),
  zside('ZSide'),
  bitnames('BitNames II'),
  truthcoin('Truthcoin'),
  coinshift('CoinShift');

  const RegtestTab(this.title);

  final String title;
}

const findBlockDescription = 'Use Blind Merged Mining to find an L2 block.';
const roundTripDescription =
    'Deposits 0.21 ECX to the sidechain, mines some blocks, withdraws 0.18 ECX back, '
    'mines blocks to complete the withdrawal.';

enum RegtestScript {
  resetEnvironment(
    'Reset Environment',
    'Delete all regtest data and start again at block 0, then mine 101 blocks.',
    null,
  ),
  mine5000('Mine 5000 Blocks', 'Generate 5000 blocks to your wallet.', RegtestTab.basic),
  continuousBlocks(
    'Continuous Blocks',
    'Open Network > Mining, set to find a block every 20 seconds. Tick the flashing box to start.',
    RegtestTab.basic,
  ),
  deniability(
    'Deniability: 3 Hops',
    'Send your largest coin through 3 deniability hops, 10 seconds apart, mining a block after each.',
    RegtestTab.basic,
  ),
  multisigLounge(
    'Multisig Lounge: 2-of-3',
    'Make a 2-of-3 group from 3 keys of your wallet, publish it, fund it with 1 ECX, '
        'then spend 0.5 ECX back with 2 signatures.',
    RegtestTab.basic,
  ),
  bitDrive(
    'BitDrive: Store a Note',
    'Write a short note into a transaction, mine it, then read it back from the chain.',
    RegtestTab.basic,
  ),
  activateThunder(
    'Activate Thunder',
    'Propose and activate Thunder (slot 9), deposit 0.21 ECX, then withdraw 0.18 ECX back.',
    RegtestTab.thunder,
  ),
  findBlockThunder('Find a Block', findBlockDescription, RegtestTab.thunder),
  roundTripThunder('Round Trip', roundTripDescription, RegtestTab.thunder),
  activateZSide(
    'Activate ZSide',
    'Propose and activate ZSide (slot 98), deposit 0.21 ECX, then withdraw 0.18 ECX back.',
    RegtestTab.zside,
  ),
  findBlockZSide('Find a Block', findBlockDescription, RegtestTab.zside),
  roundTripZSide('Round Trip', roundTripDescription, RegtestTab.zside),
  zSideRoundTrip(
    'ZSide: Deposit, Shield, Deshield',
    'Deposit 0.21 ECX to ZSide, shield 0.10, send 0.01 to a new shielded address, deshield 0.02, '
        'then withdraw 0.05 ECX back.',
    RegtestTab.zside,
  ),
  activateBitNames2(
    'Activate BitNames II',
    'Propose and activate BitNames II (slot 3), deposit 0.21 ECX, then withdraw 0.18 ECX back.',
    RegtestTab.bitnames,
  ),
  findBlockBitNames2('Find a Block', findBlockDescription, RegtestTab.bitnames),
  roundTripBitNames2('Round Trip', roundTripDescription, RegtestTab.bitnames),
  registerTwoBitNames(
    'Register Two Names',
    'Reserve two free BitNames II names, let each reservation mature, then register them with a paymail fee.',
    RegtestTab.bitnames,
  ),
  activateTruthcoin(
    'Activate Truthcoin',
    'Propose and activate Truthcoin (slot 13), deposit 0.21 ECX, then withdraw 0.18 ECX back.',
    RegtestTab.truthcoin,
  ),
  findBlockTruthcoin('Find a Block', findBlockDescription, RegtestTab.truthcoin),
  roundTripTruthcoin('Round Trip', roundTripDescription, RegtestTab.truthcoin),
  truthcoinActivity(
    'Truthcoin Activity',
    'Activate Truthcoin (slot 13) and deposit 0.21 ECX, then create markets, trade and vote until you press Cancel.',
    RegtestTab.truthcoin,
  ),
  activateCoinShift(
    'Activate CoinShift',
    'Propose and activate CoinShift (slot 15), deposit 0.21 ECX, withdraw 0.18 ECX back, '
        'then relay the real BTC, LTC, BCH and XMR headers to CoinShift (or the BTC guest\'s, in test mode).',
    RegtestTab.coinshift,
  ),
  findBlockCoinShift('Find a Block', findBlockDescription, RegtestTab.coinshift),
  roundTripCoinShift('Round Trip', roundTripDescription, RegtestTab.coinshift),
  btcGuestMine(
    'BTC Guest: Mine & Relay',
    'Mine 6 blocks on the BTC guest chain, relay the new headers to CoinShift and BMM them in.',
    RegtestTab.coinshift,
  ),
  btcGuestReorg(
    'BTC Guest: Reorg',
    'Replace the last 2 BTC guest blocks with 3 new ones, relay the heavier branch to CoinShift and BMM it in.',
    RegtestTab.coinshift,
  ),
  coinShiftSwapRoundTrip(
    'CoinShift: Swap Round Trip',
    'Offer, reserve, pay from the BTC guest, prove, wait until the swap is final, '
        'then sweep the BTC with the exported descriptor.',
    RegtestTab.coinshift,
  );

  const RegtestScript(this.title, this.description, this.tab);

  final String title;
  final String description;

  /// The tab that lists the script; null lists it in every tab.
  final RegtestTab? tab;

  /// The scripts of [tab], in order.
  static List<RegtestScript> inTab(RegtestTab tab) => [
    for (final script in values)
      if (script.tab == null || script.tab == tab) script,
  ];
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
  static const zside = RegtestChain(
    name: 'zside',
    title: 'ZSide',
    slot: 98,
    binary: BinaryType.BINARY_TYPE_ZSIDE,
  );
  static const bitnames2 = RegtestChain(
    name: 'bitnames2',
    title: 'BitNames II',
    slot: 3,
    binary: BinaryType.BINARY_TYPE_BITNAMES2,
  );
  static const truthcoin = RegtestChain(
    name: 'truthcoin',
    title: 'Truthcoin',
    slot: 13,
    binary: BinaryType.BINARY_TYPE_TRUTHCOIN,
  );
}

typedef RegtestBid = ({String criticalHash, String blockJson});

/// ConnectBid's answer; [held]: the chain already holds the block, as when the BMM engine connected it first.
typedef BidConnect = ({bool connected, bool held});
typedef SidechainBalance = ({int totalSats, int availableSats});

/// A wallet coin, with the deniability chain it belongs to.
typedef RegtestCoin = ({String txid, int vout, int sats, int confirmations, int? denialId, int hops});

/// A multisig group the script made.
typedef RegtestMultisig = ({String id, String address, String publishTxid});

/// The coins of zSide by pool.
typedef ZSidePools = ({int shieldedSats, int transparentSats, int availableTransparentSats});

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
  Future<RelayBtcHeadersResult> relayLtcHeaders();
  Future<RelayBtcHeadersResult> relayBchHeaders();
  Future<RelayBtcHeadersResult> relayXmrHeaders();
  Future<BtcTip> btcHeaderTip();

  Future<SwapTxResult> createSwapOffer({required int escrowSats, required int btcSats, required int minConfs});
  Future<SwapTxResult> reserveSwapOffer(String offerId);
  Future<SwapGuestTxResult> payFromBtcGuest(String resId);
  Future<SwapTxResult> proveSwapPayment(String resId, String btcTxid);
  Future<SwapReservation?> swapReservation(String resId);
  Future<SwapGuestTxResult> sweepToBtcGuest(String offerId);

  /// Calls one RPC method of the Truthcoin node.
  Future<dynamic> truthcoin(String method, [List<dynamic>? params]);

  /// Calls one RPC method of the BitNames II node.
  Future<dynamic> bitnames(String method, [List<dynamic>? params]);

  /// Saves the plaintext of a BitName, so every app shows it in place of its hash.
  Future<void> rememberBitName(String name);

  Future<List<RegtestCoin>> coins(String walletId);
  Future<void> createDenial(String txid, int vout, int hops, int delaySeconds);
  Future<String> send(String walletId, String address, int sats);

  /// Makes and publishes an [m]-of-[n] group from keys of the wallet, with one receive address.
  Future<RegtestMultisig> createMultisigGroup(String walletId, String name, int m, int n);
  Future<int> multisigBalance(String walletId, String groupId);

  /// Spends from the group with the wallet's own signatures; returns the txid.
  Future<String> spendMultisig(String walletId, String groupId, String address, int sats);
  Future<String> bitdriveStore(String text);
  Future<String> bitdriveRead(String txid);

  Future<ZSidePools> zsidePools();
  Future<String> zsideShield(int sats, int feeSats);
  Future<String> zsideShieldedAddress();
  Future<String> zsideShieldedTransfer(String address, int sats, int feeSats);
  Future<String> zsideDeshield(int sats, int feeSats);
}

class _Cancelled implements Exception {}

bool get _classic => SailApp.activeStyle == SailThemeStyle.classic;

/// Where the user finds [page], as the menu of the style shows it.
String _place(String menu, String page) => '${_classic ? menu : 'More'} > $page';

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

  /// The names the BitNames script registers: the first two that are free.
  static const bitnamesCandidates = ['alice', 'bob', 'carol', 'dave', 'erin', 'frank', 'grace', 'heidi'];

  /// The paymail fees of the first and second name.
  static const bitnamesFees = [1000, 5000];

  /// The BitNames balance the script needs for its fees; less makes it deposit first.
  static const bitnamesMinSats = 1000000;
  static const activationMaxBlocks = 12;
  static const bundleMaxBmms = 10;
  static const payoutMaxBlocks = 13;
  static const retries = 60;
  static const nodeRetries = 300;

  /// Polls in a row that see the node exited before the script gives up; a restart clears it sooner.
  static const nodeExitPolls = 3;

  /// Enough for mature guest coinbase coins to pay swaps with.
  static const guestInitialBlocks = 110;
  static const guestMineBlocks = 6;
  static const guestReorgDepth = 2;
  static const guestReorgBlocks = 3;
  static const relayMaxBmms = 3;

  /// XMR takes at most 100 headers an ECX block, and its checkpoint is ~2 days (1500 blocks) behind at a fresh start.
  static const xmrRelayMaxBmms = 30;
  static const swapEscrowSats = 100000;
  static const swapBtcSats = 50000;
  static const swapMinConfs = 3;
  static const swapBurials = 3;
  static const continuousBlockSeconds = 20;
  static const denialHops = 3;
  static const denialDelaySeconds = 10;

  /// Blocks the deniability script mines at most while it waits for the hops.
  static const denialMaxBlocks = 20;
  static const multisigFundSats = 100000000;
  static const multisigSpendSats = 50000000;
  static const bitdriveNote = 'Hello from the BitWindow regtest scripts';
  static const zsideShieldSats = 10000000;
  static const zsideMoveSats = 1000000;
  static const zsideDeshieldSats = 2000000;
  static const zsideWithdrawSats = 5000000;
  static const zsideFeeSats = 1000;

  /// zSide spends a note only once it is this many blocks old.
  static const zsideAnchorDepth = 3;

  RegtestScriptsProvider({
    RegtestScriptsBackend? backend,
    RegtestMiningProvider? miner,
    Future<void> Function(Duration)? sleep,
    this.random,
  }) : _api = backend ?? LiveRegtestScriptsBackend(),
       _minerOverride = miner,
       _sleep = sleep ?? Future.delayed;

  final RegtestScriptsBackend _api;
  final RegtestMiningProvider? _minerOverride;
  final Future<void> Function(Duration) _sleep;
  final Random? random;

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
        case RegtestScript.continuousBlocks:
          _miner.pointAtAutoMine(continuousBlockSeconds);
          _log(
            '${_place('Network', 'Mining')} is set to find a block every $continuousBlockSeconds seconds; '
            '${_classic ? 'tick the box' : 'turn on the switch'} to start',
          );
        case RegtestScript.deniability:
          await _deniability();
        case RegtestScript.multisigLounge:
          await _multisigLounge();
        case RegtestScript.bitDrive:
          await _bitDrive();
        case RegtestScript.activateThunder:
          await _activate(RegtestChain.thunder);
        case RegtestScript.findBlockThunder:
          await _startChain(RegtestChain.thunder);
        case RegtestScript.findBlockZSide:
          await _startChain(RegtestChain.zside);
        case RegtestScript.findBlockBitNames2:
          await _startChain(RegtestChain.bitnames2);
        case RegtestScript.findBlockTruthcoin:
          await _startChain(RegtestChain.truthcoin);
        case RegtestScript.findBlockCoinShift:
          await _startChain(RegtestChain.coinshift);
        case RegtestScript.roundTripThunder:
          await _roundTrip(RegtestChain.thunder);
        case RegtestScript.roundTripZSide:
          await _roundTrip(RegtestChain.zside);
        case RegtestScript.roundTripBitNames2:
          await _roundTrip(RegtestChain.bitnames2);
        case RegtestScript.roundTripTruthcoin:
          await _roundTrip(RegtestChain.truthcoin);
        case RegtestScript.roundTripCoinShift:
          await _roundTrip(RegtestChain.coinshift);
        case RegtestScript.activateZSide:
          await _activate(RegtestChain.zside);
        case RegtestScript.activateBitNames2:
          await _activate(RegtestChain.bitnames2);
        case RegtestScript.registerTwoBitNames:
          await _registerTwoBitNames();
        case RegtestScript.activateTruthcoin:
          await _activate(RegtestChain.truthcoin);
        case RegtestScript.activateCoinShift:
          await _activate(RegtestChain.coinshift);
        case RegtestScript.btcGuestMine:
          await _btcGuestMine();
        case RegtestScript.btcGuestReorg:
          await _btcGuestReorg();
        case RegtestScript.coinShiftSwapRoundTrip:
          await _coinShiftSwapRoundTrip();
        case RegtestScript.zSideRoundTrip:
          await _zSideRoundTrip();
        case RegtestScript.truthcoinActivity:
          await _truthcoinActivity();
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
    final follow = chain == RegtestChain.coinshift && await _startGuest();
    await _roundTrip(chain);

    _check();
    if (follow) {
      await _followGuest(chain);
    } else if (chain == RegtestChain.coinshift) {
      await _followRealHeaders(chain);
    }
  }

  /// Deposits, lets the deposit mature, withdraws and mines until the bundle pays: no feature of the chain itself.
  /// It starts the chain first, activating its slot if it is not active.
  Future<void> _roundTrip(RegtestChain chain) async {
    _check();
    await _startChain(chain);

    _check();
    await _deposit(chain);

    _check();
    const need = withdrawSats + withdrawMainFeeSats + withdrawSideFeeSats;
    await _mine(maturityBlocks);
    _log('Mined $maturityBlocks blocks so the deposit matures');
    await _bmmUntil(chain, (b) => b.availableSats >= need, 'make ${_btc(need)} ECX spendable');

    _check();
    await _withdraw(chain, withdrawSats);
  }

  /// Relays the live BTC, LTC, BCH and XMR headers and BMMs them in; a source that fails is logged, not fatal.
  Future<void> _followRealHeaders(RegtestChain chain) async {
    // A fresh ECX block, so the new headers are not ahead of the ECX clock.
    await _mine(1);
    for (final (symbol, relay, rounds) in [
      ('BTC', _api.relayBtcHeaders, relayMaxBmms),
      ('LTC', _api.relayLtcHeaders, relayMaxBmms),
      ('BCH', _api.relayBchHeaders, relayMaxBmms),
      ('XMR', _api.relayXmrHeaders, xmrRelayMaxBmms),
    ]) {
      for (var i = 0; i < rounds; i++) {
        _check();
        final RelayBtcHeadersResult r;
        try {
          r = await relay();
        } catch (e) {
          _log('Could not relay $symbol headers: $e', error: true);
          break;
        }
        if (r.txid == null && r.pendingTxid == null) {
          _log(r.note ?? '${chain.title} follows $symbol block ${r.sourceTipHeight}');
          break;
        }
        if (r.txid != null) {
          _log('Relayed ${r.count} $symbol headers (${r.firstHeight}–${r.lastHeight}) in ${r.txid}');
        }
        await _bmm(chain);
        if (r.lastHeight == r.sourceTipHeight) {
          _log('${chain.title} follows $symbol block ${r.lastHeight}');
          break;
        }
      }
    }
  }

  /// Denies the largest confirmed coin over [denialHops] hops, mining while the hops run.
  Future<void> _deniability() async {
    final walletId = await _api.walletId();
    final candidates = [
      for (final coin in await _api.coins(walletId))
        if (coin.denialId == null && coin.confirmations >= 100) coin,
    ]..sort((a, b) => b.sats.compareTo(a.sats));
    if (candidates.isEmpty) {
      throw Exception('no mature coin to deny; mine 101 blocks first');
    }
    final coin = candidates.first;
    await _api.createDenial(coin.txid, coin.vout, denialHops, denialDelaySeconds);
    _log('Denying ${_btc(coin.sats)} ECX (${coin.txid}:${coin.vout}) over $denialHops hops');

    int? id;
    var hops = 0;
    for (var i = 0; i < denialMaxBlocks; i++) {
      _check();
      await _sleep(const Duration(seconds: denialDelaySeconds));
      await _mine(1);
      final coins = await _api.coins(walletId);
      id ??= coins.where((c) => c.txid == coin.txid && c.vout == coin.vout).firstOrNull?.denialId;
      final done = coins.where((c) => c.denialId == id).fold(0, (most, c) => max(most, c.hops));
      if (id == null || done <= hops) {
        continue;
      }
      hops = done;
      _log('Hop $hops of $denialHops done');
      if (hops >= denialHops) {
        _log('The coin went through $denialHops hops; see ${_place('Send/Receive', 'Deniability')}');
        return;
      }
    }
    throw Exception('the denial did $hops of $denialHops hops after $denialMaxBlocks blocks');
  }

  /// Makes a 2-of-3 group of the wallet's own keys, funds it, then spends back with 2 signatures.
  Future<void> _multisigLounge() async {
    final walletId = await _api.walletId();
    final group = await _api.createMultisigGroup(walletId, 'Regtest 2-of-3', 2, 3);
    _log('Made the 2-of-3 group ${group.id} and published it (${group.publishTxid})');

    _check();
    final fund = await _api.send(walletId, group.address, multisigFundSats);
    _log('Sent ${_btc(multisigFundSats)} ECX to the group at ${group.address} ($fund)');
    await _mine(1);
    final balance = await _api.multisigBalance(walletId, group.id);
    if (balance < multisigFundSats) {
      throw Exception('the group holds ${_btc(balance)} ECX after its funding block');
    }
    _log('The group holds ${_btc(balance)} ECX');

    _check();
    final main = await _api.mainAddress(walletId);
    final spend = await _api.spendMultisig(walletId, group.id, main, multisigSpendSats);
    _log('Spent ${_btc(multisigSpendSats)} ECX from the group to $main with 2 of 3 signatures ($spend)');
    await _mine(1);
    _log('Mined the spend; see ${_place('Send/Receive', 'Multisig Lounge')}');
  }

  /// Stores [bitdriveNote] on chain, mines it, then reads it back.
  Future<void> _bitDrive() async {
    final txid = await _api.bitdriveStore(bitdriveNote);
    _log('Stored the note "$bitdriveNote" in $txid');
    await _mine(1);
    final read = await _api.bitdriveRead(txid);
    if (read != bitdriveNote) {
      throw Exception('read back "$read" instead of the note');
    }
    _log('Read the note back from the chain; see ${_place('Send/Receive', 'BitDrive')}');
  }

  /// Withdraws [sats] to the mainchain wallet and mines until the bundle pays.
  Future<void> _withdraw(RegtestChain chain, int sats) async {
    final walletId = await _api.walletId();
    final main = await _api.mainAddress(walletId);
    final known = await _api.bundles(chain.slot);
    await _api.withdraw(chain, main, sats);
    _log('Requested a withdrawal of ${_btc(sats)} ECX to $main');
    await _waitForBundle(chain);
    _log('${chain.title} built a withdrawal bundle');

    await _payout(chain, known);
    _log('Withdrawal paid: ${_btc(sats)} ECX to $main');
    await _bmm(chain);
  }

  /// Deposits to zSide, shields, pays a new shielded address, deshields, then withdraws.
  Future<void> _zSideRoundTrip() async {
    const chain = RegtestChain.zside;
    const fee = zsideFeeSats;
    await _startChain(chain);

    _check();
    await _deposit(chain);
    _check();
    await _mine(maturityBlocks);
    _log('Mined $maturityBlocks blocks so the deposit matures');
    await _zsideUntil((p) => p.availableTransparentSats >= zsideShieldSats + fee, 'make the deposit spendable');

    _check();
    var before = await _api.zsidePools();
    final shield = await _api.zsideShield(zsideShieldSats, fee);
    _log('Shielded ${_btc(zsideShieldSats)} ECX ($shield)');
    await _zsideUntil((p) => p.shieldedSats >= before.shieldedSats + zsideShieldSats, 'confirm the shield');
    await _anchor();

    _check();
    before = await _api.zsidePools();
    final dest = await _api.zsideShieldedAddress();
    final send = await _api.zsideShieldedTransfer(dest, zsideMoveSats, fee);
    _log('Sent ${_btc(zsideMoveSats)} ECX to the new shielded address $dest ($send)');
    await _zsideUntil((p) => p.shieldedSats <= before.shieldedSats - fee, 'confirm the shielded transfer');
    await _anchor();

    _check();
    before = await _api.zsidePools();
    final deshield = await _api.zsideDeshield(zsideDeshieldSats, fee);
    _log('Deshielded ${_btc(zsideDeshieldSats)} ECX ($deshield)');
    await _zsideUntil(
      (p) => p.shieldedSats <= before.shieldedSats - zsideDeshieldSats - fee,
      'confirm the deshield',
    );

    _check();
    const need = zsideWithdrawSats + withdrawMainFeeSats + withdrawSideFeeSats;
    await _zsideUntil((p) => p.availableTransparentSats >= need, 'make ${_btc(need)} ECX spendable');
    await _withdraw(chain, zsideWithdrawSats);

    final end = await _api.zsidePools();
    _log('ZSide holds ${_btc(end.shieldedSats)} ECX shielded and ${_btc(end.transparentSats)} ECX transparent');
  }

  /// BMMs one block at a time, at most 3, until [done] holds for the zSide pools.
  Future<void> _zsideUntil(bool Function(ZSidePools) done, String what) async {
    for (var i = 0; i < 3; i++) {
      _check();
      await _bmm(RegtestChain.zside);
      if (done(await _api.zsidePools())) {
        return;
      }
    }
    throw Exception('ZSide did not $what');
  }

  /// BMMs until the newest zSide note can be spent.
  Future<void> _anchor() async {
    await _bmmTimes(RegtestChain.zside, zsideAnchorDepth);
    _log('BMMed $zsideAnchorDepth blocks so the new note can be spent');
  }

  /// Funds Truthcoin once, then mines a block and acts in it, until cancelled.
  Future<void> _truthcoinActivity() async {
    const chain = RegtestChain.truthcoin;
    await _startChain(chain);

    _check();
    if ((await _api.balance(chain)).availableSats < depositSats ~/ 2) {
      await _deposit(chain);
      _check();
      await _mine(maturityBlocks);
      _log('Mined $maturityBlocks blocks so the deposit matures');
      await _bmmUntil(chain, (b) => b.availableSats >= depositSats ~/ 2, 'make the deposit spendable');
    }

    final bot = TruthcoinBot(rpc: _api.truthcoin, report: _log, random: random);
    _log('Truthcoin activity runs until you press Cancel');
    for (;;) {
      _check();
      await bot.tick();
      await _bmm(chain);
      await _sleep(const Duration(seconds: 2));
    }
  }

  /// Reserves two free names, BMMs until each reservation matures, then registers them.
  Future<void> _registerTwoBitNames() async {
    const chain = RegtestChain.bitnames2;
    await _startChain(chain);

    _check();
    if ((await _api.balance(chain)).availableSats < bitnamesMinSats) {
      await _deposit(chain);
      _check();
      await _mine(maturityBlocks);
      _log('Mined $maturityBlocks blocks so the deposit matures');
      await _bmmUntil(chain, (b) => b.availableSats >= bitnamesMinSats, 'make the deposit spendable');
    }

    final names = <String>[];
    for (final name in bitnamesCandidates) {
      if (names.length < 2 && !await _bitNameTaken(name)) {
        names.add(name);
      }
    }
    if (names.length < 2) {
      throw Exception('every test name is already registered');
    }
    final (first, second) = (names[0], names[1]);

    // A reservation can be registered once it is a block old.
    _check();
    await _reserve(first);
    await _bmm(chain);
    _check();
    await _reserve(second);
    await _bmm(chain);
    _check();
    await _register(first, bitnamesFees[0]);
    await _bmm(chain);
    _check();
    await _register(second, bitnamesFees[1]);
    await _bmm(chain);

    for (final name in names) {
      if (!await _bitNameTaken(name)) {
        throw Exception('$name is not registered');
      }
    }
    _log('$first and $second are registered');
  }

  Future<void> _reserve(String name) async {
    final txid = await _api.bitnames('reserve_bitname', [name]);
    await _api.rememberBitName(name);
    _log('Reserved $name ($txid)');
  }

  // With no control, the node gives the name a new key of its wallet.
  Future<void> _register(String name, int feeSats) async {
    final sent = await _api.bitnames('register_bitname', [
      name,
      {'paymail_fee_sats': feeSats},
    ]);
    // BitNames II answers with what it did: {status, txid}.
    final txid = sent is Map ? sent['txid'] : sent;
    _log('Registered $name with a paymail fee of $feeSats sats ($txid)');
  }

  /// True when someone registered [name]: the node gives its ID.
  Future<bool> _bitNameTaken(String name) async => await _api.bitnames('bitname_id', [name]) != null;

  /// Starts the node, activates its slot if it is not active, and BMMs one block. Find a Block is just this.
  Future<void> _startChain(RegtestChain chain) async {
    final title = chain.title;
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
  }

  /// Deposits from the mainchain wallet and BMMs until the chain credits it.
  Future<void> _deposit(RegtestChain chain) async {
    final title = chain.title;
    final before = await _api.balance(chain);
    final walletId = await _api.walletId();
    final side = await _api.sideAddress(chain);
    final txid = await _api.deposit(walletId, chain, side, depositSats, depositFeeSats);
    _log('Deposited ${_btc(depositSats)} ECX to $title ($txid)');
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
  }

  /// Starts the BTC guest and tops it up to [guestInitialBlocks]; false when this install runs none.
  Future<bool> _startGuest() async {
    if (!(await _api.btcGuest()).configured) {
      _log('No BTC guest: CoinShift follows real headers');
      return false;
    }
    _log('Starting the BTC guest chain');
    final guest = await _topUpGuest(await _api.startBtcGuest());
    _log('BTC guest is at block ${guest.height}');
    return true;
  }

  Future<BtcGuest> _topUpGuest(BtcGuest guest) async {
    if (guest.height >= guestInitialBlocks) {
      return guest;
    }
    return _api.mineBtcGuest(guestInitialBlocks - guest.height);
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

  Future<void> _coinShiftSwapRoundTrip() async {
    const chain = RegtestChain.coinshift;
    await _requireGuestChain(chain);
    _check();
    final before = await _api.btcGuest();
    final guest = await _topUpGuest(before);
    if (guest.height != before.height) {
      _log('Mined ${guest.height - before.height} BTC guest blocks: the guest is at block ${guest.height}');
    }
    if ((await _api.btcHeaderTip()).hash != guest.hash) {
      await _followGuest(chain);
    }

    _check();
    final offer = await _api.createSwapOffer(escrowSats: swapEscrowSats, btcSats: swapBtcSats, minConfs: swapMinConfs);
    final offerId = offer.id ?? (throw Exception('the offer tx ${offer.txid} names no offer id'));
    _log('Offered ${_btc(swapEscrowSats)} ECX for ${_btc(swapBtcSats)} BTC: offer $offerId (${offer.txid})');
    await _bmmTimes(chain, swapBurials);

    _check();
    final reserve = await _api.reserveSwapOffer(offerId);
    final resId = reserve.id ?? (throw Exception('the reserve tx ${reserve.txid} names no reservation id'));
    _log('Reserved the offer: reservation $resId (${reserve.txid})');
    await _bmmTimes(chain, swapBurials);

    _check();
    final pay = await _api.payFromBtcGuest(resId);
    _log('Paid ${_btc(pay.sats)} BTC from the BTC guest wallet (${pay.txid})');
    final paidIn = await _api.mineBtcGuest(1);
    _log('Mined BTC guest block ${paidIn.height} with the payment');
    await _followGuest(chain);

    _check();
    // Returns the node's own pending Prove when it already proved.
    final prove = await _api.proveSwapPayment(resId, pay.txid);
    _log('Prove of $resId (${prove.txid})');
    await _bmm(chain);
    final proven = await _api.swapReservation(resId);
    if (proven?.state != SwapReservationState.proven) {
      throw Exception('reservation $resId is ${proven?.displayState ?? 'gone'}, not proven');
    }
    _log('Reservation $resId: ${proven!.displayState}');

    _check();
    final confirmed = await _api.mineBtcGuest(swapMinConfs - 1);
    _log('Mined ${swapMinConfs - 1} BTC guest blocks: the guest is at block ${confirmed.height}');
    await _followGuest(chain);
    final done = await _api.swapReservation(resId);
    if (done?.state != SwapReservationState.finalized) {
      throw Exception('reservation $resId is ${done?.displayState ?? 'gone'}, not final');
    }
    _log('Reservation $resId is final: the payout is unlocked');

    _check();
    final sweep = await _api.sweepToBtcGuest(offerId);
    _log('Swept ${_btc(sweep.sats)} BTC of offer $offerId into the BTC guest wallet (${sweep.txid})');
    final swept = await _api.mineBtcGuest(1);
    _log('Mined BTC guest block ${swept.height} with the sweep');
  }

  Future<void> _bmmTimes(RegtestChain chain, int times) async {
    for (var i = 0; i < times; i++) {
      _check();
      await _bmm(chain);
    }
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
    BinaryType.BINARY_TYPE_TRUTHCOIN => GetIt.I.get<TruthcoinRPC>(),
    BinaryType.BINARY_TYPE_ZSIDE => GetIt.I.get<ZSideRPC>(),
    BinaryType.BINARY_TYPE_BITNAMES2 => GetIt.I.get<Bitnames2Live>(),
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
    int sats(String key) => (raw[key] as num? ?? 0).toInt();
    // zSide splits its balance into a shielded and a transparent pool.
    if (raw.containsKey('total_shielded_sats')) {
      return (
        totalSats: sats('total_shielded_sats') + sats('total_transparent_sats'),
        availableSats: sats('available_shielded_sats') + sats('available_transparent_sats'),
      );
    }
    return (totalSats: sats('total_sats'), availableSats: sats('available_sats'));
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
  Future<RelayBtcHeadersResult> relayLtcHeaders() => GetIt.I.get<CoinShiftRPC>().relayLtcHeaders();

  @override
  Future<RelayBtcHeadersResult> relayBchHeaders() => GetIt.I.get<CoinShiftRPC>().relayBchHeaders();

  @override
  Future<RelayBtcHeadersResult> relayXmrHeaders() => GetIt.I.get<CoinShiftRPC>().relayXmrHeaders();

  @override
  Future<BtcTip> btcHeaderTip() async {
    final tip = await GetIt.I.get<CoinShiftRPC>().getBtcHeaderTip();
    return (height: tip.height, hash: tip.hash);
  }

  CoinShiftRPC get _coinShift => GetIt.I.get<CoinShiftRPC>();

  @override
  Future<SwapTxResult> createSwapOffer({required int escrowSats, required int btcSats, required int minConfs}) =>
      _coinShift.createSwapOffer(escrowSats: escrowSats, btcSats: btcSats, minConfs: minConfs);

  @override
  Future<SwapTxResult> reserveSwapOffer(String offerId) => _coinShift.reserveSwapOffer(offerId);

  @override
  Future<SwapGuestTxResult> payFromBtcGuest(String resId) => _coinShift.payFromBtcGuest(resId);

  @override
  Future<SwapTxResult> proveSwapPayment(String resId, String btcTxid) => _coinShift.proveSwapPayment(resId, btcTxid);

  @override
  Future<SwapReservation?> swapReservation(String resId) => _coinShift.getSwapReservation(resId);

  @override
  Future<SwapGuestTxResult> sweepToBtcGuest(String offerId) => _coinShift.sweepToBtcGuest(offerId);

  @override
  Future<List<RegtestCoin>> coins(String walletId) async => [
    for (final utxo in await _bitwindow.wallet.listUnspent(walletId))
      (
        txid: utxo.output.split(':').first,
        vout: int.parse(utxo.output.split(':').last),
        sats: utxo.valueSats.toInt(),
        confirmations: utxo.confirmations,
        denialId: utxo.hasDenialInfo() ? utxo.denialInfo.id.toInt() : null,
        hops: utxo.hasDenialInfo() ? utxo.denialInfo.hopsCompleted : 0,
      ),
  ];

  @override
  Future<void> createDenial(String txid, int vout, int hops, int delaySeconds) =>
      _bitwindow.bitwindowd.createDenial(txid: txid, vout: vout, numHops: hops, delaySeconds: delaySeconds);

  @override
  Future<String> send(String walletId, String address, int sats) async =>
      (await _orchestrator.wallet.sendTransaction(walletId: walletId, destinations: {address: sats})).txid;

  @override
  Future<RegtestMultisig> createMultisigGroup(String walletId, String name, int m, int n) async {
    final coinType = GetIt.I.get<BitcoinConfProvider>().usesMainnetParams ? "0'" : "1'";
    final used = <int>{};
    final keys = <MultisigKey>[];
    for (var i = 1; i <= n; i++) {
      final index = await _bitwindow.multisig.getNextAccountIndex(additionalUsedIndices: used.toList());
      used.add(index);
      final path = "m/84'/$coinType/$index'";
      final key = await _orchestrator.multisigLounge.deriveWalletKey(walletId: walletId, derivationPath: path);
      keys.add(
        MultisigKey(
          owner: 'Regtest key $i',
          xpub: key.xpub,
          derivationPath: path,
          fingerprint: key.fingerprint,
          originPath: key.originPath,
          isWallet: true,
        ),
      );
    }
    keys.sort((a, b) => a.xpub.compareTo(b.xpub));
    final id = multisigIdFor(keys);
    final bare = MultisigGroup(
      id: id,
      name: name,
      n: n,
      m: m,
      keys: keys,
      created: DateTime.now().millisecondsSinceEpoch,
    );
    final descriptors = await MultisigDescriptorBuilder.buildWatchOnlyDescriptors(bare);
    var group = bare.copyWith(
      descriptorReceive: descriptors.receive,
      descriptorChange: descriptors.change,
      watchWalletName: 'multisig_$id',
    );
    await _orchestrator.multisigLounge.syncGroup(group: multisigGroupToProto(group), walletId: walletId);
    final published = await _orchestrator.multisigLounge.publishGroup(
      group: multisigGroupToProto(group),
      walletId: walletId,
    );
    final address = await bitcoindRpcCall('getnewaddress', wallet: 'multisig_$id') as String;
    group = group.copyWith(
      txid: published.txid,
      addresses: {
        'receive': [AddressInfo(index: 0, address: address)],
        'change': [],
      },
      nextReceiveIndex: 1,
    );
    await MultisigStorage.saveGroups([group]);
    return (id: id, address: address, publishTxid: published.txid);
  }

  Future<MultisigGroup> _group(String groupId) async =>
      (await MultisigStorage.loadGroups()).firstWhere((g) => g.id == groupId);

  @override
  Future<int> multisigBalance(String walletId, String groupId) async {
    final group = await _group(groupId);
    final synced = await _orchestrator.multisigLounge.syncGroup(group: multisigGroupToProto(group), walletId: walletId);
    return synced.confirmedSats.toInt();
  }

  @override
  Future<String> spendMultisig(String walletId, String groupId, String address, int sats) async {
    final group = await _group(groupId);
    final proto = multisigGroupToProto(group);
    final lounge = _orchestrator.multisigLounge;
    final psbt = await lounge.createSpendPsbt(
      group: proto,
      walletId: walletId,
      destinations: [mlpb.SpendDestination(address: address, sats: Int64(sats))],
    );
    final signed = await lounge.signTransaction(psbtBase64: psbt.psbtBase64, group: proto, walletId: walletId);
    if (!signed.isComplete) {
      throw Exception('the wallet added ${signed.addedSignatures} of the ${group.m} signatures');
    }
    final txid = (await lounge.combineAndBroadcast(psbts: [signed.psbtBase64], group: proto)).txid;
    await MultisigStorage.restoreTransactionHistory(group);
    return txid;
  }

  @override
  Future<String> bitdriveStore(String text) async {
    final stored = await _bitwindow.bitdrive.storeFile(
      content: utf8.encode(text),
      filename: 'regtest-note.txt',
      mimeType: 'text/plain',
      feeSatPerVbyte: 1,
    );
    return stored.txid;
  }

  @override
  Future<String> bitdriveRead(String txid) async {
    final content = utf8.decode((await _bitwindow.bitdrive.retrieveContent(txid)).content);
    if (GetIt.I.isRegistered<BitDriveProvider>()) {
      unawaited(GetIt.I.get<BitDriveProvider>().scanForFiles());
    }
    return content;
  }

  ZSideRPC get _zside => GetIt.I.get<ZSideRPC>();

  @override
  Future<ZSidePools> zsidePools() async {
    final raw = await _zside.callRAW('balance') as Map<String, dynamic>;
    int sats(String key) => (raw[key] as num? ?? 0).toInt();
    return (
      shieldedSats: sats('total_shielded_sats'),
      transparentSats: sats('total_transparent_sats'),
      availableTransparentSats: sats('available_transparent_sats'),
    );
  }

  @override
  Future<String> zsideShield(int sats, int feeSats) async =>
      await _zside.callRAW('create_shield', [sats, feeSats]) as String;

  @override
  Future<String> zsideShieldedAddress() => _zside.getNewShieldedAddress();

  @override
  Future<String> zsideShieldedTransfer(String address, int sats, int feeSats) async =>
      await _zside.callRAW('create_shielded_transfer', [address, sats, feeSats]) as String;

  @override
  Future<String> zsideDeshield(int sats, int feeSats) async =>
      await _zside.callRAW('create_unshield', [sats, feeSats]) as String;

  @override
  Future<dynamic> truthcoin(String method, [List<dynamic>? params]) =>
      GetIt.I.get<TruthcoinRPC>().callRAW(method, params);

  @override
  Future<dynamic> bitnames(String method, [List<dynamic>? params]) =>
      GetIt.I.get<Bitnames2Live>().callRAW(method, params);

  @override
  Future<void> rememberBitName(String name) => HashNameMappingSetting().saveMapping(name);
}
