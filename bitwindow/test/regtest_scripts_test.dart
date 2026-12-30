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

  bool guestConfigured = true;
  int guestHeight = 0;
  String guestHash = 'g0';
  int _guestBlocks = 0;

  /// Relays that answer with a note and send nothing.
  int notedRelays = 0;
  BtcTip btcTip = (height: 0, hash: 'g0');
  BtcTip? _relayed;

  /// A Prove that never makes it into a block.
  bool dropProve = false;
  int? _offerAt;
  int? _reservedAt;
  bool _paid = false;
  int? _paidAt;
  bool _provePending = false;
  bool _proven = false;

  int get _confirmations => _proven && _paidAt != null ? btcTip.height - _paidAt! + 1 : 0;

  @override
  Future<SwapTxResult> createSwapOffer({required int escrowSats, required int btcSats, required int minConfs}) async {
    calls.add('swap offer $escrowSats $btcSats $minConfs');
    _offerAt = _bmms;
    return const SwapTxResult(txid: 'otx', id: 'o1:0');
  }

  @override
  Future<SwapTxResult> reserveSwapOffer(String offerId) async {
    calls.add('swap reserve $offerId');
    final burials = _bmms - (_offerAt ?? _bmms);
    if (burials < 3) {
      throw Exception('offer too new: wait ${3 - burials} more L2 blocks, or use rush');
    }
    _reservedAt = _bmms;
    return const SwapTxResult(txid: 'rtx', id: 'r1:0');
  }

  @override
  Future<SwapGuestTxResult> payFromBtcGuest(String resId) async {
    calls.add('swap pay $resId');
    final burials = _bmms - (_reservedAt ?? _bmms);
    if (burials < 3) {
      throw Exception('not safe to pay: wait ${3 - burials} more L2 blocks (or use rush)');
    }
    _paid = true;
    return const SwapGuestTxResult(txid: 'ptx', sats: 50000);
  }

  @override
  Future<SwapTxResult> proveSwapPayment(String resId, String btcTxid) async {
    calls.add('swap prove $resId $btcTxid');
    if (_paidAt == null || btcTip.height < _paidAt!) {
      throw Exception('BTC block not in CoinShift yet');
    }
    _provePending = !dropProve;
    return const SwapTxResult(txid: 'vtx', id: 'r1:0');
  }

  @override
  Future<SwapReservation?> swapReservation(String resId) async {
    final state = _confirmations >= 3 ? 'final' : (_proven ? 'proven' : 'reserved');
    return SwapReservation.fromJson({
      'id': resId,
      'state': state,
      'terms': {'btc_sats': 50000, 'min_confs': 3},
      if (_proven)
        'proof': {
          'btc_txid': 'ptx',
          'proven': true,
          'confirmations': _confirmations,
          'min_confs': 3,
          'final': _confirmations >= 3,
        },
    });
  }

  @override
  Future<SwapGuestTxResult> sweepToBtcGuest(String offerId) async {
    calls.add('swap sweep $offerId');
    if (_confirmations < 3) {
      throw Exception('nothing to sweep');
    }
    return const SwapGuestTxResult(txid: 'stx', sats: 49800);
  }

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
    if (_paid && _paidAt == null) {
      _paidAt = guestHeight + 1;
    }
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

  /// LTC relays left that relay 6 headers; then the LTC source is in sync.
  int ltcRelays = 1;

  @override
  Future<RelayBtcHeadersResult> relayLtcHeaders() async {
    calls.add('relay-ltc');
    if (ltcRelays-- > 0) {
      return const RelayBtcHeadersResult(
        txid: 'ltx',
        count: 6,
        firstHeight: 3233665,
        lastHeight: 3233670,
        sourceTipHeight: 3233670,
        sourceTipHash: '',
      );
    }
    return const RelayBtcHeadersResult(count: 0, sourceTipHeight: 3233670, sourceTipHash: '');
  }

  /// BCH relays left that relay 42 headers; then the Electrum server is in sync.
  int bchRelays = 1;

  @override
  Future<RelayBtcHeadersResult> relayBchHeaders() async {
    calls.add('relay-bch');
    if (bchRelays-- > 0) {
      return const RelayBtcHeadersResult(
        txid: 'btx',
        count: 42,
        firstHeight: 983809,
        lastHeight: 983850,
        sourceTipHeight: 983850,
        sourceTipHash: '',
      );
    }
    return const RelayBtcHeadersResult(count: 0, sourceTipHeight: 983850, sourceTipHash: '');
  }

  /// XMR relays left that relay 100 headers; then the monerod is in sync.
  int xmrRelays = 2;

  @override
  Future<RelayBtcHeadersResult> relayXmrHeaders() async {
    calls.add('relay-xmr');
    final round = 2 - xmrRelays;
    if (xmrRelays-- > 0) {
      return RelayBtcHeadersResult(
        txid: 'xtx$round',
        count: 100,
        firstHeight: 3832544 + 100 * round,
        lastHeight: 3832643 + 100 * round,
        sourceTipHeight: 3832743,
        sourceTipHash: '',
      );
    }
    return const RelayBtcHeadersResult(count: 0, sourceTipHeight: 3832743, sourceTipHash: '');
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
    if (_denied != null && _hops < 3) {
      _hops++;
    }
    if (_groupFunding > 0) {
      _groupSats += _groupFunding;
      _groupFunding = 0;
    }
  }

  List<RegtestCoin> coinList = [
    (txid: 'small', vout: 0, sats: 1000, confirmations: 200, denialId: null, hops: 0),
    (txid: 'young', vout: 0, sats: 900000000, confirmations: 5, denialId: null, hops: 0),
    (txid: 'big', vout: 1, sats: 5000000000, confirmations: 150, denialId: null, hops: 0),
  ];
  String? _denied;
  int _hops = 0;
  int _groupFunding = 0;
  int _groupSats = 0;
  final Map<String, String> _drive = {};

  @override
  Future<List<RegtestCoin>> coins(String walletId) async => [
    for (final c in coinList) c,
    if (_denied != null) (txid: 'hop$_hops', vout: 0, sats: 4999990000, confirmations: 1, denialId: 7, hops: _hops),
  ];

  @override
  Future<void> createDenial(String txid, int vout, int hops, int delaySeconds) async {
    calls.add('deny $txid:$vout $hops $delaySeconds');
    _denied = '$txid:$vout';
    coinList = [
      for (final c in coinList)
        if (c.txid == txid)
          (txid: c.txid, vout: c.vout, sats: c.sats, confirmations: c.confirmations, denialId: 7, hops: 0)
        else
          c,
    ];
  }

  @override
  Future<String> send(String walletId, String address, int sats) async {
    calls.add('send $address $sats');
    if (address == 'bcrt1qgroup') {
      _groupFunding = sats;
    }
    return 'ftx';
  }

  @override
  Future<RegtestMultisig> createMultisigGroup(String walletId, String name, int m, int n) async {
    calls.add('multisig $m of $n');
    return (id: 'abc123', address: 'bcrt1qgroup', publishTxid: 'ptx');
  }

  @override
  Future<int> multisigBalance(String walletId, String groupId) async => _groupSats;

  @override
  Future<String> spendMultisig(String walletId, String groupId, String address, int sats) async {
    calls.add('multisig spend $groupId $address $sats');
    return 'stx';
  }

  @override
  Future<String> bitdriveStore(String text) async {
    calls.add('bitdrive store');
    _drive['btx'] = text;
    return 'btx';
  }

  @override
  Future<String> bitdriveRead(String txid) async => _drive[txid] ?? '';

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
    if (_provePending) {
      _provePending = false;
      _proven = true;
    }
    if (_depositMinedAt != null && _pendingDeposit > 0) {
      _total += _pendingDeposit;
      _pendingDeposit = 0;
    }
    final matured = _depositMinedAt != null && _mines - _depositMinedAt! >= 50;
    if (matured) {
      _available = _total;
    }
    for (final tx in _zsideMempool) {
      tx();
    }
    _zsideMempool.clear();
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

  /// Reservations by name, with the BMM count they were made at.
  final Map<String, int> reserved = {};
  final Set<String> registered = {};
  final List<String> remembered = [];

  @override
  Future<dynamic> bitnames(String method, [List<dynamic>? params]) async {
    calls.add('bitnames $method');
    switch (method) {
      case 'bitname_id':
        final name = params![0] as String;
        return registered.contains(name) ? registered.toList().indexOf(name) : null;
      case 'reserve_bitname':
        reserved[params![0] as String] = _bmms;
        return 'reserve-${params[0]}';
      case 'register_bitname':
        final name = params![0] as String;
        final at = reserved[name];
        if (at == null || _bmms <= at) {
          throw Exception('no mature reservation for $name');
        }
        if ((params[1] as Map).containsKey('xpubkey')) {
          throw Exception('BitNames II takes the owner key in control, not the payload');
        }
        registered.add(name);
        return {'status': 'sent', 'txid': 'register-$name'};
    }
    throw Exception('unknown BitNames method $method');
  }

  @override
  Future<void> rememberBitName(String name) async => remembered.add(name);

  int _shielded = 0;
  int? _noteAt;
  final List<void Function()> _zsideMempool = [];

  /// A note too new to spend, as thunder-orchard refuses it.
  void _spendNote() {
    if (_noteAt != null && _bmms - _noteAt! < RegtestScriptsProvider.zsideAnchorDepth) {
      throw Exception('the note is not anchored yet');
    }
  }

  void _zsideTx(String call, int shielded, int fee) {
    calls.add(call);
    _zsideMempool.add(() {
      _shielded += shielded;
      _total -= fee;
      _available -= fee;
      _noteAt = _bmms;
    });
  }

  @override
  Future<ZSidePools> zsidePools() async =>
      (shieldedSats: _shielded, transparentSats: _total - _shielded, availableTransparentSats: _available - _shielded);

  @override
  Future<String> zsideShield(int sats, int feeSats) async {
    if (_available - _shielded < sats + feeSats) {
      throw Exception('not enough funds');
    }
    _zsideTx('zside shield $sats $feeSats', sats, feeSats);
    return 'ztx';
  }

  @override
  Future<String> zsideShieldedAddress() async => 'zs1new';

  @override
  Future<String> zsideShieldedTransfer(String address, int sats, int feeSats) async {
    _spendNote();
    _zsideTx('zside send $address $sats $feeSats', -feeSats, feeSats);
    return 'ztx';
  }

  @override
  Future<String> zsideDeshield(int sats, int feeSats) async {
    _spendNote();
    _zsideTx('zside deshield $sats $feeSats', -sats - feeSats, feeSats);
    return 'ztx';
  }
}

