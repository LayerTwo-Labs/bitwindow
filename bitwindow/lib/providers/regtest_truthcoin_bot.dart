import 'dart:math';

import 'package:sail_ui/sail_ui.dart';

/// Calls one Truthcoin RPC method with positional params.
typedef TruthcoinCall = Future<dynamic> Function(String method, [List<dynamic>? params]);

/// Acts as the users of a regtest Truthcoin: creates markets, trades toward a
/// drifting belief per market, and votes with the market prices.
class TruthcoinBot {
  static const coinSats = 1000000;
  static const coinCount = 10;
  static const minGap = 0.02;
  static const topics = [
    'BTC close above {n}k USD at period end',
    'Fed cut rates at the next meeting',
    'Rain in {city} on the last Friday',
    'Home team win the {city} derby',
    'A new all-time high in the S&P 500',
    'Drivechain activation signalled by {n}% of blocks',
    '{city} mayor re-elected',
    'Mempool clear below 2 sat/vB',
    'Gold above {n}00 USD per ounce',
    'A spacecraft land on the Moon',
    '{city} host the next summit',
  ];
  static const cities = ['Austin', 'Lisbon', 'Tokyo', 'Lagos', 'Denver', 'Oslo', 'Lima', 'Seoul'];
  static const categories = {
    'Which chain ships its next upgrade first?': ['Thunder', 'BitNames', 'Truthcoin', 'zSide'],
    'Who wins the regtest league?': ['Reds', 'Blues', 'Greens'],
    'Where does the next conference land?': ['Austin', 'Lisbon', 'Tokyo', 'Lagos'],
  };

  TruthcoinBot({required this.rpc, required this.report, Random? random}) : _random = random ?? Random();

  final TruthcoinCall rpc;
  final void Function(String text, {bool error}) report;
  final Random _random;

  final Map<String, List<double>> _beliefs = {};
  final Set<int> _seen = {};
  final Set<int> _sealed = {};

  /// One round of activity, for the block mined next.
  Future<void> tick() async {
    await _step('split coins', _splitCoins);
    await _step('reveal', _reveal);
    await _step('vote', _vote);
    var markets = <Map<String, dynamic>>[];
    await _step('list markets', () async => markets = await _trading());
    if (markets.isEmpty || _random.nextDouble() < 0.35) {
      await _step('create market', _createMarket);
    }
    if (markets.isEmpty) {
      return;
    }
    for (var i = 1 + _random.nextInt(3); i > 0; i--) {
      await _step('trade', () => _trade(_pick(markets)));
    }
    if (_random.nextDouble() < 0.1) {
      await _step('add liquidity', () => _addLiquidity(markets));
    }
  }

  Future<void> _step(String name, Future<void> Function() run) async {
    try {
      await run();
    } catch (e) {
      report('Could not $name: ${extractConnectException(e).replaceFirst('Exception: ', '')}', error: true);
    }
  }

  T _pick<T>(List<T> items) => items[_random.nextInt(items.length)];

  double _gauss() => sqrt(-2 * log(1 - _random.nextDouble())) * cos(2 * pi * _random.nextDouble());

  String _headline() =>
      '${_pick(topics).replaceAll('{n}', '${(1 + _random.nextInt(9)) * 10}').replaceAll('{city}', _pick(cities))}?';

  Future<List<Map<String, dynamic>>> _trading() async => [
    for (final m in await rpc('market_list') as List<dynamic>)
      if (m['state'] == 'trading') m as Map<String, dynamic>,
  ];

  Future<int> _available() async => ((await rpc('balance'))['available_sats'] as num).toInt();

