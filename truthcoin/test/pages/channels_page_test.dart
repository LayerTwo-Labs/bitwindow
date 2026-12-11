import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sidechain_core/providers/balance_provider.dart';
import 'package:sidechain_core/rpcs/bitcoind_connection.dart';
import 'package:sidechain_core/rpcs/rpc_sidechain.dart';
import 'package:sidechain_core/rpcs/truthcoin_rpc.dart';
import 'package:truthcoin/models/channel.dart';
import 'package:truthcoin/pages/tabs/channels_page.dart';
import 'package:truthcoin/providers/market_provider.dart';
import 'package:truthcoin/providers/price_history_provider.dart';

import '../fixtures/test_data.dart';
import '../mocks/mock_truthcoin_rpc.dart';
import '../test_utils.dart';

List<Map<String, dynamic>> split(int mySats, int myYes, int theirSats, int theirYes) => [
  {
    'sats': mySats,
    'shares': [myYes, 0],
  },
  {
    'sats': theirSats,
    'shares': [theirYes, 0],
  },
];

Map<String, dynamic> state(int number, List<Map<String, dynamic>> balances, {String type = 'Update'}) => {
  'channel_id': 'c1',
  'number': number,
  'type': type,
  'balances': balances,
};

Map<String, dynamic> signedBy(String signer, Map<String, dynamic> state) => {
  'state': state,
  'authorization': {'signature': 'sig_$signer'},
};

