import 'package:auto_route/auto_route.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:truthcoin/providers/market_provider.dart';
import 'package:truthcoin/providers/price_history_provider.dart';
import 'package:truthcoin/providers/simulator_provider.dart';
import 'package:truthcoin/providers/voting_provider.dart';

import '../../sail_ui/test/modern_harness.dart' show FakeWalletReader;
import 'mocks/mock_truthcoin_rpc.dart';
import 'test_utils.dart';

/// Keeps the pages that the app opens.
class FakeNavigator implements ChainNavigator {
  final opened = <PageRouteInfo>[];

  @override
  Future<void> openTab(PageRouteInfo tab) async => opened.add(tab);

  @override
  Future<void> push(PageRouteInfo route) async => opened.add(route);

  @override
  Future<void> pop() async {}
}

const firstAddress = 'tb1qfirstaddress3f9a7c210';
const secondAddress = 'tb1qsecondaddress9b1ec4417';

Map<String, dynamic> _summary(String id, String title, int volume, {int outcomes = 2, String state = 'trading'}) => {
  'market_id': id,
  'title': title,
  'description': '',
  'outcome_count': outcomes,
  'state': state,
  'volume_sats': volume,
  'created_at_height': 1,
};

/// The markets of the design: Yes or No, an election, a yes or no with little volume, and a scale.
final marketSummaries = [
  _summary('market_001', 'Will the coin close above 200,000 in 2027?', 42000000),
  _summary('market_002', 'Who wins the 2028 election?', 110000000, outcomes: 3),
  _summary('market_003', 'Does slot 13 activate before June?', 8000000),
  _summary('market_004', 'Fee rate on 1 March', 2000000),
  _summary('market_005', 'Did the 2025 fork ship in time?', 1000000, state: 'ossified'),
];

Map<String, dynamic> marketDetail(
  String id,
  String title,
  List<(String, double, int)> outcomes, {
  String state = 'trading',
  String description = 'The market resolves Yes if the close on 31 December 2027 is above 200,000 dollars.',
  List<Map<String, dynamic>>? dimensions,
  String maker = firstAddress,
}) => {
  'market_id': id,
  'title': title,
  'description': description,
  'state': state,
  'market_maker': maker,
  'beta': 7.0,
  'trading_fee_rate': 0.005,
  'total_volume_sats': marketSummaries.firstWhere((market) => market['market_id'] == id)['volume_sats'],
  'created_at_height': 100,
  'liquidity': 0.05,
  'tags': ['bitcoin', 'price'],
  'dimensions': ?dimensions,
  'outcomes': [
    for (final (i, (label, price, volume)) in outcomes.indexed)
      {
        'outcome_index': i,
        'label': label,
        'price': price,
        'volume_sats': volume,
        'full_state_index': i,
        if (dimensions != null) 'coordinates': [i],
      },
  ],
};

final marketDetails = {
  'market_001': marketDetail('market_001', 'Will the coin close above 200,000 in 2027?', [
    ('No', 0.38, 11000000),
    ('Yes', 0.62, 31000000),
  ]),
  'market_002': marketDetail('market_002', 'Who wins the 2028 election?', [
    ('Party A', 0.41, 50000000),
    ('Party B', 0.35, 40000000),
    ('Party C', 0.24, 20000000),
  ], maker: secondAddress),
  'market_003': marketDetail('market_003', 'Does slot 13 activate before June?', [
    ('No', 0.22, 2000000),
    ('Yes', 0.78, 6000000),
  ], maker: 'tb1qsomebodyelse'),
  'market_004': marketDetail(
    'market_004',
    'Fee rate on 1 March',
    [('Lower', 0.6, 1000000), ('Higher', 0.4, 1000000)],
    maker: 'tb1qsomebodyelse',
    dimensions: [
      {
        'decision_id': 'd1',
        'name': 'Fee rate',
        'kind': {'type': 'scaled', 'min': 0, 'max': 10},
      },
    ],
  ),
  'market_005': marketDetail(
    'market_005',
    'Did the 2025 fork ship in time?',
    [('No', 0, 0), ('Yes', 1, 1000000)],
    state: 'ossified',
    maker: 'tb1qsomebodyelse',
  ),
};

Map<String, dynamic> position(String market, int index, String name, int shares, double average, double price) => {
  'market_id': market,
  'outcome_index': index,
  'outcome_name': name,
  'shares': shares,
  'avg_purchase_price': average,
  'current_price': price,
  'current_value': shares * price,
  'unrealized_pnl': shares * (price - average),
  'cost_basis': shares * average,
};

Map<String, dynamic> holdings(String address, List<Map<String, dynamic>> positions) => {
  'address': address,
  'total_value': positions.fold<double>(0, (sum, position) => sum + (position['current_value'] as double)),
  'total_cost_basis': positions.fold<double>(0, (sum, position) => sum + (position['cost_basis'] as double)),
  'total_unrealized_pnl': 0.0,
  'active_markets': positions.length,
  'last_updated_height': 100,
  'positions': positions,
};