  /// Keeps several confirmed coins, so one block can hold several of the bot's transactions.
  Future<void> _splitCoins() async {
    final utxos = await rpc('get_wallet_utxos') as List<dynamic>;
    final coins = utxos.where((u) => ((u['output']?['content']?['Value'] ?? 0) as num) >= coinSats).length;
    if (coins >= coinCount ~/ 2 || await _available() < coinSats * (coinCount + 1)) {
      return;
    }
    final dests = {for (var i = 0; i < coinCount; i++) await rpc('get_new_address') as String: coinSats};
    await rpc('create_transfer_many', [dests, null]);
    report('Split the balance into $coinCount coins');
  }

  Future<int?> _claimPeriod() async {
    final current = ((await rpc('decision_status'))['current_period'] as num).toInt();
    final open = [
      for (final p in await rpc('list_open_periods_with_pricing') as List<dynamic>)
        if ((p['period_index'] as num) > current &&
            (p['slots_available_by_tier'] as List<dynamic>).fold<num>(0, (a, b) => a + (b as num)) > 0)
          (p['period_index'] as num).toInt(),
    ];
    return open.isEmpty ? null : _pick(open.take(3).toList());
  }

  Map<String, dynamic> _dimension(int period) {
    final dim = <String, dynamic>{'type': 'new', 'period_index': period};
    final roll = _random.nextDouble();
    if (roll < 0.6) {
      return dim..addAll({'decision_type': 'binary', 'header': _headline()});
    }
    if (roll < 0.8) {
      final header = _pick(categories.keys.toList());
      return dim..addAll({'decision_type': 'category', 'header': header, 'option_labels': categories[header]});
    }
    return dim..addAll({
      'decision_type': 'scaled',
      'header': 'How many blocks will ${_pick(cities)} mine this period?',
      'min': 0.0,
      'max': 100.0,
      'increment': 1.0,
    });
  }

  Future<void> _createMarket() async {
    final period = await _claimPeriod();
    if (period == null) {
      return;
    }
    final dims = [_dimension(period)];
    if (dims.first['decision_type'] == 'binary' && _random.nextDouble() < 0.3) {
      dims.add({'type': 'new', 'period_index': period, 'decision_type': 'binary', 'header': _headline()});
    }
    final title = dims.map((d) => d['header']).join(' / ');
    await rpc('market_create', [
      {
        'title': title,
        'description': 'Created by the regtest activity script.',
        'dimensions': dims,
        'beta': _pick([20000.0, 50000.0, 100000.0, 200000.0]),
        'trading_fee': _pick([0.005, 0.01, 0.02]),
        'initial_liquidity': null,
        'tx_pow_hash_selector': null,
        'tx_pow_ordering': null,
        'tx_pow_difficulty': null,
        'fee_rate': null,
        'max_listing_fee_sats': null,
      },
    ]);
    report('Created market: $title');
  }

  /// The bot's own odds per outcome: a random walk, with a rare jump.
  List<double> _belief(String marketId, int outcomes) {
    final old = _beliefs[marketId];
    final weights = old == null || old.length != outcomes || _random.nextDouble() < 0.04
        ? [for (var i = 0; i < outcomes; i++) 0.05 - log(1 - _random.nextDouble())]
        : [for (final w in old) w * exp(0.08 * _gauss())];
    final total = weights.reduce((a, b) => a + b);
    return _beliefs[marketId] = [for (final w in weights) w / total];
  }

  /// The largest holding of each outcome: outcome to its address and shares.
  Future<Map<int, ({String address, int shares})>> _holdings(String marketId) async {
    final held = <int, ({String address, int shares})>{};
    for (final address in await rpc('get_wallet_addresses') as List<dynamic>) {
      final positions = (await rpc('market_positions', [address, marketId]))['positions'] as List<dynamic>;
      for (final pos in positions) {
        final outcome = (pos['outcome_index'] as num).toInt();
        final shares = (pos['shares'] as num).toInt();
        if (shares > (held[outcome]?.shares ?? 0)) {
          held[outcome] = (address: address as String, shares: shares);
        }
      }
    }
    return held;
  }

