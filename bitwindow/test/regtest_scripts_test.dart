import 'dart:async';
import 'dart:math';

import 'package:bitwindow/pages/regtest_scripts_page.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:bitwindow/providers/regtest_scripts_provider.dart';
import 'package:connectrpc/connect.dart' show Code, ConnectException;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

/// A regtest chain with one enforcer and one sidechain node, simulated just enough for the scripts.
class _Chain implements RegtestScriptsBackend {
  final List<String> calls = [];
  final Set<int> active = {};
  int activateAfter = 7;
  int nodeDownAnswers = 0;
  String? nodeExit;
  int notReadyBids = 0;

  /// The BMM engine connects each won block before the script's ConnectBid, which then finds it held.
  bool engineConnects = false;
  int connects = 0;

  /// Templates after the withdrawal carry an empty utreexo root.
  bool emptyRootAfterWithdraw = false;
  Object? mineError;
  int mineErrorAt = -1;
  Completer<void>? mineGate;

  int _mines = 0;
  int? _proposedAt;
  bool _minedSinceBid = false;
  bool _bidOpen = false;
  int _height = 0;
  int _total = 0;
  int _available = 0;
  int _pendingDeposit = 0;
  int? _depositMinedAt;
  int? _withdrawnAtBmm;
  int _bmms = 0;
  int? _m3At;
  bool _pendingBundle = false;

  bool guestConfigured = true;
  int guestHeight = 0;
  String guestHash = 'g0';
  int _guestBlocks = 0;

  /// Relays that answer with a note and send nothing.
  int notedRelays = 0;
  BtcTip btcTip = (height: 0, hash: 'g0');
  BtcTip? _relayed;

  void _guestMine(int blocks) {
    guestHeight += blocks;
    _guestBlocks += blocks;
    guestHash = 'g$guestHeight-$_guestBlocks';
  }

  BtcGuest get _guest => (configured: guestConfigured, height: guestHeight, hash: guestHash);

  @override
  Future<BtcGuest> btcGuest() async => _guest;

  @override
  Future<BtcGuest> startBtcGuest() async {
    calls.add('guest start');
    return _guest;
  }

  @override
  Future<BtcGuest> mineBtcGuest(int blocks) async {
    calls.add('guest mine $blocks');
    _guestMine(blocks);
    return _guest;
  }

  @override
  Future<({BtcGuest guest, String oldTip})> reorgBtcGuest(int depth, int blocks) async {
    calls.add('guest reorg $depth $blocks');
    final old = guestHash;
    guestHeight -= depth;
    _guestMine(blocks);
    return (guest: _guest, oldTip: old);
  }

  @override
  Future<RelayBtcHeadersResult> relayBtcHeaders() async {
    calls.add('relay');
    if (notedRelays > 0) {
      notedRelays--;
      return RelayBtcHeadersResult(
        count: 0,
        sourceTipHeight: guestHeight,
        sourceTipHash: guestHash,
        note: 'BTC block ${btcTip.height + 1} is more than 2 h ahead of the ECX clock; mine an ECX block',
      );
    }
    if (_relayed != null) {
      return RelayBtcHeadersResult(
        pendingTxid: 'htx',
        count: 0,
        sourceTipHeight: guestHeight,
        sourceTipHash: guestHash,
      );
    }
    if (btcTip.hash == guestHash) {
      return RelayBtcHeadersResult(count: 0, sourceTipHeight: guestHeight, sourceTipHash: guestHash);
    }
    _relayed = (height: guestHeight, hash: guestHash);
    final first = min(btcTip.height, guestHeight - 1) + 1;
    return RelayBtcHeadersResult(
      txid: 'htx',
      count: guestHeight - first + 1,
      firstHeight: first,
      lastHeight: guestHeight,
      sourceTipHeight: guestHeight,
      sourceTipHash: guestHash,
    );
  }

  @override
  Future<BtcTip> btcHeaderTip() async => btcTip;