/// A Truthcoin node that prices every outcome as its markets were given.
class _Truthcoin {
  final List<String> calls = [];
  final List<Map<String, dynamic>> markets = [];
  final List<Map<String, dynamic>> trades = [];
  final List<List<dynamic>> ballots = [];
  final List<int> reveals = [];
  Map<String, dynamic>? period;
  String periodStatus = 'Active';
  String? revealError;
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
        if (params?.first == null) {
          return period;
        }
        return {'period_id': params!.first, 'status': periodStatus};
      case 'vote_submit':
        ballots.add(params!.first as List<dynamic>);
        return 'tx';
      case 'vote_reveal':
        if (periodStatus != 'Closed') {
          throw Exception('Voting period ${params!.first} is not revealing');
        }
        if (revealError != null) {
          throw Exception(revealError);
        }
        reveals.add(params!.first as int);
        return 'tx';
      case 'market_amplify_beta':
        return 'tx';
    }
    throw StateError('unexpected $method');
  }
}

/// A node with one binary decision to vote on in period 4.
_Truthcoin _sealingNode() => _Truthcoin()
  ..addMarket('binary', [0.2, 0.8])
  ..period = {
    'period_id': 4,
    'decisions': [
      {'decision_id_hex': 'binary', 'decision_type': 'Binary'},
    ],
  };