  /// Buys the outcome the belief rates above its price, and sells a held one it rates below.
  Future<void> _trade(Map<String, dynamic> summary) async {
    final marketId = summary['market_id'] as String;
    final market = await rpc('market_get', [marketId]) as Map<String, dynamic>;
    final outcomes = market['outcomes'] as List<dynamic>;
    final belief = _belief(marketId, outcomes.length);
    final gaps = {
      for (final (i, o) in outcomes.indexed) (o['outcome_index'] as num).toInt(): belief[i] - (o['price'] as num),
    };
    final held = await _holdings(marketId);
    final beta = (market['beta'] as num).toDouble();
    int size(double gap) => (gap.abs() * beta * (0.5 + _random.nextDouble())).round().clamp(200, 30000);

    final buy = gaps.keys.reduce((a, b) => gaps[a]! >= gaps[b]! ? a : b);
    final sells = held.keys.where((o) => (gaps[o] ?? 0) < -minGap);
    final sell = sells.isEmpty ? null : sells.reduce((a, b) => gaps[a]! <= gaps[b]! ? a : b);
    final deltas = <Map<String, int>>[];
    String? trader;
    if (sell != null && (gaps[buy]! <= minGap || _random.nextBool())) {
      trader = held[sell]!.address;
      deltas.add({'outcome_index': sell, 'shares': -min(held[sell]!.shares, size(gaps[sell]!))});
    }
    if (gaps[buy]! > minGap && (deltas.isEmpty || _random.nextBool())) {
      deltas.add({'outcome_index': buy, 'shares': size(gaps[buy]!)});
    }
    if (deltas.isEmpty) {
      deltas.add({'outcome_index': _pick(gaps.keys.toList()), 'shares': 200 + _random.nextInt(1800)});
    }

    final request = <String, dynamic>{
      'market_id': marketId,
      'deltas': deltas,
      'trader_address': trader,
      'max_cost': null,
      'dry_run': true,
    };
    final quote = await rpc('market_trade', [request]) as Map<String, dynamic>;
    final cost = (quote['net_cost_sats'] as num).toInt();
    if (cost > await _available() ~/ 20) {
      return;
    }
    await rpc('market_trade', [
      {...request, 'dry_run': false, 'max_cost': cost + max(cost.abs() ~/ 20, 100)},
    ]);
    final legs = [
      for (final d in deltas)
        '${d['shares']! < 0 ? 'sold' : 'bought'} ${d['shares']!.abs()} of outcome ${d['outcome_index']}',
    ].join(', ');
    final prices = (quote['new_prices'] as List<dynamic>).map((p) => (p as num).toStringAsFixed(2)).join(', ');
    report('${summary['title']}: $legs for $cost sats, prices now $prices');
  }

  /// Deepens the busiest of three markets.
  Future<void> _addLiquidity(List<Map<String, dynamic>> markets) async {
    final amount = _pick([100000, 250000, 500000]);
    final busy = markets.where((m) => (m['volume_sats'] as num) > 0).toList()..shuffle(_random);
    if (busy.isEmpty || amount > await _available() ~/ 20) {
      return;
    }
    final market = busy.take(3).reduce((a, b) => (a['volume_sats'] as num) >= (b['volume_sats'] as num) ? a : b);
    await rpc('market_amplify_beta', [
      {'market_id': market['market_id'], 'amount_sats': amount},
    ]);
    report('${market['title']}: added $amount sats of liquidity');
  }