  Future<void> mine(String address, int blocks) async {
    calls.add('mine $blocks');
    // A bid is only valid in the single block mined right after it.
    expect(_bidOpen && blocks != 1, isFalse, reason: 'mined $blocks blocks on an open bid');
    _bidOpen = false;
    if (mineErrorAt == calls.where((c) => c.startsWith('mine')).length) {
      throw mineError!;
    }
    await mineGate?.future;
    _mines += blocks;
    _minedSinceBid = true;
    if (_proposedAt != null && _mines - _proposedAt! >= activateAfter) {
      active.add(_slot);
    }
    if (_pendingDeposit > 0 && _depositMinedAt == null) {
      _depositMinedAt = _mines;
    }
    if (_pendingBundle && _m3At == null) {
      _m3At = _mines;
    }
  }

  int _slot = 0;

  List<RegtestResetStep> resetSteps = [
    (message: 'Stopped bitcoind', error: ''),
    (message: 'Starting Bitcoin Core and the enforcer', error: ''),
  ];
  Object? resetError;
  Completer<void>? resetGate;
  int startingAnswers = 0;
  int coreHeight = 0;

  @override
  Stream<RegtestResetStep> resetRegtest() async* {
    calls.add('reset');
    if (resetError != null) {
      throw resetError!;
    }
    await resetGate?.future;
    yield* Stream.fromIterable(resetSteps);
  }

  @override
  Future<({int core, int enforcer})> chainHeights() async {
    calls.add('heights');
    if (startingAnswers > 0) {
      startingAnswers--;
      throw ConnectException(Code.unavailable, 'starting');
    }
    return (core: coreHeight, enforcer: 0);
  }

  @override
  Future<void> clearChainState() async => calls.add('clear');

  @override
  Future<void> setPolicies() async => calls.add('policies');

  @override
  Future<bool> isActive(int slot) async => active.contains(slot);

  @override
  Future<bool> hasLiveProposal(int slot) async => false;

  @override
  Future<void> propose(RegtestChain chain) async {
    calls.add('propose ${chain.slot}');
    _slot = chain.slot;
    _proposedAt = _mines;
  }

  @override
  Future<void> startNode(RegtestChain chain) async => calls.add('start ${chain.name}');

  @override
  Future<void> stopAutoBmm(RegtestChain chain) async => throw ConnectException(Code.notFound, 'not running');

  @override
  String? nodeExitError(RegtestChain chain) => nodeExit;

  @override
  Future<int> sidechainHeight(RegtestChain chain) async {
    if (nodeDownAnswers > 0) {
      nodeDownAnswers--;
      throw ConnectException(Code.unavailable, 'down');
    }
    return _height;
  }

  @override
  Future<RegtestBid> createBid(RegtestChain chain, int bidSats) async {
    if (notReadyBids > 0) {
      notReadyBids--;
      throw ConnectException(Code.failedPrecondition, 'not ready');
    }
    calls.add('bid');
    expect(_bidOpen, isFalse, reason: 'bid again before the last bid was mined');
    _bidOpen = true;
    _minedSinceBid = false;
    if (emptyRootAfterWithdraw && _withdrawnAtBmm != null) {
      return (criticalHash: 'c', blockJson: '{"header":{"roots":["empty","50d1"]},"body":{}}');
    }
    return (criticalHash: 'c', blockJson: '{"header":{"roots":["5de6"]},"body":{}}');
  }

  @override
  Future<BidConnect> connectBid(RegtestChain chain, RegtestBid bid) async {
    connects++;
    if (!_minedSinceBid) {
      return (connected: false, held: false);
    }
    _minedSinceBid = false;
    _height++;
    _bmms++;
    if (_relayed != null) {
      btcTip = _relayed!;
      _relayed = null;
    }
    if (_depositMinedAt != null && _pendingDeposit > 0) {
      _total += _pendingDeposit;
      _pendingDeposit = 0;
    }
    final matured = _depositMinedAt != null && _mines - _depositMinedAt! >= 50;
    if (matured) {
      _available = _total;
    }
    if (_withdrawnAtBmm != null && _bmms - _withdrawnAtBmm! >= 2) {
      _pendingBundle = true;
    }
    return (connected: !engineConnects, held: engineConnects);
  }

  @override
  Future<String> walletId() async => 'w';

  @override
  Future<String> sideAddress(RegtestChain chain) async => 'side';