/// A channel between tb1qme (15,000 sats) and tb1qthem (1,000 shares of the first outcome).
Map<String, dynamic> channel({
  Map<String, dynamic>? pending,
  Map<String, dynamic> record = const {},
  Map<String, dynamic>? agreed,
}) => {
  'channel_id': 'c1',
  'party': 'tb1qme',
  'channel': {
    'market_id': 'market_001',
    'parties': ['tb1qme', 'tb1qthem'],
    'window': 144,
    'step_fee_sats': 10,
    'reserve_sats': 1000,
    'opening': split(15000, 0, 0, 1000),
    'pending': pending,
  },
  'record': {'signed': [], 'held': [], 'signed_close': false, 'posted': false, 'restored': false, ...record},
  'agreed': agreed,
  'window_end': pending == null ? null : 500,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestTruthcoinRPC rpc;

  setUp(() async {
    await GetIt.I.reset();
    rpc = TestTruthcoinRPC();
    rpc.walletAddresses = ['tb1qme'];
    rpc.marketListResponse = TestData.sampleMarketList;
    rpc.marketGetResponse = TestData.sampleMarketDetail;
    rpc.channelListMineResponse = {
      'channels': [channel()],
      'pending_opens': [],
    };

    GetIt.I.registerLazySingleton<SidechainRPC>(() => rpc);
    GetIt.I.registerLazySingleton<TruthcoinRPC>(() => rpc);
    GetIt.I.registerLazySingleton<BitcoindConnection>(() => MockBitcoindConnection());
    GetIt.I.registerLazySingleton<Logger>(() => Logger(level: Level.off));
    GetIt.I.registerLazySingleton<MarketProvider>(() => MarketProvider());
    GetIt.I.registerLazySingleton<PriceHistoryProvider>(() => PriceHistoryProvider());
    final balance = SidechainBalanceProvider(sidechain: rpc);
    GetIt.I.registerLazySingleton<SidechainBalanceProvider>(() => balance);
    await balance.fetch();
  });

  Future<ChannelsViewModel> loaded() async {
    final model = ChannelsViewModel();
    await model.load();
    return model;
  }

  void paste(ChannelsViewModel model, ChannelMessage message) {
    model.inboxController.text = message.encode();
    model.onInboxChanged();
  }

  group('ChannelsPage', () {
    testWidgets('lists a channel with both sides and a trade form', (tester) async {
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();

      expect(find.text('Open'), findsWidgets);
      expect(find.textContaining('15,000 sats'), findsWidgets);
      expect(find.text('Propose trade'), findsOneWidget);
      expect(find.text('Close together'), findsOneWidget);
    });

    testWidgets('no channel shows the way to open one', (tester) async {
      rpc.channelListMineResponse = {'channels': [], 'pending_opens': []};
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();

      expect(find.text('No channel yet'), findsOneWidget);
      expect(find.text('Open channel'), findsWidgets);
    });

    testWidgets('a load failure shows the error', (tester) async {
      rpc.shouldThrowOnChannel = true;
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to load the channels'), findsOneWidget);
    });

    testWidgets('a restored record offers no trade', (tester) async {
      rpc.channelListMineResponse = {
        'channels': [
          channel(record: {'restored': true}),
        ],
        'pending_opens': [],
      };
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();

      expect(find.text('Restored record'), findsOneWidget);
      expect(find.text('Propose trade'), findsNothing);
    });

    testWidgets('the post of the other party can be accepted', (tester) async {
      rpc.channelListMineResponse = {
        'channels': [
          channel(pending: {'number': 1, 'balances': split(15000, 0, 0, 1000), 'poster': 'One', 'height': 350}),
        ],
        'pending_opens': [],
      };
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();

      expect(find.text('Closing'), findsWidgets);
      await tester.ensureVisible(find.text('Accept and pay out now'));
      await tester.tap(find.text('Accept and pay out now'));
      await tester.pumpAndSettle();
      expect(rpc.lastChannelClose, {'channel_id': 'c1', 'closer': 'tb1qme', 'state': null, 'accept': true});
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('ChannelsViewModel', () {
    test('reads the two sides of a channel', () async {
      final model = await loaded();
      final own = model.selected!;

      expect(own.status, ChannelStatus.open);
      expect(own.otherParty, 'tb1qthem');
      expect(own.mine!.sats, 15000);
      expect(own.theirs!.shares, [1000, 0]);
      expect(model.mySats, 15000);
      model.dispose();
    });

    test('a buy proposes the trade and writes the offer signed', () async {
      rpc.channelProposeResponse = {
        'update': state(2, split(14700, 100, 300, 900)),
        'lock_in': state(3, split(14700, 100, 300, 900)),
      };
      final model = await loaded();
      model.sharesController.text = '100';
      model.satsController.text = '300';
      await model.propose(model.selected!);

      expect(rpc.lastChannelTrade, {'outcome_index': 0, 'shares': 100, 'sats': 300, 'fee_payer': 'tb1qme'});
      final offer = ChannelMessage.decode(model.outbox!)!;
      expect(offer.kind, ChannelMessageKind.propose);
      expect(offer.map('update')!['authorization'], {'signature': 'sig_tb1qme'});
      expect(offer.map('lock_in')!['number'], 3);
      model.dispose();
    });

    test('a sell turns the trade around', () async {
      final model = await loaded();
      model.setBuying(false);
      model.setFeeOnMe(false);
      model.sharesController.text = '50';
      model.satsController.text = '200';
      await model.propose(model.selected!);

      expect(rpc.lastChannelTrade, {'outcome_index': 0, 'shares': -50, 'sats': -200, 'fee_payer': 'tb1qthem'});
      model.dispose();
    });

    testWidgets('an offer shows what changes, and accepting signs both states', (tester) async {
      await tester.pumpSailPage(const SizedBox());
      final model = await loaded();
      final next = split(14700, 100, 300, 900);
      paste(
        model,
        ChannelMessage(ChannelMessageKind.propose, 'c1', {
          'update': signedBy('tb1qthem', state(2, next)),
          'lock_in': state(3, next),
        }),
      );

      expect(model.inboxError, isNull);
      expect(model.review!.title, 'They offer a trade');
      expect(model.review!.rows.map((row) => row.$2), containsAll(['+100 shares', '−300 sats']));

      await model.acceptMessage(tester.element(find.byType(SizedBox).first));
      expect(rpc.channelStored.single['authorization'], {'signature': 'sig_tb1qthem'});
      final answer = ChannelMessage.decode(model.outbox!)!;
      expect(answer.kind, ChannelMessageKind.accept);
      expect(answer.map('update')!['state']['number'], 2);
      expect(answer.map('lock_in')!['state']['number'], 3);
      expect(model.inboxController.text, isEmpty);
      model.dispose();
    });

    test('an offer whose lock-in differs is refused', () async {
      final model = await loaded();
      paste(
        model,
        ChannelMessage(ChannelMessageKind.propose, 'c1', {
          'update': signedBy('tb1qthem', state(2, split(14700, 100, 300, 900))),
          'lock_in': state(3, split(1000, 100, 14000, 900)),
        }),
      );

      expect(model.review, isNull);
      expect(model.inboxError, 'The two halves of the offer do not match.');
      model.dispose();
    });

    test('an answer to a trade this wallet did not offer is refused', () async {
      final model = await loaded();
      final next = split(1000, 0, 14000, 1000);
      paste(
        model,
        ChannelMessage(ChannelMessageKind.accept, 'c1', {
          'update': signedBy('tb1qthem', state(2, next)),
          'lock_in': signedBy('tb1qthem', state(3, next)),
        }),
      );

      expect(model.review, isNull);
      expect(model.inboxError, 'This answers a trade you did not offer.');
      model.dispose();
    });

    testWidgets('an answer to an offered trade stores both states and signs the lock-in', (tester) async {
      await tester.pumpSailPage(const SizedBox());
      final next = split(14700, 100, 300, 900);
      rpc.channelListMineResponse = {
        'channels': [
          channel(
            record: {
              'signed': [state(2, next)],
            },
          ),
        ],
        'pending_opens': [],
      };
      final model = await loaded();
      paste(
        model,
        ChannelMessage(ChannelMessageKind.accept, 'c1', {
          'update': signedBy('tb1qthem', state(2, next)),
          'lock_in': signedBy('tb1qthem', state(3, next)),
        }),
      );
      expect(model.review!.title, 'They accepted your trade');

      await model.acceptMessage(tester.element(find.byType(SizedBox).first));
      expect(rpc.channelStored.length, 2);
      final last = ChannelMessage.decode(model.outbox!)!;
      expect(last.kind, ChannelMessageKind.finish);
      expect(last.map('lock_in')!['authorization'], {'signature': 'sig_tb1qme'});
      model.dispose();
    });

    testWidgets('a signed close shows the payout and goes on chain', (tester) async {
      await tester.pumpSailPage(const SizedBox());
      final model = await loaded();
      paste(
        model,
        ChannelMessage(ChannelMessageKind.close, 'c1', {
          'state': signedBy('tb1qthem', state(1, split(15000, 0, 0, 1000), type: 'Close')),
        }),
      );
      expect(model.review!.action, 'Close and pay out');

      await model.acceptMessage(tester.element(find.byType(SizedBox).first));
      expect(rpc.lastChannelClose!['closer'], 'tb1qme');
      expect(rpc.lastChannelClose!['state']['state']['type'], 'Close');
      model.dispose();
      await tester.pump(const Duration(seconds: 10));
    });

    test('closing together signs a close of the latest state', () async {
      final model = await loaded();
      await model.closeTogether(model.selected!);

      final close = ChannelMessage.decode(model.outbox!)!;
      expect(close.kind, ChannelMessageKind.close);
      expect(close.map('state')!['state'], state(1, split(15000, 0, 0, 1000), type: 'Close'));
      model.dispose();
    });

    test('other text is no channel message', () async {
      final model = await loaded();
      model.inboxController.text = 'hello';
      model.onInboxChanged();
      expect(model.inboxError, 'This is no channel message.');

      paste(model, ChannelMessage(ChannelMessageKind.finish, 'other', {'lock_in': signedBy('x', state(3, []))}));
      expect(model.inboxError, 'This wallet has no record of that channel.');
      model.dispose();
    });
  });
}