  /// Per decision, the market's price of each of its states.
  Future<Map<String, Map<int, double>>> _marketOdds(Set<String> decisions) async {
    final odds = <String, Map<int, double>>{};
    final markets = (await rpc('market_list') as List<dynamic>)
      ..sort((a, b) => (b['volume_sats'] as num).compareTo(a['volume_sats'] as num));
    for (final summary in markets) {
      if (odds.length == decisions.length) {
        break;
      }
      final market = await rpc('market_get', [summary['market_id']]) as Map<String, dynamic>;
      for (final dim in market['dimensions'] as List<dynamic>) {
        final id = dim['decision_id'] as String;
        if (!decisions.contains(id) || odds.containsKey(id)) {
          continue;
        }
        final states = odds[id] = {};
        for (final outcome in market['outcomes'] as List<dynamic>) {
          final state = ((outcome['coordinates'] as List<dynamic>)[dim['dimension_index'] as int] as num).toInt();
          states[state] = (states[state] ?? 0) + (outcome['price'] as num);
        }
      }
    }
    return odds;
  }

  /// Seals one ballot per period: the market's favourite wins, and one vote in seven is an upset.
  Future<void> _vote() async {
    final period = await rpc('vote_period', [null]) as Map<String, dynamic>?;
    final decisions = (period?['decisions'] as List<dynamic>?) ?? [];
    if (period == null || decisions.isEmpty || !_seen.add((period['period_id'] as num).toInt())) {
      return;
    }
    final pid = (period['period_id'] as num).toInt();
    final odds = await _marketOdds({for (final d in decisions) d['decision_id_hex'] as String});
    final ballot = <Map<String, dynamic>>[];
    for (final decision in decisions) {
      final kind = decision['decision_type'];
      final states = _random.nextDouble() > 0.15 ? odds[decision['decision_id_hex']] : null;
      final top = states == null || states.isEmpty
          ? null
          : states.keys.reduce((a, b) => states[a]! >= states[b]! ? a : b);
      double value;
      if (kind is Map && kind['Scaled'] != null) {
        final lo = (kind['Scaled']['min'] as num).toDouble();
        final hi = (kind['Scaled']['max'] as num).toDouble();
        final step = (kind['Scaled']['increment'] as num).toDouble();
        final steps = ((hi - lo) / step).floor();
        final total = (states?[0] ?? 0) + (states?[1] ?? 0);
        value = states != null && states.length == 2 && total > 0
            ? lo + step * (steps * states[1]! / total).round()
            : lo + step * _random.nextInt(steps + 1);
      } else if (kind is Map && kind['Category'] != null) {
        final count = (kind['Category']['options'] as List<dynamic>).length;
        value = (top != null && top < count ? top : _random.nextInt(count)).toDouble();
      } else {
        value = top == 0 || top == 1 ? top!.toDouble() : (_random.nextDouble() < 0.6 ? 1 : 0);
      }
      ballot.add({'decision_id': decision['decision_id_hex'], 'vote_value': value});
    }
    await rpc('vote_submit', [ballot, null, null]);
    _sealed.add(pid);
    report('Sealed a ballot on ${ballot.length} decisions of period $pid');
  }

  /// Reveals each sealed ballot once its period closes, and drops it once the node can no longer count it.
  Future<void> _reveal() async {
    for (final pid in _sealed.toList()..sort()) {
      final period = await rpc('vote_period', [pid]) as Map<String, dynamic>?;
      final status = period?['status'];
      if (status == null || status == 'Resolved') {
        _sealed.remove(pid);
        report('Lost the vote of period $pid: the period resolved before the reveal', error: true);
        continue;
      }
      if (status != 'Closed') {
        continue;
      }
      try {
        await rpc('vote_reveal', [pid, null, null]);
      } catch (e) {
        final message = extractConnectException(e).replaceFirst('Exception: ', '');
        final lower = message.toLowerCase();
        if (lower.contains('not revealing')) {
          continue;
        }
        if (lower.contains('no sealed ballot')) {
          _sealed.remove(pid);
          report('Lost the vote of period $pid: the node has no sealed ballot', error: true);
          continue;
        }
        if (!lower.contains('already')) {
          report('Could not reveal the ballot of period $pid: $message', error: true);
          continue;
        }
      }
      _sealed.remove(pid);
      report('Revealed the ballot of period $pid');
    }
  }
}