  @override
  Future<String> deposit(String walletId, RegtestChain chain, String address, int sats, int feeSats) async {
    calls.add('deposit ${chain.slot} $address $sats $feeSats');
    _pendingDeposit = sats;
    return 'dtx';
  }

  @override
  Future<int> depositConfirmations(String walletId, RegtestChain chain, String txid) async =>
      _depositMinedAt == null ? 0 : 1;

  @override
  Future<SidechainBalance> balance(RegtestChain chain) async => (totalSats: _total, availableSats: _available);

  @override
  Future<String> mainAddress(String walletId) async {
    calls.add('address');
    return 'bcrt1qmain';
  }

  @override
  Future<void> withdraw(RegtestChain chain, String address, int sats) async {
    calls.add('withdraw ${chain.slot} $address $sats');
    _withdrawnAtBmm = _bmms;
  }

  @override
  Future<bool> hasPendingBundle(RegtestChain chain) async => _pendingBundle;

  @override
  Future<Map<String, String>> bundles(int slot) async {
    if (_m3At == null) {
      return {'old': 'succeeded'};
    }
    return {'old': 'succeeded', 'm6': _mines - _m3At! >= 6 ? 'succeeded' : 'pending'};
  }
}

class _SpyMiner extends RegtestMiningProvider {
  _SpyMiner(_Chain chain) : super(mine: chain.mine, address: () async => 'bcrt1qme');

  int rearmed = 0;

  @override
  void rearmBootstrap() {
    rearmed++;
    super.rearmBootstrap();
  }
}

(RegtestScriptsProvider, RegtestMiningProvider) _setup(_Chain chain) {
  final miner = RegtestMiningProvider(mine: chain.mine, address: () async => 'bcrt1qme');
  final scripts = RegtestScriptsProvider(backend: chain, miner: miner, sleep: (_) async {});
  return (scripts, miner);
}

List<String> _log(RegtestScriptsProvider scripts) => scripts.log.map((l) => l.text).toList();