/// A bot on the node, with what it reports and the errors it reports.
(TruthcoinBot, List<String>, List<String>) _bot(_Truthcoin node) {
  final said = <String>[];
  final errors = <String>[];
  final bot = TruthcoinBot(
    rpc: node.call,
    report: (text, {error = false}) => (error ? errors : said).add(text),
    random: _Middle(),
  );
  return (bot, said, errors);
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
  final scripts = RegtestScriptsProvider(backend: chain, miner: miner, sleep: (_) async {}, random: Random(1));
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

  test('every tab starts with Reset Environment, and a chain tab then with its Activate script', () {
    for (final tab in RegtestTab.values) {
      expect(RegtestScript.inTab(tab).first, RegtestScript.resetEnvironment, reason: tab.title);
    }
    expect(
      {for (final tab in RegtestTab.values.skip(1)) tab: RegtestScript.inTab(tab)[1].title},
      {
        RegtestTab.thunder: 'Activate Thunder',
        RegtestTab.zside: 'Activate ZSide',
        RegtestTab.bitnames: 'Activate BitNames II',
        RegtestTab.truthcoin: 'Activate Truthcoin',
        RegtestTab.coinshift: 'Activate CoinShift',
      },
    );
    for (final tab in RegtestTab.values.skip(1)) {
      expect(RegtestScript.inTab(tab)[2].title, 'Find a Block', reason: tab.title);
      expect(RegtestScript.inTab(tab)[2].description, 'Use Blind Merged Mining to find an L2 block.');
      expect(RegtestScript.inTab(tab)[3].title, 'Round Trip', reason: tab.title);
    }
    expect(
      {for (final tab in RegtestTab.values) ...RegtestScript.inTab(tab)},
      RegtestScript.values.toSet(),
      reason: 'every script has a tab',
    );
  });

  test('Continuous Blocks sets the miner to 20 seconds and points at its auto-mine box', () async {
    final chain = _Chain();
    final (scripts, miner) = _setup(chain);

    await scripts.run(RegtestScript.continuousBlocks);

    expect(scripts.status[RegtestScript.continuousBlocks], ScriptStatus.done);
    expect(miner.intervalSeconds, 20);
    expect(miner.autoMinePointed, 1);
    expect(miner.autoMine, isFalse, reason: 'the user starts it');
    expect(chain.calls, isEmpty);
    expect(
      _log(scripts),
      contains('More > Mining is set to find a block every 20 seconds; turn on the switch to start'),
    );
  });

  test('Deniability denies the largest mature coin and mines until its 3 hops are done', () async {
    final chain = _Chain();
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.deniability);

    expect(scripts.status[RegtestScript.deniability], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls.first, 'deny big:1 3 10');
    expect(chain.calls.where((c) => c == 'mine 1'), hasLength(3));
    expect(_log(scripts), containsAllInOrder(['Hop 1 of 3 done', 'Hop 3 of 3 done']));
  });

  test('Deniability fails when no coin is mature', () async {
    final chain = _Chain()..coinList = [];
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.deniability);

    expect(scripts.status[RegtestScript.deniability], ScriptStatus.failed);
    expect(chain.calls, isEmpty);
  });

  test('Multisig Lounge makes a 2-of-3 group, funds it, and spends back', () async {
    final chain = _Chain();
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.multisigLounge);

    expect(scripts.status[RegtestScript.multisigLounge], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(
      chain.calls,
      containsAllInOrder([
        'multisig 2 of 3',
        'send bcrt1qgroup 100000000',
        'mine 1',
        'multisig spend abc123 bcrt1qmain 50000000',
        'mine 1',
      ]),
    );
  });

  test('BitDrive stores a note, mines it, and reads it back', () async {
    final chain = _Chain();
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.bitDrive);

    expect(scripts.status[RegtestScript.bitDrive], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls, ['bitdrive store', 'mine 1']);
    expect(_log(scripts), contains('Read the note back from the chain; see More > BitDrive'));
  });

  test('Classic names its own menus and its box', () async {
    SailApp.activeStyle = SailThemeStyle.classic;
    addTearDown(() => SailApp.activeStyle = null);
    final (scripts, _) = _setup(_Chain());

    await scripts.run(RegtestScript.bitDrive);
    await scripts.run(RegtestScript.continuousBlocks);

    expect(
      _log(scripts),
      containsAll([
        'Read the note back from the chain; see Send/Receive > BitDrive',
        'Network > Mining is set to find a block every 20 seconds; tick the box to start',
      ]),
    );
  });

  test('Activate ZSide, BitNames II and Truthcoin each deposit and withdraw on their slot', () async {
    for (final (script, slot) in [
      (RegtestScript.activateZSide, 98),
      (RegtestScript.activateBitNames2, 3),
      (RegtestScript.activateTruthcoin, 13),
    ]) {
      final chain = _Chain();
      final (scripts, _) = _setup(chain);

      await scripts.run(script);

      expect(scripts.status[script], ScriptStatus.done, reason: _log(scripts).join('\n'));
      expect(
        chain.calls,
        containsAllInOrder([
          'propose $slot',
          'deposit $slot side 21000000 1000000',
          'withdraw $slot bcrt1qmain 18000000',
        ]),
      );
    }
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
    final scripts = RegtestScriptsProvider(backend: chain, miner: miner, sleep: (_) async {}, random: Random(1));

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
        'Deposited 0.21 ECX to Thunder (dtx)',
        'Mined 50 blocks so the deposit matures',
        'Requested a withdrawal of 0.18 ECX to bcrt1qmain',
        'Thunder built a withdrawal bundle',
        'Bundle m6 is on the mainchain; voting on it',
        'Withdrawal paid: 0.18 ECX to bcrt1qmain',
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

  test('Activate CoinShift starts the BTC guest, tops it up to 110 and relays until CoinShift follows it', () async {
    final chain = _Chain()..notedRelays = 1;
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.activateCoinShift);

    expect(scripts.status[RegtestScript.activateCoinShift], ScriptStatus.done, reason: _log(scripts).join('\n'));
    final calls = chain.calls;
    expect(
      calls,
      containsAllInOrder([
        'guest start',
        'guest mine 110',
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
    expect(chain.btcTip, (height: 110, hash: chain.guestHash));
    expect(
      _log(scripts),
      containsAllInOrder([
        'Starting the BTC guest chain',
        'BTC guest is at block 110',
        'BTC block 1 is more than 2 h ahead of the ECX clock; mine an ECX block',
        'Relayed 110 BTC headers (1–110) in htx',
        'CoinShift follows BTC block 110 (${chain.guestHash})',
      ]),
    );
  });

  test('Activate CoinShift with no BTC guest relays the real BTC, LTC, BCH and XMR headers', () async {
    final chain = _Chain()..guestConfigured = false;
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.activateCoinShift);

    expect(scripts.status[RegtestScript.activateCoinShift], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls.where((c) => c.startsWith('guest')), isEmpty);
    expect(chain.calls, containsAllInOrder(['relay', 'relay-ltc', 'relay-bch', 'relay-xmr']));
    expect(_log(scripts), contains('No BTC guest: CoinShift follows real headers'));
    expect(_log(scripts), contains('Relayed 6 LTC headers (3233665–3233670) in ltx'));
    expect(_log(scripts), contains('CoinShift follows LTC block 3233670'));
    expect(_log(scripts), contains('Relayed 42 BCH headers (983809–983850) in btx'));
    expect(_log(scripts), contains('CoinShift follows BCH block 983850'));
    // XMR catches up 100 headers an ECX block
    expect(
      _log(scripts),
      containsAllInOrder([
        'Relayed 100 XMR headers (3832544–3832643) in xtx0',
        'Relayed 100 XMR headers (3832644–3832743) in xtx1',
        'CoinShift follows XMR block 3832743',
      ]),
    );
    expect(chain.calls.where((c) => c == 'relay-xmr'), hasLength(2));
  });

  _Chain followingChain({int guest = 10}) {
    final chain = _Chain()
      ..active.add(15)
      .._guestMine(guest);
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
    for (final script in [
      RegtestScript.btcGuestMine,
      RegtestScript.btcGuestReorg,
      RegtestScript.coinShiftSwapRoundTrip,
    ]) {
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

  const bmm = ['bid', 'mine 1'];
  const follow = ['mine 1', 'relay', ...bmm];

  test('Swap Round Trip offers, reserves, pays, proves, waits until final and sweeps, in order', () async {
    final chain = followingChain(guest: 110);
    final (scripts, miner) = _setup(chain);

    await scripts.run(RegtestScript.coinShiftSwapRoundTrip);

    expect(scripts.status[RegtestScript.coinShiftSwapRoundTrip], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls, [
      'guest start',
      'start coinshift',
      'swap offer 100000 50000 3',
      ...bmm,
      ...bmm,
      ...bmm,
      'swap reserve o1:0',
      ...bmm,
      ...bmm,
      ...bmm,
      'swap pay r1:0',
      'guest mine 1',
      ...follow,
      'swap prove r1:0 ptx',
      ...bmm,
      'guest mine 2',
      ...follow,
      'swap sweep o1:0',
      'guest mine 1',
    ]);
    expect(
      _log(scripts),
      containsAllInOrder([
        'Offered 0.001 ECX for 0.0005 BTC: offer o1:0 (otx)',
        'Reserved the offer: reservation r1:0 (rtx)',
        'Paid 0.0005 BTC from the BTC guest wallet (ptx)',
        'Mined BTC guest block 111 with the payment',
        'CoinShift follows BTC block 111 (g111-111)',
        'Prove of r1:0 (vtx)',
        'Reservation r1:0: Proven (1 of 3 confirmations)',
        'Mined 2 BTC guest blocks: the guest is at block 113',
        'Reservation r1:0 is final: the payout is unlocked',
        'Swept 0.000498 BTC of offer o1:0 into the BTC guest wallet (stx)',
        'Mined BTC guest block 114 with the sweep',
        'CoinShift: Swap Round Trip: done',
      ]),
    );
    expect(miner.held, isFalse);
  });

  test('Swap Round Trip tops a short BTC guest up to 110 and relays it before the offer', () async {
    final chain = followingChain();
    final (scripts, _) = _setup(chain);

    await scripts.run(RegtestScript.coinShiftSwapRoundTrip);

    expect(scripts.status[RegtestScript.coinShiftSwapRoundTrip], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls.take(8), [
      'guest start',
      'start coinshift',
      'guest mine 100',
      ...follow,
      'swap offer 100000 50000 3',
    ]);
    expect(
      _log(scripts),
      containsAllInOrder([
        'Mined 100 BTC guest blocks: the guest is at block 110',
        'Relayed 100 BTC headers (11–110) in htx',
      ]),
    );
  });

  test('Swap Round Trip stops before the sweep when the Prove never lands', () async {
    final chain = followingChain(guest: 110)..dropProve = true;
    final (scripts, miner) = _setup(chain);

    await scripts.run(RegtestScript.coinShiftSwapRoundTrip);

    expect(scripts.status[RegtestScript.coinShiftSwapRoundTrip], ScriptStatus.failed);
    expect(_log(scripts).last, 'CoinShift: Swap Round Trip failed: reservation r1:0 is Reserved, not proven');
    expect(chain.calls.last, 'mine 1');
    expect(chain.calls.where((c) => c.startsWith('swap sweep') || c == 'guest mine 2'), isEmpty);
    expect(miner.held, isFalse);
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

  test('Round Trip deposits and withdraws on each chain, and uses none of its features', () async {
    for (final (script, slot) in [
      (RegtestScript.roundTripThunder, 9),
      (RegtestScript.roundTripZSide, 98),
      (RegtestScript.roundTripBitNames2, 3),
      (RegtestScript.roundTripTruthcoin, 13),
      (RegtestScript.roundTripCoinShift, 15),
    ]) {
      final chain = _Chain();
      final (scripts, miner) = _setup(chain);

      await scripts.run(script);

      expect(scripts.status[script], ScriptStatus.done, reason: _log(scripts).join('\n'));
      expect(chain.calls, contains('deposit $slot side 21000000 1000000'), reason: script.name);
      expect(chain.calls.where((c) => c.startsWith('withdraw')), hasLength(1), reason: script.name);
      expect(chain.calls.where((c) => c.startsWith('relay')), isEmpty, reason: 'no CoinShift header relay');
      expect(_log(scripts), contains('Withdrawal paid: 0.18 ECX to bcrt1qmain'), reason: script.name);
      expect(miner.held, isFalse);
    }
  });

  test('Find a Block activates the chain if needed, then BMMs one block each run', () async {
    final chain = _Chain();
    final (scripts, miner) = _setup(chain);

    await scripts.run(RegtestScript.findBlockThunder);
    expect(scripts.status[RegtestScript.findBlockThunder], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls, containsAllInOrder(['start thunder', 'propose 9', 'bid']));
    expect(_log(scripts), contains('Thunder is at height 1'));

    chain.calls.clear();
    await scripts.run(RegtestScript.findBlockThunder);
    expect(chain.calls.where((c) => c.startsWith('propose')), isEmpty, reason: 'the slot is active');
    expect(chain.calls.where((c) => c == 'bid'), hasLength(1));
    expect(_log(scripts), contains('Thunder is at height 2'));
    expect(miner.held, isFalse);
  });

  test('Register Two Names reserves, matures and registers the first two free names', () async {
    final chain = _Chain()..registered.add('alice');
    final (scripts, miner) = _setup(chain);

    await scripts.run(RegtestScript.registerTwoBitNames);

    expect(scripts.status[RegtestScript.registerTwoBitNames], ScriptStatus.done, reason: _log(scripts).join('\n'));
    expect(chain.calls, containsAllInOrder(['start bitnames2', 'policies', 'propose 3']));
    expect(chain.calls, contains('deposit 3 side 21000000 1000000'));
    expect(chain.remembered, ['bob', 'carol']);
    expect(chain.registered, hasLength(3));
    expect(_log(scripts), contains('bob and carol are registered'));
    expect(_log(scripts), contains('Registered bob with a paymail fee of 1000 sats (register-bob)'));
    expect(miner.held, isFalse);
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
    // A round may trade more than once before the cancel lands.
    expect(chain.node.trades.length, greaterThanOrEqualTo(3));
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
    final errors = <String>[];
    final bot = TruthcoinBot(
      rpc: node.call,
      report: (text, {error = false}) => (error ? errors : said).add(text),
      random: _Middle(),
    );

    await bot.tick();
    await bot.tick();

    expect(node.ballots, hasLength(1));
    expect(node.ballots.single.map((v) => v['vote_value']), [1.0, 2.0, 75.0, 1.0]);
    expect(said, contains('Sealed a ballot on 4 decisions of period 4'));
    expect(node.reveals, isEmpty);

    node.periodStatus = 'Closed';
    await bot.tick();

    expect(node.reveals, [4]);
    expect(said, contains('Revealed the ballot of period 4'));
    expect(errors, isEmpty);
  });

  test('the Truthcoin bot reports a reveal error and tries again in the next block', () async {
    final node = _sealingNode();
    final (bot, said, errors) = _bot(node);
    await bot.tick();
    node
      ..periodStatus = 'Closed'
      ..revealError = 'This wallet does not hold the sealed ballot for period 4';

    await bot.tick();
    await bot.tick();

    expect(errors, [
      'Could not reveal the ballot of period 4: This wallet does not hold the sealed ballot for period 4',
      'Could not reveal the ballot of period 4: This wallet does not hold the sealed ballot for period 4',
    ]);

    node.revealError = null;
    await bot.tick();

    expect(node.reveals, [4]);
    expect(said, contains('Revealed the ballot of period 4'));
  });

  test('the Truthcoin bot reports the vote of a resolved period as lost, one time', () async {
    final node = _sealingNode();
    final (bot, _, errors) = _bot(node);
    await bot.tick();
    node.periodStatus = 'Resolved';

    await bot.tick();
    await bot.tick();

    expect(errors, ['Lost the vote of period 4: the period resolved before the reveal']);
    expect(node.calls.where((c) => c == 'vote_reveal'), isEmpty);
  });

  test('the Truthcoin bot reports the vote as lost when the node has no sealed ballot', () async {
    final node = _sealingNode();
    final (bot, _, errors) = _bot(node);
    await bot.tick();
    node
      ..periodStatus = 'Closed'
      ..revealError = 'No sealed ballot for period 4';

    await bot.tick();
    await bot.tick();

    expect(errors, ['Lost the vote of period 4: the node has no sealed ballot']);
    expect(node.calls.where((c) => c == 'vote_reveal'), hasLength(1));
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

    final basic = RegtestScript.inTab(RegtestTab.basic);
    for (final script in basic) {
      expect(find.text(script.title), findsOneWidget);
      expect(find.text(script.description), findsOneWidget);
    }
    SailButton button(String label) =>
        tester.widgetList<SailButton>(find.byType(SailButton)).firstWhere((b) => b.label == label);
    expect(
      tester.widgetList<SailButton>(find.byType(SailButton)).where((b) => b.label == 'Run'),
      hasLength(basic.length),
    );

    await tester.tap(
      find.byWidgetPredicate((w) => w is SailButton && w.label == 'Run').at(basic.indexOf(RegtestScript.mine5000)),
    );
    await tester.pump();

    expect(button('Cancel').disabled, isFalse);
    expect(
      tester.widgetList<SailButton>(find.byType(SailButton)).where((b) => b.label == 'Run' && b.disabled),
      hasLength(basic.length - 1),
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
      hasLength(basic.length),
    );
  });

  testWidgets('Reset Environment is the first row and runs only after the confirm', (tester) async {
    final chain = _Chain();
    final (scripts, _) = _setup(chain);
    GetIt.I.registerSingleton<RegtestScriptsProvider>(scripts);
    await tester.pumpSailPage(const RegtestScriptsView());

    final titles = RegtestScript.inTab(
      RegtestTab.basic,
    ).map((s) => tester.getTopLeft(find.text(s.title)).dy).toList();
    expect(titles.first, lessThan(titles.skip(1).reduce((a, b) => a < b ? a : b)));

    final reset = find.byWidgetPredicate((w) => w is SailButton && w.label == 'Run').first;
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(find.text('Reset the Regtest Environment?'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Reset the Regtest Environment?'), findsNothing);
    expect(chain.calls, isEmpty);
    expect(scripts.log, isEmpty);

    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Reset'));
    await tester.pumpAndSettle();
    expect(chain.calls.first, 'reset');
    expect(scripts.status[RegtestScript.resetEnvironment], ScriptStatus.done, reason: _log(scripts).join('\n'));
  });

  test(
    'ZSide: Deposit, Shield, Deshield deposits, shields, pays a shielded address, deshields and withdraws',
    () async {
      final chain = _Chain();
      final (scripts, miner) = _setup(chain);

      await scripts.run(RegtestScript.zSideRoundTrip);

      expect(scripts.status[RegtestScript.zSideRoundTrip], ScriptStatus.done, reason: _log(scripts).join('\n'));
      expect(
        chain.calls,
        containsAllInOrder([
          'start zside',
          'propose 98',
          'deposit 98 side 21000000 1000000',
          'mine 50',
          'zside shield 10000000 1000',
          'zside send zs1new 1000000 1000',
          'zside deshield 2000000 1000',
          'withdraw 98 bcrt1qmain 5000000',
        ]),
      );
      expect(
        _log(scripts),
        containsAllInOrder([
          'Shielded 0.1 ECX (ztx)',
          'BMMed 3 blocks so the new note can be spent',
          'Sent 0.01 ECX to the new shielded address zs1new (ztx)',
          'Deshielded 0.02 ECX (ztx)',
          'Withdrawal paid: 0.05 ECX to bcrt1qmain',
          'ZSide holds 0.07998 ECX shielded and 0.12999 ECX transparent',
        ]),
      );
      expect(miner.held, isFalse);
    },
  );
}
