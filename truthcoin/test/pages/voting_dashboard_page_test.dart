import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart'
    show SailBadge, SailButton, SailCheckbox, SailDetailLine, SailStatList, SailStyleValues;
import 'package:truthcoin/widgets/v2_parts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sidechain_core/rpcs/bitcoind_connection.dart';
import 'package:sidechain_core/rpcs/orchestrator_rpc.dart';
import 'package:sidechain_core/rpcs/rpc_sidechain.dart';
import 'package:sidechain_core/rpcs/truthcoin_rpc.dart';
import 'package:sidechain_core/providers/balance_provider.dart';
import 'package:truthcoin/pages/voting_dashboard_page.dart';
import 'package:truthcoin/providers/voting_provider.dart';

import '../fixtures/test_data.dart';
import '../mocks/mock_truthcoin_rpc.dart';
import '../test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Rpc mockRpc;

  setUpAll(() async {
    mockRpc = _Rpc();
    mockRpc.slotStatusResponse = TestData.sampleSlotStatus;
    mockRpc.votePeriodResponse = TestData.sampleVotingPeriod;
    mockRpc.voteVoterResponse = TestData.sampleVoterInfo;
    mockRpc.slotListResponse = TestData.sampleSlotList;

    GetIt.I.registerLazySingleton<SidechainRPC>(() => mockRpc);
    GetIt.I.registerLazySingleton<TruthcoinRPC>(() => mockRpc);
    GetIt.I.registerLazySingleton<BitcoindConnection>(() => MockBitcoindConnection());
    GetIt.I.registerLazySingleton<Logger>(() => Logger(level: Level.off));

    final votingProvider = VotingProvider();
    GetIt.I.registerLazySingleton<VotingProvider>(() => votingProvider);

    final balanceProvider = SidechainBalanceProvider(sidechain: mockRpc);
    GetIt.I.registerLazySingleton<SidechainBalanceProvider>(() => balanceProvider);
    await balanceProvider.fetch();
  });

  setUp(() {
    GetIt.I<VotingProvider>()
      ..autoReveal = true
      ..saveError = null
      ..sealedBallots.clear()
      ..revealedBallots.clear();
  });

  tearDownAll(() async {
    await GetIt.I.reset();
  });

  group('VotingDashboardPage', () {
    testWidgets('a phone puts the period, the block count and Refresh on one row over a stat panel', (tester) async {
      SailStyleValues.phoneLayoutOverride = true;
      addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpAndSettle();

      expect(find.byType(SailStatList), findsOneWidget);
      expect(tester.widget<Text>(find.text('Oracle voting')).style!.fontSize, 20);
      final badge = tester.getCenter(find.byType(SailBadge).first);
      final refresh = tester.getCenter(find.text('Refresh').first);
      expect(refresh.dy, closeTo(badge.dy, 6));
    });
    testWidgets('a decision row answers with segments, and a second tap clears the answer', (
      WidgetTester tester,
    ) async {
      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      String answersReady() => tester
          .widget<SailDetailLine>(
            find.byWidgetPredicate((widget) => widget is SailDetailLine && widget.label == 'Answered'),
          )
          .value!;

      expect(find.byType(PageHeadCard), findsOneWidget);
      expect(answersReady(), '0 of 2');

      await tester.tap(find.text('Yes').first);
      await tester.pumpAndSettle();
      expect(answersReady(), '1 of 2');

      await tester.tap(find.text('Yes').first);
      await tester.pumpAndSettle();
      expect(answersReady(), '0 of 2');
    });

    testWidgets('renders voting dashboard page', (WidgetTester tester) async {
      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      expect(find.byType(VotingDashboardPage), findsOneWidget);
    });

    testWidgets('shows page title', (WidgetTester tester) async {
      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      expect(find.textContaining('Oracle voting'), findsWidgets);
    });

    testWidgets('shows voter status section', (WidgetTester tester) async {
      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      // Look for voter-related text
      expect(find.textContaining('Voter'), findsWidgets);
    });

    testWidgets('shows period section', (WidgetTester tester) async {
      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      // Look for period-related text
      expect(find.textContaining('Period'), findsWidgets);
    });

    testWidgets('handles unregistered voter gracefully', (WidgetTester tester) async {
      // Simulate unregistered user
      mockRpc.voteVoterResponse = null;

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      // Page still renders
      expect(find.byType(VotingDashboardPage), findsOneWidget);

      // Restore for other tests
      mockRpc.voteVoterResponse = TestData.sampleVoterInfo;
    });

    testWidgets('offers the options of a category decision', (WidgetTester tester) async {
      mockRpc.votePeriodResponse = {
        ...TestData.sampleVotingPeriod,
        'decisions': [
          {
            'decision_id_hex': '002a0004',
            'header': 'Who wins the election?',
            'is_standard': true,
            'decision_type': {
              'Category': {
                'options': ['Alice', 'Bob', 'Carol'],
              },
            },
          },
        ],
      };

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      for (final option in ['Alice', 'Bob', 'Carol']) {
        expect(find.text(option), findsOneWidget);
      }
      expect(find.text('Yes'), findsNothing);

      mockRpc.votePeriodResponse = TestData.sampleVotingPeriod;
    });

    testWidgets('a category with many options answers from a dropdown', (WidgetTester tester) async {
      mockRpc.votePeriodResponse = {
        ...TestData.sampleVotingPeriod,
        'decisions': [
          {
            'decision_id_hex': '002a0004',
            'header': 'Which chain ships first?',
            'is_standard': true,
            'decision_type': {
              'Category': {
                'options': ['Thunder', 'BitNames', 'Truthcoin', 'zSide'],
              },
            },
          },
        ],
      };

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      expect(find.text('Pick an answer'), findsOneWidget);
      expect(find.text('zSide'), findsNothing);

      mockRpc.votePeriodResponse = TestData.sampleVotingPeriod;
    });

    testWidgets('shows the voter address, your decisions and your votes', (WidgetTester tester) async {
      mockRpc.voterAddressResponse = 'Xc3D7ZjNez3ReowLm1yz1zSvYe1';
      mockRpc.walletAddresses = ['Xc3D7ZjNez3ReowLm1yz1zSvYe1'];
      mockRpc.slotListResponse = [
        ...TestData.sampleSlotList,
        {
          'decision_id_hex': '910000',
          'period_index': 17,
          'decision_index': 0,
          'state': 'Claimed',
          'decision': {
            'id': 'e86e',
            'market_maker_pubkey_hash': '25dfe6769e56d1184b4d56c7c68885a2040bf7b6',
            'is_standard': true,
            'decision_type': 'Binary',
            'header': 'Lula wins the 2026 Brazilian presidential election',
            'description': '',
            'tags': <String>[],
          },
        },
      ];
      mockRpc.voteListResponse = [
        {
          'voter_address': 'Xc3D7ZjNez3ReowLm1yz1zSvYe1',
          'decision_id': '870000',
          'vote_value': 1.0,
          'period_id': 8,
          'block_height': 600,
          'txid': 'aa',
          'is_batch_vote': true,
        },
      ];
      mockRpc.votePeriodById = {
        8: {
          'period_id': 8,
          'status': 'Resolved',
          'decisions': [
            {
              'decision_id_hex': '870000',
              'header': 'Will eCash use a different DAA than Bitcoin by Jan 1, 2027?',
              'is_standard': true,
              'decision_type': 'Binary',
            },
          ],
          'consensus': {
            'outcomes': {'870000': 0.0},
          },
        },
      };

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      expect(find.text('Voter address'), findsOneWidget);
      expect(find.text('Xc3D7ZjN…vYe1'), findsOneWidget);
      // The period facts live in the ballot card now.
      expect(find.text('Voter record'), findsNothing);

      await tester.tap(find.text('Your decisions'));
      await tester.pumpAndSettle();
      expect(find.text('Lula wins the 2026 Brazilian presidential election (binary)'), findsOneWidget);
      expect(find.text('Will BTC reach \$100k by Q2 2026? (binary)'), findsNothing);

      await tester.tap(find.text('Your votes'));
      await tester.pumpAndSettle();
      expect(find.text('Will eCash use a different DAA than Bitcoin by Jan 1, 2027?'), findsOneWidget);
      expect(find.text('Yes'), findsWidgets);
      expect(find.text('No'), findsWidgets);
      expect(mockRpc.votePeriodCalls, contains(8));

      mockRpc.walletAddresses = ['tb1qtest1234567890'];
      mockRpc.slotListResponse = TestData.sampleSlotList;
      mockRpc.voteListResponse = [];
      mockRpc.votePeriodById = {};
    });

    testWidgets('shows a slot list failure in your decisions', (WidgetTester tester) async {
      mockRpc.shouldThrowOnSlotList = true;

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Your decisions'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to load slots'), findsWidgets);

      mockRpc.shouldThrowOnSlotList = false;
    });

    testWidgets('keeps a period load failure on screen', (WidgetTester tester) async {
      mockRpc.shouldThrowOnVotePeriod = true;

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to load period'), findsWidgets);

      mockRpc.shouldThrowOnVotePeriod = false;
    });

    testWidgets('reads the voter stats of the voter address', (WidgetTester tester) async {
      mockRpc.walletAddresses = ['1aaaaaaaaaaaaaaaaaaaaaaaaaa', 'Xc3D7ZjNez3ReowLm1yz1zSvYe1'];
      mockRpc.voterAddressResponse = 'Xc3D7ZjNez3ReowLm1yz1zSvYe1';
      mockRpc.voteVoterCalls.clear();

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      expect(mockRpc.voteVoterCalls, contains('Xc3D7ZjNez3ReowLm1yz1zSvYe1'));
      expect(mockRpc.voteVoterCalls, isNot(contains('1aaaaaaaaaaaaaaaaaaaaaaaaaa')));

      mockRpc.walletAddresses = ['tb1qtest1234567890'];
    });

    testWidgets('shows a sent ballot in your votes', (WidgetTester tester) async {
      mockRpc.voterAddressResponse = 'Xc3D7ZjNez3ReowLm1yz1zSvYe1';
      mockRpc.voteListResponse = [];

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();
      expect(find.text('Will eCash use a different DAA than Bitcoin by Jan 1, 2027?'), findsNothing);

      mockRpc.voteListResponse = [
        {
          'voter_address': 'Xc3D7ZjNez3ReowLm1yz1zSvYe1',
          'decision_id': '870000',
          'vote_value': 1.0,
          'period_id': 8,
          'block_height': 600,
          'txid': 'aa',
          'is_batch_vote': true,
        },
      ];
      mockRpc.votePeriodById = {
        8: {
          'period_id': 8,
          'status': 'Active',
          'decisions': [
            {
              'decision_id_hex': '870000',
              'header': 'Will eCash use a different DAA than Bitcoin by Jan 1, 2027?',
              'is_standard': true,
              'decision_type': 'Binary',
            },
          ],
        },
      };
      GetIt.I<VotingProvider>().addPendingVote('002a0001', 1.0);
      await tester.pumpAndSettle();
      // One answer is no full ballot: the rest goes in as Inconclusive.
      await tester.tap(find.text('Rest inconclusive'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Submit ballot').first);
      // The pressed button spins while the dialog is open, so the frames never settle.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Confirm submit'));
      await tester.pumpAndSettle();

      expect(mockRpc.lastVotes, [
        {'decision_id': '002a0001', 'vote_value': 1.0},
        {'decision_id': '002a0002', 'vote_value': null},
      ]);

      await tester.tap(find.text('Your votes'));
      await tester.pumpAndSettle();
      expect(find.text('Will eCash use a different DAA than Bitcoin by Jan 1, 2027?'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));

      mockRpc.voteListResponse = [];
      mockRpc.votePeriodById = {};
    });

    testWidgets('a closed last period offers the reveal, and the reveal names the period', (WidgetTester tester) async {
      mockRpc.votePeriodById = {
        41: {...TestData.sampleVotingPeriod, 'period_id': 41, 'status': 'Closed'},
      };

      // Auto reveal off leaves the reveal to the button.
      final provider = GetIt.I<VotingProvider>()
        ..autoReveal = false
        ..sealedBallots.add((41, mockRpc.voterAddressResponse));

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();
      expect(find.text('Reveal your ballot'), findsOneWidget);
      expect(tester.widget<SailCheckbox>(find.byType(SailCheckbox)).value, false);
      expect(mockRpc.lastRevealPeriod, isNot(41));

      await tester.tap(find.text('Reveal ballot'));
      await tester.pumpAndSettle();
      expect(mockRpc.lastRevealPeriod, 41);
      expect(mockRpc.lastRevealVoter, mockRpc.voterAddressResponse);
      expect(find.text('Ballot revealed'), findsWidgets);
      expect(provider.sealedBallots, isEmpty);
      await tester.pump(const Duration(seconds: 10));

      mockRpc.votePeriodById = {};
    });

    testWidgets('without a sealed ballot the reveal button is off', (WidgetTester tester) async {
      mockRpc.votePeriodById = {
        41: {...TestData.sampleVotingPeriod, 'period_id': 41, 'status': 'Closed'},
      };
      mockRpc.lastRevealPeriod = null;

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      expect(tester.widget<SailButton>(find.widgetWithText(SailButton, 'Reveal ballot')).disabled, true);
      expect(find.textContaining('nothing to reveal'), findsOneWidget);
      expect(mockRpc.lastRevealPeriod, isNull);

      mockRpc.votePeriodById = {};
    });

    test('the sealed ballots survive a restart', () async {
      final dir = Directory.systemTemp.createTempSync('voting_state');
      addTearDown(() => dir.deleteSync(recursive: true));

      final first = VotingProvider.inDirectory(dir);
      await first.start();
      first.sealedBallots.addAll({(49, 'tb1qvoter'), (50, 'tb1qvoter')});
      await first.forgetBefore(50);
      first.dispose();

      final second = VotingProvider.inDirectory(dir);
      await second.start();
      expect(second.sealedBallots, {(50, 'tb1qvoter')});
      second.dispose();
    });

    test('auto reveal reads and sets the switch of the backend', () async {
      final orchestrator = _Orchestrator()..autoReveal = false;
      final provider = VotingProvider(orchestrator: orchestrator);
      await provider.readAutoReveal();
      expect(provider.autoReveal, false);

      expect(await provider.setAutoReveal(true), isNull);
      expect(orchestrator.autoReveal, true);

      orchestrator.fail = true;
      expect(await provider.setAutoReveal(false), contains('did not change'));
      expect(provider.autoReveal, true);
      provider.dispose();
    });

    test('a reveal the backend already sent is no error', () async {
      final provider = VotingProvider()..sealedBallots.add((41, 'tb1qvoter'));
      mockRpc.revealError = "can't add transaction, voter tb1qvoter already has a ballot for period 41 in mempool";
      expect(await provider.revealBallot(41, 'tb1qvoter'), isNull);
      expect(provider.sealedBallots, {(41, 'tb1qvoter')});

      mockRpc.revealError = 'invalid transaction: Ballot is already revealed';
      expect(await provider.revealBallot(41, 'tb1qvoter'), isNull);
      expect(provider.revealedBallots, {(41, 'tb1qvoter')});
      mockRpc.revealError = null;
      provider.dispose();
    });

    test('a ballot the node already revealed reads as revealed', () async {
      final provider = VotingProvider()..sealedBallots.add((41, 'tb1qvoter'));
      mockRpc.voteListResponse = [
        {'decision_id': 'aa'},
      ];
      await provider.readRevealed(41, 'tb1qvoter');
      mockRpc.voteListResponse = [];

      expect(provider.sealedBallots, isEmpty);
      expect(provider.revealedBallots, {(41, 'tb1qvoter')});
      provider.dispose();
    });

    testWidgets('a reveal without a sealed ballot says so', (WidgetTester tester) async {
      mockRpc.votePeriodById = {
        41: {...TestData.sampleVotingPeriod, 'period_id': 41, 'status': 'Closed'},
      };
      mockRpc.shouldThrowOnReveal = true;
      GetIt.I<VotingProvider>()
        ..autoReveal = false
        ..sealedBallots.add((41, mockRpc.voterAddressResponse));

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reveal ballot'));
      await tester.pumpAndSettle();
      expect(find.text('This wallet sealed no ballot in period 41.'), findsOneWidget);

      mockRpc.shouldThrowOnReveal = false;
      mockRpc.votePeriodById = {};
    });

    testWidgets('an open last period shows no reveal', (WidgetTester tester) async {
      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();
      expect(find.text('Reveal your ballot'), findsNothing);
    });

    test('a test node counts the period in blocks', () async {
      mockRpc.slotStatusResponse = {...TestData.sampleSlotStatus, 'is_testing_mode': true, 'blocks_per_period': 20};
      mockRpc.votePeriodById = {
        42: {...TestData.sampleVotingPeriod, 'end_time': 106},
      };
      final model = VotingDashboardViewModel();
      await model.loadData();

      // The mock tip is 100.
      expect(model.closesIn, 'closes in 6 blocks');
      expect(model.opensIn, 'opens in 6 blocks');
      expect(model.revealWindow, 'The reveal window lasts 1 block.');

      mockRpc.slotStatusResponse = TestData.sampleSlotStatus;
      mockRpc.votePeriodById = {};
      model.dispose();
    });

    test('a closed period waits for the reveal of the backend and then reads as revealed', () async {
      final provider = GetIt.I<VotingProvider>();
      final model = VotingDashboardViewModel();
      await model.loadData();
      model.fillInconclusive();
      await provider.submitVotes(owner: model.voterAddress);
      expect(model.sealed, true);
      expect(model.canSubmit, false);

      // The node moves on: period 42 has closed and 43 is current.
      mockRpc.lastRevealPeriod = null;
      mockRpc.slotStatusResponse = {...TestData.sampleSlotStatus, 'current_period': 43};
      mockRpc.votePeriodById = {
        42: {...TestData.sampleVotingPeriod, 'status': 'Closed'},
        43: {...TestData.sampleVotingPeriod, 'period_id': 43, 'decisions': []},
      };
      await model.loadData();
      expect(mockRpc.lastRevealPeriod, isNull);
      expect(model.canReveal, true);

      // The backend revealed, so the node holds the votes.
      mockRpc.voteListResponse = [
        {'decision_id': 'aa'},
      ];
      await model.loadData();
      expect(mockRpc.lastRevealPeriod, isNull);
      expect(model.revealed, true);

      mockRpc.voteListResponse = [];
      mockRpc.slotStatusResponse = TestData.sampleSlotStatus;
      mockRpc.votePeriodById = {};
      provider.sealedBallots.clear();
      model.dispose();
    });

    testWidgets('two Votecoin addresses: the ballot and the reveal name the picked voter', (tester) async {
      mockRpc.voterAddressesResponse = [
        {'address': 'tb1qsmall', 'votecoin_balance': 10},
        {'address': 'tb1qlarge', 'votecoin_balance': 900},
      ];
      late BuildContext context;
      await tester.pumpSailPage(
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      );
      final model = VotingDashboardViewModel();
      await model.loadData();

      expect(model.voterAddress, 'tb1qlarge');
      await model.setVoter('tb1qsmall');
      model.fillInconclusive();
      expect(model.canSubmit, true);
      await model.submitVotes(context);
      expect(mockRpc.lastVoteSubmitVoter, 'tb1qsmall');

      mockRpc.lastRevealPeriod = null;
      mockRpc.slotStatusResponse = {...TestData.sampleSlotStatus, 'current_period': 43};
      mockRpc.votePeriodById = {
        42: {...TestData.sampleVotingPeriod, 'status': 'Closed'},
        43: {...TestData.sampleVotingPeriod, 'period_id': 43, 'decisions': []},
      };
      await model.loadData();
      expect(model.canReveal, true);
      await model.reveal(context);
      expect(mockRpc.lastRevealPeriod, 42);
      expect(mockRpc.lastRevealVoter, 'tb1qsmall');
      await tester.pump(const Duration(seconds: 10));

      mockRpc.voterAddressesResponse = [];
      mockRpc.slotStatusResponse = TestData.sampleSlotStatus;
      mockRpc.votePeriodById = {};
      model.dispose();
    });

    testWidgets('a failed read of the Votecoin addresses shows the error', (tester) async {
      mockRpc.voterAddressesError = Exception('node is down');
      addTearDown(() => mockRpc.voterAddressesError = null);

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to read the Votecoin addresses'), findsOneWidget);
      expect(find.text('This wallet holds no Votecoin.'), findsNothing);
    });

    test('a failed save of a sealed ballot tells the user to reveal by hand', () async {
      final dir = Directory.systemTemp.createTempSync('voting_state');
      addTearDown(() => dir.deleteSync(recursive: true));
      final provider = VotingProvider.inDirectory(Directory('${dir.path}/missing'));
      await provider.loadCurrentPeriod();
      provider.addPendingVote('002a0001', 1.0);

      expect(await provider.submitVotes(), isNotNull);
      expect(provider.sealedBallots, hasLength(1));
      expect(provider.saveError, contains('Reveal each ballot by hand'));
      provider.dispose();
    });

    testWidgets('the page shows a failed save of the sealed ballots', (tester) async {
      GetIt.I<VotingProvider>().saveError = 'Failed to save the sealed ballots: disk full. Reveal each ballot by hand.';

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to save the sealed ballots'), findsOneWidget);
    });

    test('a failed read leaves auto reveal unknown, and a submit reads it again', () async {
      final orchestrator = _Orchestrator()
        ..autoReveal = false
        ..failRead = true;
      final provider = VotingProvider(orchestrator: orchestrator);
      expect(await provider.readAutoReveal(), false);
      expect(provider.autoReveal, isNull);
      expect(provider.autoRevealReadError, contains('backend is down'));

      orchestrator.failRead = false;
      provider.addPendingVote('002a0001', 1.0);
      await provider.submitVotes();
      expect(orchestrator.reads, 2);
      expect(provider.autoReveal, false);
      expect(provider.autoRevealReadError, isNull);
      provider.dispose();
    });

    testWidgets('an unknown auto reveal switch shows the error and asks for a reveal by hand', (tester) async {
      final original = GetIt.I<VotingProvider>();
      final orchestrator = _Orchestrator()..failRead = true;
      final provider = VotingProvider(orchestrator: orchestrator);
      await provider.readAutoReveal();
      GetIt.I.unregister<VotingProvider>();
      GetIt.I.registerSingleton<VotingProvider>(provider);
      addTearDown(() {
        GetIt.I.unregister<VotingProvider>();
        GetIt.I.registerSingleton<VotingProvider>(original);
      });

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to read auto reveal'), findsOneWidget);
      expect(tester.widget<SailCheckbox>(find.byType(SailCheckbox)).value, false);

      provider.addPendingVote('002a0001', 1.0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rest inconclusive'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit ballot').first);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Confirm submit'));
      await tester.pumpAndSettle();

      expect(orchestrator.reads, 2);
      expect(find.text('Ballot sealed. Reveal it by hand when the period ends.'), findsOneWidget);
      expect(find.textContaining('reveals it'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('handles empty period gracefully', (WidgetTester tester) async {
      mockRpc.votePeriodResponse = null;

      await tester.pumpSailPage(const VotingDashboardPage());
      await tester.pumpAndSettle();

      // Should show empty state or message
      expect(find.byType(VotingDashboardPage), findsOneWidget);

      // Restore for other tests
      mockRpc.votePeriodResponse = TestData.sampleVotingPeriod;
    });
  });
}

class _Rpc extends TestTruthcoinRPC {
  Object? voterAddressesError;

  @override
  Future<List<Map<String, dynamic>>> voterAddresses() async {
    if (voterAddressesError case final error?) {
      throw error;
    }
    return super.voterAddresses();
  }
}

class _Orchestrator implements OrchestratorRPC {
  bool autoReveal = true;
  bool fail = false;
  bool failRead = false;
  int reads = 0;

  @override
  Future<bool> getBallotAutoReveal() async {
    reads++;
    if (failRead) throw Exception('backend is down');
    return autoReveal;
  }

  @override
  Future<void> setBallotAutoReveal(bool enabled) async {
    if (fail) throw Exception('backend is down');
    autoReveal = enabled;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
