import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/channel.dart';
import 'package:truthcoin/pages/tabs/channels_page.dart';
import 'package:truthcoin/providers/market_provider.dart';
import 'package:truthcoin/providers/price_history_provider.dart';
import 'package:truthcoin/widgets/open_channel_dialog.dart';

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

  /// A pressed button spins while its dialog is open, so the frames never settle.
  Future<void> spin(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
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

    Future<void> tapAccept(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Accept and pay out now'));
      await tester.tap(find.text('Accept and pay out now'));
      await spin(tester);
    }

    testWidgets('accept shows the posted split, and back sends nothing', (tester) async {
      rpc.channelListMineResponse = {
        'channels': [
          channel(pending: {'number': 1, 'balances': split(9000, 0, 6000, 1000), 'poster': 'One', 'height': 350}),
        ],
        'pending_opens': [],
      };
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();

      expect(find.text('Closing'), findsWidgets);
      await tapAccept(tester);
      expect(find.text('9,000 sats'), findsOneWidget);
      expect(find.textContaining('6,000 sats'), findsOneWidget);
      expect(find.textContaining('Do not accept it'), findsNothing);

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(rpc.lastChannelClose, isNull);

      await tapAccept(tester);
      await tester.tap(find.text('Confirm accept'));
      await tester.pumpAndSettle();
      expect(rpc.lastChannelClose, {'channel_id': 'c1', 'closer': 'tb1qme', 'state': null, 'accept': true});
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('accept of an old posted state shows a warning', (tester) async {
      rpc.channelListMineResponse = {
        'channels': [
          channel(
            agreed: state(3, split(14700, 100, 300, 900)),
            pending: {'number': 1, 'balances': split(15000, 0, 0, 1000), 'poster': 'One', 'height': 350},
          ),
        ],
        'pending_opens': [],
      };
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();

      await tapAccept(tester);
      expect(find.textContaining('They posted an old state. Do not accept it.'), findsOneWidget);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(rpc.lastChannelClose, isNull);
    });

    testWidgets('evidence hides the accept button', (tester) async {
      rpc.channelListMineResponse = {
        'channels': [
          channel(
            pending: {'number': 1, 'balances': split(15000, 0, 0, 1000), 'poster': 'One', 'height': 350},
            record: {
              'evidence': [
                signedBy('tb1qthem', state(2, split(14700, 100, 300, 900))),
                signedBy('tb1qthem', state(2, split(1000, 0, 14000, 1000))),
              ],
            },
          ),
        ],
        'pending_opens': [],
      };
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();

      expect(find.text('The other party broke the rules'), findsOneWidget);
      expect(find.text('Accept and pay out now'), findsNothing);
    });

    Future<void> fillOpening(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(SailButton, 'Open channel').first);
      await spin(tester);
      await tester.tap(find.text('Pick a live market'));
      await spin(tester);
      await tester.tap(find.text(TestData.sampleMarketList.first['title'] as String).last);
      await spin(tester);
      final fields = find.descendant(of: find.byType(OpenChannelDialog), matching: find.byType(TextField));
      await tester.enterText(fields.at(0), 'tb1qthem');
      await tester.enterText(fields.at(1), '15000');
      await spin(tester);
    }

    Finder openButton() =>
        find.descendant(of: find.byType(OpenChannelDialog), matching: find.widgetWithText(SailButton, 'Open channel'));

    testWidgets('open shows the amounts and the fee, and back sends nothing', (tester) async {
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();
      await fillOpening(tester);

      await tester.tap(openButton());
      await spin(tester);
      expect(find.text('This wallet pays'), findsOneWidget);
      expect(find.text('15,000 sats'), findsWidgets);
      expect(find.text('1 sat per byte'), findsOneWidget);

      await tester.tap(find.text('Back'));
      await spin(tester);
      expect(rpc.lastChannelOpen, isNull);

      await tester.tap(openButton());
      await spin(tester);
      await tester.tap(find.text('Confirm open'));
      await tester.pumpAndSettle();
      expect(rpc.lastChannelOpen!['opening'], split(15000, 0, 0, 0));
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('their signature shows the amounts, and the send waits for a confirm', (tester) async {
      rpc.channelOpenResponse = {
        'channel_id': 'c9',
        'transaction': {'inputs': []},
        'txid': null,
      };
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();
      await fillOpening(tester);
      await tester.tap(openButton());
      await spin(tester);
      await tester.tap(find.text('Confirm open'));
      await tester.pumpAndSettle();
      expect(find.byType(OpenChannelDialog), findsNothing);

      final input = find.widgetWithText(TextField, 'Paste a message from the other party');
      await tester.enterText(
        input,
        ChannelMessage(ChannelMessageKind.openSigned, 'c9', {
          'authorization': {'signature': 'actor_proof'},
        }).encode(),
      );
      await tester.pumpAndSettle();
      expect(find.text('They signed the opening'), findsOneWidget);
      expect(find.text('This wallet pays'), findsOneWidget);

      await tester.ensureVisible(find.text('Open the channel'));
      await tester.tap(find.text('Open the channel'));
      await spin(tester);
      expect(find.text('Confirm open'), findsOneWidget);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('They signed the opening'), findsOneWidget);

      await tester.tap(find.text('Open the channel'));
      await spin(tester);
      await tester.tap(find.text('Confirm open'));
      await tester.pumpAndSettle();
      expect(find.text('They signed the opening'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('propose shows the terms and the split, and back signs nothing', (tester) async {
      rpc.channelProposeResponse = {
        'update': state(2, split(14700, 100, 300, 900)),
        'lock_in': state(3, split(14700, 100, 300, 900)),
      };
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '100'), '100');
      await tester.enterText(find.widgetWithText(TextField, '62'), '300');
      await tester.pumpAndSettle();
      expect(find.text('This pays more than the shares can ever be worth.'), findsOneWidget);

      await tester.ensureVisible(find.text('Propose trade'));
      await tester.tap(find.text('Propose trade'));
      await spin(tester);
      expect(find.text('You then hold'), findsOneWidget);
      expect(find.text('300 sats'), findsOneWidget);
      expect(find.text('This pays more than the shares can ever be worth.'), findsNWidgets(2));

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Copy message'), findsNothing);
    });

    testWidgets('a damaged paste shows the error', (tester) async {
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Paste a message from the other party'),
        ChannelMessage(ChannelMessageKind.close, 'c1', {
          'state': signedBy('tb1qthem', state(1, [split(15000, 0, 0, 1000).first], type: 'Close')),
        }).encode(),
      );
      await tester.pumpAndSettle();
      expect(find.text('The message is damaged. Ask for it again.'), findsOneWidget);
    });

    testWidgets('an address read error shows', (tester) async {
      rpc.shouldThrowOnWalletAddresses = true;
      await tester.pumpSailPage(const ChannelsPage());
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to read the wallet addresses'), findsOneWidget);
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

    Future<void> proposeAndConfirm(WidgetTester tester, ChannelsViewModel model) async {
      unawaited(model.propose(tester.element(find.byType(SizedBox).first), model.selected!));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm propose'));
      await tester.pumpAndSettle();
    }

    testWidgets('a buy proposes the trade and writes the offer signed', (tester) async {
      await tester.pumpSailPage(const SizedBox());
      rpc.channelProposeResponse = {
        'update': state(2, split(14700, 100, 300, 900)),
        'lock_in': state(3, split(14700, 100, 300, 900)),
      };
      final model = await loaded();
      model.sharesController.text = '100';
      model.satsController.text = '300';
      await proposeAndConfirm(tester, model);

      expect(rpc.lastChannelTrade, {'outcome_index': 0, 'shares': 100, 'sats': 300, 'fee_payer': 'tb1qme'});
      final offer = ChannelMessage.decode(model.outbox!)!;
      expect(offer.kind, ChannelMessageKind.propose);
      expect(offer.map('update')!['authorization'], {'signature': 'sig_tb1qme'});
      expect(offer.map('lock_in')!['number'], 3);
      model.dispose();
    });

    testWidgets('a sell turns the trade around', (tester) async {
      await tester.pumpSailPage(const SizedBox());
      rpc.channelProposeResponse = {
        'update': state(2, split(15200, 0, 0, 1050)),
        'lock_in': state(3, split(15200, 0, 0, 1050)),
      };
      final model = await loaded();
      model.setBuying(false);
      model.setFeeOnMe(false);
      model.sharesController.text = '50';
      model.satsController.text = '200';
      await proposeAndConfirm(tester, model);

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

    test('every damaged shape maps to the damaged text', () async {
      final model = await loaded();
      for (final balances in <Object?>[
        'none',
        [split(15000, 0, 0, 1000).first],
        [
          {
            'sats': '15000',
            'shares': [0, 0],
          },
          {
            'sats': 0,
            'shares': [1000, 0],
          },
        ],
        [
          {'sats': 15000, 'shares': 'none'},
          {
            'sats': 0,
            'shares': [1000, 0],
          },
        ],
        [
          {
            'sats': 15000,
            'shares': [0],
          },
          {
            'sats': 0,
            'shares': [1000],
          },
        ],
      ]) {
        paste(
          model,
          ChannelMessage(ChannelMessageKind.close, 'c1', {
            'state': signedBy('tb1qthem', {...state(1, [], type: 'Close'), 'balances': balances}),
          }),
        );
        expect(model.review, isNull);
        expect(model.inboxError, 'The message is damaged. Ask for it again.');
      }

      paste(
        model,
        ChannelMessage(ChannelMessageKind.open, 'c2', {
          'transaction': {'inputs': []},
          'party': 'tb1qme',
          'balance': {
            'sats': 0,
            'shares': [-1, 0],
          },
        }),
      );
      expect(model.inboxError, 'The message is damaged. Ask for it again.');
      model.dispose();
    });

    test('an address read error does not refuse an opening', () async {
      rpc.shouldThrowOnWalletAddresses = true;
      final model = await loaded();
      expect(model.addressError, startsWith('Failed to read the wallet addresses'));

      paste(
        model,
        ChannelMessage(ChannelMessageKind.open, 'c2', {
          'transaction': {'inputs': []},
          'party': 'tb1qme',
          'balance': {
            'sats': 0,
            'shares': [1000, 0],
          },
        }),
      );
      expect(model.inboxError, isNull);
      expect(model.review!.action, 'Sign the opening');
      model.dispose();
    });

    test('a signature for an unknown opening is refused', () async {
      final model = await loaded();
      paste(
        model,
        ChannelMessage(ChannelMessageKind.openSigned, 'c9', {
          'authorization': {'signature': 'actor_proof'},
        }),
      );
      expect(model.review, isNull);
      expect(model.inboxError, startsWith('The app does not know the amounts'));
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