/// A price line that climbs to [last] over six days.
List<Map<String, dynamic>> priceSteps(double last) => [
  for (final (i, step) in const [0.16, 0.14, 0.18, 0.12, 0.11, 0.07, 0.08, 0.04, 0.05, 0.02, 0.03, -0.01, 0.0].indexed)
    {
      'height': 80 + i,
      'timestamp': DateTime.now().subtract(Duration(hours: (12 - i) * 12)).millisecondsSinceEpoch ~/ 1000,
      'prices': [1 - last + step, last - step],
    },
];

/// Registers the providers of the module on a node with the markets of the design.
Future<({TestTruthcoinRPC rpc, FakeNavigator navigator})> registerTruthcoinFakes() async {
  await GetIt.I.reset();
  final rpc = TestTruthcoinRPC()
    ..walletAddresses = [firstAddress, secondAddress]
    ..marketListResponse = marketSummaries
    ..marketGetById = {...marketDetails}
    ..marketPriceHistoryById = {'market_001': priceSteps(0.62)}
    ..marketBuyResponse = {
      'cost_sats': 64,
      'trading_fee_sats': 1,
      'new_price': 0.64,
      'txid': 'buy_txid',
    }
    ..marketPositionsByAddress = {
      firstAddress: holdings(firstAddress, [
        position('market_001', 1, 'Yes', 4200, 0.54, 0.62),
        position('market_003', 1, 'Yes', 900, 0.7, 0.78),
      ]),
      secondAddress: holdings(secondAddress, []),
    };
  final navigator = FakeNavigator();
  GetIt.I
    ..registerSingleton<Logger>(Logger(level: Level.off))
    ..registerSingleton<SidechainRPC>(rpc)
    ..registerSingleton<TruthcoinRPC>(rpc)
    ..registerSingleton<BitcoindConnection>(MockBitcoindConnection())
    ..registerSingleton<ChainNavigator>(navigator)
    ..registerSingleton<WalletReaderProvider>(FakeWalletReader())
    ..registerSingleton<MarketProvider>(MarketProvider())
    ..registerSingleton<PriceHistoryProvider>(PriceHistoryProvider())
    ..registerSingleton<VotingProvider>(VotingProvider())
    ..registerSingleton<SimulatorProvider>(SimulatorProvider());
  final balance = SidechainBalanceProvider(sidechain: rpc);
  GetIt.I.registerSingleton<SidechainBalanceProvider>(balance);
  await balance.fetch();
  await registerTestDependencies();
  return (rpc: rpc, navigator: navigator);
}

Map<String, dynamic> _decision(String id, String header, [Object type = 'Binary']) => {
  'decision_id_hex': id,
  'header': header,
  'is_standard': true,
  'decision_type': type,
};

Map<String, dynamic> votingPeriod(
  int id,
  String status,
  List<Map<String, dynamic>> decisions, {
  Map<String, double>? outcomes,
}) => {
  'period_id': id,
  'status': status,
  'end_time': DateTime.now().add(const Duration(days: 2, hours: 4, minutes: 30)).millisecondsSinceEpoch ~/ 1000,
  'decisions': decisions,
  'stats': {'total_voters': 14, 'active_voters': 9, 'total_votes': 36, 'participation_rate': 0.64},
  if (outcomes != null) 'consensus': {'outcomes': outcomes},
};

final openDecisions = [
  _decision('d1', 'Did slot 9 pay out bundle 0412?'),
  _decision('d2', 'Coin close on 1 December', {
    'Scaled': {'min': 0, 'max': 500000, 'increment': 1},
  }),
  _decision('d3', 'Who won the final?', {
    'Category': {
      'options': ['Team A', 'Team B', 'Team C'],
    },
  }),
  _decision('d4', 'Did the fork activate?'),
];

/// Puts the voting of the design on [rpc]: period 41 is open, and period 40 is resolved with two answers.
void withVoting(TestTruthcoinRPC rpc) => rpc
  ..slotStatusResponse = {'is_period_testing': false, 'blocks_per_period': 100, 'current_period': 41}
  ..voterAddressesResponse = [
    {'address': firstAddress, 'votecoin_balance': 1200},
    {'address': secondAddress, 'votecoin_balance': 300},
  ]
  ..voteVoterResponse = {
    'address': firstAddress,
    'votecoin_balance': 1200,
    'total_votes': 12,
    'periods_active': 3,
    'is_active': true,
  }
  ..votePeriodById = {
    41: votingPeriod(41, 'Active', openDecisions),
    40: votingPeriod(
      40,
      'Resolved',
      [_decision('p1', 'Did the bill pass?'), _decision('p2', 'Did it rain in Paris?')],
      outcomes: {'p1': 1, 'p2': 0},
    ),
  }
  ..voteListResponse = [
    for (final id in ['p1', 'p2'])
      {'voter_address': firstAddress, 'decision_id': id, 'vote_value': 1.0, 'period_id': 40, 'block_height': 90},
  ];