void main() {
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
  });

  test('Reset Environment comes first', () {
    expect(RegtestScript.values.first, RegtestScript.resetEnvironment);
    expect(RegtestScript.resetEnvironment.title, 'Reset Environment');
  });

  test('Reset Environment resets, waits for block 0, then mines 101 blocks to the wallet', () async {
    final chain = _Chain()..startingAnswers = 2;
    final (scripts, miner) = _setup(chain);
    final progress = <double>[];
    scripts.addListener(() => progress.add(scripts.progress));

    await scripts.run(RegtestScript.resetEnvironment);

    expect(scripts.status[RegtestScript.resetEnvironment], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls, [
      'reset',
      'clear',
      'heights',
      'heights',
      'heights',
      'address',
      ...List.filled(5, 'mine 20'),
      'mine 1',
      'clear',
    ]);
    expect(miner.blocksFound, 101);
    expect(progress, containsAllInOrder([20 / 101, 1.0]));
    expect(
      _log(scripts),
      containsAllInOrder([
        'Reset Environment: started',
        'Stopped bitcoind',
        'Starting Bitcoin Core and the enforcer',
        'Waiting for Bitcoin Core and the enforcer',
        'Bitcoin Core and the enforcer are at block 0',
        'The wallet is ready on the new chain',
        'Mined 101 blocks',
        'Reset Environment: done',
      ]),
    );
    expect(miner.held, isFalse);
  });

  test('Reset Environment reports every failed step and mines nothing', () async {
    final chain = _Chain()
      ..resetSteps = [
        (message: 'Stopped bitcoind', error: ''),
        (message: 'Could not delete /r/blocks', error: 'permission denied'),
        (message: 'Could not start enforcer', error: 'start failed, see its log'),
      ];
    final (scripts, miner) = _setup(chain);

    await scripts.run(RegtestScript.resetEnvironment);

    expect(scripts.status[RegtestScript.resetEnvironment], ScriptStatus.failed);
    expect(chain.calls, ['reset']);
    final errors = scripts.log.where((l) => l.error).map((l) => l.text).toList();
    expect(errors, [
      'Could not delete /r/blocks: permission denied',
      'Could not start enforcer: start failed, see its log',
      'Reset Environment failed: Could not delete /r/blocks, and 1 more steps',
    ]);
    expect(miner.held, isFalse);
  });

  test('Reset Environment fails when the backend refuses it', () async {
    final chain = _Chain()
      ..resetError = ConnectException(Code.failedPrecondition, 'a regtest reset runs only on regtest, not on signet');
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.resetEnvironment);

    expect(scripts.status[RegtestScript.resetEnvironment], ScriptStatus.failed);
    expect(chain.calls, ['reset']);
    expect(_log(scripts).last, contains('runs only on regtest'));
  });

  test('a Reset Environment cancelled during the reset leaves the 101 blocks to the bootstrap', () async {
    final chain = _Chain()..resetGate = Completer();
    final miner = _SpyMiner(chain);
    final scripts = RegtestScriptsProvider(backend: chain, miner: miner, sleep: (_) async {});

    final run = scripts.run(RegtestScript.resetEnvironment);
    await pumpEventQueue();
    scripts.cancel();
    chain.resetGate!.complete();
    await run;

    expect(scripts.status[RegtestScript.resetEnvironment], ScriptStatus.idle);
    expect(chain.calls.where((c) => c.startsWith('mine')), isEmpty);
    expect(miner.rearmed, 1);
    expect(miner.held, isFalse);
  });

  test('Reset Environment mines nothing on a chain that is not at block 0', () async {
    final chain = _Chain()..coreHeight = 5000;
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.resetEnvironment);

    expect(scripts.status[RegtestScript.resetEnvironment], ScriptStatus.failed);
    expect(chain.calls.where((c) => c.startsWith('mine')), isEmpty);
    expect(_log(scripts).last, contains('the chain is at block 5000, not 0'));
  });

  test('Mine 5000 Blocks mines 50 chunks of 100 with progress', () async {
    final chain = _Chain();
    final (scripts, miner) = _setup(chain);
    final progress = <double>[];
    scripts.addListener(() => progress.add(scripts.progress));

    await scripts.run(RegtestScript.mine5000);

    expect(chain.calls, List.filled(50, 'mine 100'));
    expect(scripts.status[RegtestScript.mine5000], ScriptStatus.done);
    expect(progress, containsAllInOrder([0.02, 0.5, 1.0]));
    expect(miner.blocksFound, 5000);
    expect(miner.held, isFalse);
    expect(miner.mining, isFalse);
  });

  test('Mine 5000 Blocks stops at the first error', () async {
    final chain = _Chain()
      ..mineErrorAt = 3
      ..mineError = Exception('resource exhausted');
    final (scripts, miner) = _setup(chain);

    await scripts.run(RegtestScript.mine5000);

    expect(chain.calls, List.filled(3, 'mine 100'));
    expect(scripts.status[RegtestScript.mine5000], ScriptStatus.failed);
    expect(scripts.log.last.error, isTrue);
    expect(scripts.log.last.text, contains('resource exhausted'));
    expect(miner.held, isFalse);
  });

  test('Activate Thunder proposes, activates, deposits, matures and withdraws', () async {
    final chain = _Chain()
      ..nodeDownAnswers = 2
      ..notReadyBids = 2;
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.activateThunder);

    expect(scripts.status[RegtestScript.activateThunder], ScriptStatus.done, reason: _log(scripts).join('\n'));
    final calls = chain.calls;
    expect(
      calls,
      containsAllInOrder([
        'start thunder',
        'policies',
        'propose 9',
        'bid',
        'deposit 9 side 21000000 1000000',
        'mine 1',
        'bid',
        'mine 50',
        'bid',
        'withdraw 9 bcrt1qmain 18000000',
        'bid',
      ]),
    );
    final proposed = calls.indexOf('propose 9');
    expect(calls.sublist(proposed + 1, proposed + 8), List.filled(7, 'mine 1'));
    expect(calls[proposed + 8], 'bid');
    expect(
      _log(scripts),
      containsAllInOrder([
        'Proposing Thunder in slot 9',
        'Mined 7 blocks: Thunder is active',
        'Deposited 0.21 BTC to Thunder (dtx)',
        'Mined 50 blocks so the deposit matures',
        'Requested a withdrawal of 0.18 BTC to bcrt1qmain',
        'Thunder built a withdrawal bundle',
        'Bundle m6 is on the mainchain; voting on it',
        'Withdrawal paid: 0.18 BTC to bcrt1qmain',
      ]),
    );
    // The final BMM records the payout on the sidechain.
    expect(calls.last, 'mine 1');
    expect(calls[calls.length - 2], 'bid');
  });

  test('a block the BMM engine connected first counts as connected', () async {
    final chain = _Chain()..engineConnects = true;
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.activateThunder);

    expect(scripts.status[RegtestScript.activateThunder], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(_log(scripts), isNot(contains('Thunder did not connect its BMM block; bidding again')));
    // One ConnectBid per bid: a held block is not polled again.
    expect(chain.connects, chain.calls.where((c) => c == 'bid').length);
  });

  test('a template with an empty utreexo root fails at once instead of waiting to connect', () async {
    final chain = _Chain()..emptyRootAfterWithdraw = true;
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.activateThunder);

    expect(scripts.status[RegtestScript.activateThunder], ScriptStatus.failed);
    expect(_log(scripts).last, contains('empty utreexo root'));
    expect(chain.calls.last, 'bid');
  });

  test('a node that keeps exiting fails the script with its error instead of waiting', () async {
    final chain = _Chain()
      ..nodeDownAnswers = 1000
      ..nodeExit = 'thunder exited with code 1: missing sidechain tip';
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.activateThunder);

    expect(scripts.status[RegtestScript.activateThunder], ScriptStatus.failed);
    expect(_log(scripts).last, contains('missing sidechain tip'));
    expect(chain.nodeDownAnswers, 1000 - RegtestScriptsProvider.nodeExitPolls);
  });

  test('hasEmptyRoot reads the header roots only', () {
    expect(RegtestScriptsProvider.hasEmptyRoot('{"header":{"roots":["empty","50d1"]},"body":{}}'), isTrue);
    expect(RegtestScriptsProvider.hasEmptyRoot('{"header":{"roots":["50d1"]},"body":{"memo":"empty"}}'), isFalse);
    expect(RegtestScriptsProvider.hasEmptyRoot('{"header":{"roots":[]}}'), isFalse);
  });

  test('Activate CoinShift runs the Thunder steps in slot 15', () async {
    final chain = _Chain();
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.activateCoinShift);

    expect(scripts.status[RegtestScript.activateCoinShift], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls, contains('propose 15'));
    expect(chain.calls, contains('deposit 15 side 21000000 1000000'));
    expect(chain.calls, contains('mine 50'));
    expect(chain.calls, contains('withdraw 15 bcrt1qmain 18000000'));
  });

  test('Activate CoinShift starts the BTC guest, tops it up to 10 and relays until CoinShift follows it', () async {
    final chain = _Chain()..notedRelays = 1;
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.activateCoinShift);

    expect(scripts.status[RegtestScript.activateCoinShift], ScriptStatus.done, reason: _log(scripts).join('\n'));
    final calls = chain.calls;
    expect(
      calls,
      containsAllInOrder([
        'guest start',
        'guest mine 10',
        'start coinshift',
        'propose 15',
        'withdraw 15 bcrt1qmain 18000000',
        'mine 1',
        'relay',
        'bid',
        'mine 1',
        'relay',
        'bid',
        'mine 1',
      ]),
    );
    final withdrawn = calls.indexOf('withdraw 15 bcrt1qmain 18000000');
    expect(calls.skip(withdrawn).where((c) => c == 'relay'), hasLength(2), reason: 'a relay on each BMM');
    expect(chain.btcTip, (height: 10, hash: chain.guestHash));
    expect(
      _log(scripts),
      containsAllInOrder([
        'Starting the BTC guest chain',
        'BTC guest is at block 10',
        'BTC block 1 is more than 2 h ahead of the ECX clock; mine an ECX block',
        'Relayed 10 BTC headers (1–10) in htx',
        'CoinShift follows BTC block 10 (${chain.guestHash})',
      ]),
    );
  });

  test('Activate CoinShift with no BTC guest skips the header chain and still succeeds', () async {
    final chain = _Chain()..guestConfigured = false;
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.activateCoinShift);

    expect(scripts.status[RegtestScript.activateCoinShift], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls.where((c) => c.startsWith('guest') || c == 'relay'), isEmpty);
    expect(_log(scripts), contains('BTC guest not configured; skipping the BTC header chain'));
  });

  _Chain followingChain() {
    final chain = _Chain()
      ..active.add(15)
      .._guestMine(10);
    chain.btcTip = (height: chain.guestHeight, hash: chain.guestHash);
    return chain;
  }

  test('BTC Guest: Mine & Relay mines 6 guest blocks, relays them and BMMs them in', () async {
    final chain = followingChain();
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.btcGuestMine);

    expect(scripts.status[RegtestScript.btcGuestMine], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls, ['guest start', 'start coinshift', 'guest mine 6', 'mine 1', 'relay', 'bid', 'mine 1']);
    expect(chain.btcTip.height, 16);
    expect(
      _log(scripts),
      containsAllInOrder([
        'Mined 6 BTC guest blocks: the guest is at block 16',
        'Relayed 6 BTC headers (11–16) in htx',
        'CoinShift follows BTC block 16 (${chain.guestHash})',
      ]),
    );
  });

  test('BTC Guest: Reorg replaces 2 guest blocks with 3 and CoinShift follows the heavier branch', () async {
    final chain = followingChain();
    final old = chain.guestHash;
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.btcGuestReorg);

    expect(scripts.status[RegtestScript.btcGuestReorg], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(
      chain.calls,
      containsAllInOrder(['guest start', 'start coinshift', 'guest reorg 2 3', 'mine 1', 'relay', 'bid']),
    );
    expect(chain.btcTip, (height: 11, hash: chain.guestHash));
    expect(chain.btcTip.hash, isNot(old));
    expect(
      _log(scripts),
      containsAllInOrder([
        'BTC guest replaced $old with a heavier branch at 11',
        'CoinShift follows BTC block 11 (${chain.guestHash})',
        'CoinShift reorged to the heavier BTC branch',
      ]),
    );
  });

  test('a relay that never lands fails after 3 BMMs', () async {
    final chain = followingChain()..notedRelays = 1000;
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.btcGuestMine);

    expect(scripts.status[RegtestScript.btcGuestMine], ScriptStatus.failed);
    expect(chain.calls.where((c) => c == 'relay'), hasLength(RegtestScriptsProvider.relayMaxBmms));
    expect(chain.calls.where((c) => c == 'bid'), hasLength(RegtestScriptsProvider.relayMaxBmms));
    expect(_log(scripts).last, contains('CoinShift did not reach BTC block 16'));
  });

  test('the BTC guest scripts need an active CoinShift and a BTC guest', () async {
    for (final script in [RegtestScript.btcGuestMine, RegtestScript.btcGuestReorg]) {
      final inactive = _Chain();
      final (scripts, _) = _setup(inactive);
      await scripts.run(script);
      expect(scripts.status[script], ScriptStatus.failed);
      expect(_log(scripts).last, contains('Run Activate CoinShift first'));
      expect(inactive.calls, isEmpty);

      final noGuest = followingChain()..guestConfigured = false;
      final (again, _) = _setup(noGuest);
      await again.run(script);
      expect(again.status[script], ScriptStatus.failed);
      expect(_log(again).last, contains('BTC guest not configured'));
      expect(noGuest.calls, isEmpty);
    }
  });

  test('Reset Environment reports the BTC guest at block 0', () async {
    final chain = _Chain();
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.resetEnvironment);

    expect(scripts.status[RegtestScript.resetEnvironment], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(
      _log(scripts),
      containsAllInOrder(['Bitcoin Core and the enforcer are at block 0', 'The BTC guest chain is at block 0']),
    );
  });

  test('an active slot is not proposed again', () async {
    final chain = _Chain()..active.add(9);
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.activateThunder);

    expect(scripts.status[RegtestScript.activateThunder], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls.where((c) => c.startsWith('propose')), isEmpty);
    expect(chain.calls.indexOf('bid'), chain.calls.indexOf('policies') + 1);
    expect(_log(scripts), contains('Thunder is already active in slot 9'));
  });

  test('cancel stops between steps and the lock keeps other mining out meanwhile', () async {
    final chain = _Chain()..mineGate = Completer();
    final (scripts, miner) = _setup(chain);
    miner.setAutoMine(true);

    final run = scripts.run(RegtestScript.mine5000);
    await pumpEventQueue();
    expect(scripts.busy, isTrue);
    expect(miner.held, isTrue);
    expect(miner.autoMine, isFalse);

    await miner.mineOne();
    expect(chain.calls, ['mine 100']);

    scripts.cancel();
    expect(scripts.cancelling, isTrue);
    chain.mineGate!.complete();
    await run;

    expect(chain.calls, ['mine 100']);
    expect(scripts.status[RegtestScript.mine5000], ScriptStatus.idle);
    expect(_log(scripts).last, 'Mine 5000 Blocks: cancelled');
    expect(miner.held, isFalse);

    await miner.mineOne();
    expect(chain.calls, ['mine 100', 'mine 1']);
  });

  test('a script waits for a block already in flight before it mines', () async {
    final chain = _Chain()..mineGate = Completer();
    final (scripts, miner) = _setup(chain);

    final manual = miner.mineOne();
    final run = scripts.run(RegtestScript.mine5000);
    await pumpEventQueue();
    expect(chain.calls, ['mine 1']);

    chain.mineGate!.complete();
    await manual;
    await run;
    expect(chain.calls.first, 'mine 1');
    expect(chain.calls.skip(1), List.filled(50, 'mine 100'));
  });

  testWidgets('the page runs a script, disables Run meanwhile and shows the log', (tester) async {
    final chain = _Chain()..mineGate = Completer();
    final (scripts, _) = _setup(chain);
    GetIt.I.registerSingleton<RegtestScriptsProvider>(scripts);
    await tester.pumpSailPage(const RegtestScriptsView());

    for (final script in RegtestScript.values) {
      expect(find.text(script.title), findsOneWidget);
      expect(find.text(script.description), findsOneWidget);
    }
    SailButton button(String label) =>
        tester.widgetList<SailButton>(find.byType(SailButton)).firstWhere((b) => b.label == label);
    expect(
      tester.widgetList<SailButton>(find.byType(SailButton)).where((b) => b.label == 'Run'),
      hasLength(RegtestScript.values.length),
    );

    await tester.tap(
      find.byWidgetPredicate((w) => w is SailButton && w.label == 'Run').at(RegtestScript.mine5000.index),
    );
    await tester.pump();

    expect(button('Cancel').disabled, isFalse);
    expect(
      tester.widgetList<SailButton>(find.byType(SailButton)).where((b) => b.label == 'Run' && b.disabled),
      hasLength(RegtestScript.values.length - 1),
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('Mine 5000 Blocks: started'), findsOneWidget);

    await tester.tap(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Cancel'));
    chain.mineGate!.complete();
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('Mine 5000 Blocks: cancelled'), findsOneWidget);
    expect(
      tester.widgetList<SailButton>(find.byType(SailButton)).where((b) => b.label == 'Run' && !b.disabled),
      hasLength(RegtestScript.values.length),
    );
  });

  testWidgets('Reset Environment is the first row and runs only after the confirm', (tester) async {
    final chain = _Chain();
    final (scripts, _) = _setup(chain);
    GetIt.I.registerSingleton<RegtestScriptsProvider>(scripts);
    await tester.pumpSailPage(const RegtestScriptsView());

    final titles = RegtestScript.values.map((s) => tester.getTopLeft(find.text(s.title)).dy).toList();
    expect(titles.first, lessThan(titles.skip(1).reduce((a, b) => a < b ? a : b)));

    final reset = find.byWidgetPredicate((w) => w is SailButton && w.label == 'Run').first;
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(find.text('Reset the regtest environment?'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Reset the regtest environment?'), findsNothing);
    expect(chain.calls, isEmpty);
    expect(scripts.log, isEmpty);

    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Reset'));
    await tester.pumpAndSettle();
    expect(chain.calls.first, 'reset');
    expect(scripts.status[RegtestScript.resetEnvironment], ScriptStatus.done, reason: _log(scripts).join('\n'));
  });
}
