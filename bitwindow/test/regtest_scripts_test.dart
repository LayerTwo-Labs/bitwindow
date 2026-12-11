import 'dart:async';
import 'dart:math';

import 'package:bitwindow/pages/regtest_scripts_page.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:bitwindow/providers/regtest_scripts_provider.dart';
import 'package:bitwindow/providers/regtest_truthcoin_bot.dart';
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

  final node = _Truthcoin();

  @override
  Future<dynamic> truthcoin(String method, [List<dynamic>? params]) => node.call(method, params);
}

/// A Truthcoin node that prices every outcome as its markets were given.
class _Truthcoin {
  final List<String> calls = [];
  final List<Map<String, dynamic>> markets = [];
  final List<Map<String, dynamic>> trades = [];
  final List<List<dynamic>> ballots = [];
  Map<String, dynamic>? period;
  void Function()? onTrade;

  void addMarket(String decision, List<double> prices) => markets.add({
    'market_id': 'm${markets.length}',
    'title': 'Market ${markets.length}',
    'state': 'trading',
    'volume_sats': 1000,
    'beta': 50000.0,
    'dimensions': [
      {'dimension_index': 0, 'decision_id': decision},
    ],
    'outcomes': [
      for (final (i, price) in prices.indexed)
        {
          'outcome_index': i,
          'price': price,
          'coordinates': [i],
        },
    ],
  });

  Future<dynamic> call(String method, [List<dynamic>? params]) async {
    calls.add(method);
    switch (method) {
      case 'balance':
        return {'total_sats': 21000000, 'available_sats': 21000000};
      case 'get_wallet_utxos':
        return List.filled(10, {
          'output': {
            'content': {'Value': 2000000},
          },
        });
      case 'get_wallet_addresses':
        return ['addr'];
      case 'market_positions':
        return {'positions': []};
      case 'decision_status':
        return {'current_period': 1};
      case 'list_open_periods_with_pricing':
        return [
          {
            'period_index': 2,
            'slots_available_by_tier': [5],
          },
        ];
      case 'market_create':
        addMarket('d${markets.length}', [0.5, 0.5]);
        return {'market_id': markets.last['market_id']};
      case 'market_list':
        return markets;
      case 'market_get':
        return markets.firstWhere((m) => m['market_id'] == params!.first);
      case 'market_trade':
        final request = params!.first as Map<String, dynamic>;
        if (request['dry_run'] == false) {
          trades.add(request);
          onTrade?.call();
        }
        return {
          'net_cost_sats': 1000,
          'new_prices': [0.5, 0.5],
        };
      case 'vote_period':
        return period;
      case 'vote_submit':
        ballots.add(params!.first as List<dynamic>);
        return 'tx';
      case 'vote_reveal' || 'market_amplify_beta':
        return 'tx';
    }
    throw StateError('unexpected $method');
  }
}

/// Always rolls the middle, so no market is created and no vote is an upset.
class _Middle implements Random {
  @override
  bool nextBool() => true;
  @override
  double nextDouble() => 0.5;
  @override
  int nextInt(int max) => 0;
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

  test('Truthcoin Activity activates slot 13, deposits, then acts in every block until cancelled', () async {
    final chain = _Chain();
    final (scripts, miner) = _setup(chain);
    chain.node.onTrade = () {
      if (chain.node.trades.length == 3) {
        scripts.cancel();
      }
    };

    await scripts.run(RegtestScript.truthcoinActivity);

    expect(scripts.status[RegtestScript.truthcoinActivity], ScriptStatus.idle, reason: _log(scripts).join('\n'));
    expect(chain.calls, containsAllInOrder(['start truthcoin', 'policies', 'propose 13']));
    expect(chain.calls, contains('deposit 13 side 21000000 1000000'));
    expect(chain.calls, contains('mine 50'));
    expect(chain.calls.where((c) => c.startsWith('withdraw')), isEmpty);
    expect(chain.node.calls, contains('market_create'));
    expect(chain.node.trades, hasLength(3));
    expect(_log(scripts), contains('Truthcoin activity runs until you press Cancel'));
    expect(_log(scripts).last, 'Truthcoin Activity: cancelled');
    expect(_log(scripts).where((l) => l.startsWith('Could not')), isEmpty);
    expect(miner.held, isFalse);
  });

  test('Truthcoin Activity mines a block after each round', () async {
    final chain = _Chain();
    final (scripts, _) = _setup(chain);
    chain.node.onTrade = scripts.cancel;

    await scripts.run(RegtestScript.truthcoinActivity);

    final start = chain.calls.lastIndexOf('mine 50');
    final rounds = chain.node.calls.where((c) => c == 'vote_period').length;
    expect(chain.calls.skip(start).where((c) => c == 'bid'), hasLength(greaterThanOrEqualTo(rounds)));
  });

  test('the Truthcoin bot votes for the state its market prices highest', () async {
    final node = _Truthcoin()
      ..addMarket('binary', [0.2, 0.8])
      ..addMarket('category', [0.1, 0.2, 0.7])
      ..addMarket('scaled', [0.25, 0.75])
      ..period = {
        'period_id': 4,
        'decisions': [
          {'decision_id_hex': 'binary', 'decision_type': 'Binary'},
          {
            'decision_id_hex': 'category',
            'decision_type': {
              'Category': {
                'options': ['a', 'b', 'c'],
              },
            },
          },
          {
            'decision_id_hex': 'scaled',
            'decision_type': {
              'Scaled': {'min': 0.0, 'max': 100.0, 'increment': 1.0},
            },
          },
          {'decision_id_hex': 'unlisted', 'decision_type': 'Binary'},
        ],
      };
    final said = <String>[];
    final bot = TruthcoinBot(rpc: node.call, report: (text, {error = false}) => said.add(text), random: _Middle());

    await bot.tick();
    await bot.tick();

    expect(node.ballots, hasLength(1));
    expect(node.ballots.single.map((v) => v['vote_value']), [1.0, 2.0, 75.0, 1.0]);
    expect(said, contains('Sealed a ballot on 4 decisions of period 4'));
    expect(said, contains('Revealed the ballot of period 4'));
  });

  test('the Truthcoin bot sells nothing it does not hold and caps each buy', () async {
    final node = _Truthcoin()..addMarket('d', [0.01, 0.99]);
    final bot = TruthcoinBot(rpc: node.call, report: (text, {error = false}) {}, random: _Middle());

    await bot.tick();

    final deltas = node.trades.single['deltas'] as List<dynamic>;
    expect(deltas.single, {'outcome_index': 0, 'shares': 24500});
    expect(node.trades.single['trader_address'], isNull);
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
