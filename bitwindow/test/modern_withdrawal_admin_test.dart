import 'package:bitwindow/pages/explorer/m4_explorer_page.dart';
import 'package:bitwindow/pages/sidechains/withdrawals_tab.dart';
import 'package:bitwindow/providers/m4_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/drivechain/v1/drivechain.pb.dart' as drivechainpb;
import 'package:sidechain_core/gen/m4/v1/m4.pb.dart' as m4pb;

import 'modern_harness.dart';
import 'modern_tool_harness.dart';
import 'test_utils.dart';

final _a = 'a9e4${'00' * 28}77d0';
final _b = 'b3c0${'00' * 28}88a1';

class _M4 extends ChangeNotifier implements M4Provider {
  final List<(int, String?)> votes = [];
  Object? failure;

  @override
  m4pb.VotePolicy votePolicy = m4pb.VotePolicy.VOTE_POLICY_ABSTAIN;

  @override
  bool isLoading = false;

  @override
  String? modelError;

  @override
  Map<int, String> upvotes = {};

  @override
  Map<int, List<drivechainpb.WithdrawalBundle>> withdrawalBundlesBySidechain = {
    9: [
      drivechainpb.WithdrawalBundle(
        m6id: _a,
        status: 'pending',
        age: 11398,
        maxAge: 26300,
        blocksLeft: 14902,
        blockHeight: 900,
        transactionHex: transaction,
      ),
    ],
    2: [],
  };

  @override
  List<m4pb.M4HistoryEntry> history = [
    m4pb.M4HistoryEntry(
      blockHeight: 902118,
      votes: [m4pb.M4Vote(sidechainSlot: 9, voteType: 'upvote', bundleHash: txidOrder(_a))],
    ),
    m4pb.M4HistoryEntry(
      blockHeight: 902117,
      votes: [
        m4pb.M4Vote(sidechainSlot: 9, voteType: 'alarm'),
        m4pb.M4Vote(sidechainSlot: 2, voteType: 'abstain'),
      ],
    ),
    m4pb.M4HistoryEntry(blockHeight: 902116),
  ];

  /// One input, the treasury output, and one payout of 5.1 coins.
  static final transaction =
      '01000000'
      '01${'00' * 32}ffffffff00ffffffff'
      '02${_le(100000000)}16${'0014${'22' * 20}'}'
      '${_le(510000000)}16${'0014${'11' * 20}'}'
      '00000000';

  static String _le(int value) => [
    for (var i = 0; i < 8; i++) ((value >> (8 * i)) & 0xff).toRadixString(16).padLeft(2, '0'),
  ].join();

  @override
  List<drivechainpb.WithdrawalBundle> getWithdrawalBundles(int slot) => withdrawalBundlesBySidechain[slot] ?? [];

  @override
  Future<void> setBundleUpvote({required int sidechainSlot, String? m6id}) async {
    votes.add((sidechainSlot, m6id));
    if (failure case final failure?) {
      throw failure;
    }
    m6id == null ? upvotes.remove(sidechainSlot) : upvotes[sidechainSlot] = m6id;
    notifyListeners();
  }

  @override
  Future<void> setVotePolicy(m4pb.VotePolicy policy) async {
    if (failure case final failure?) {
      throw failure;
    }
    votePolicy = policy;
    notifyListeners();
  }

  void changed() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sidechains extends ChangeNotifier implements SidechainProvider {
  @override
  List<SidechainOverview?> sidechains = [
    for (var slot = 0; slot < 10; slot++)
      switch (slot) {
        2 => SidechainOverview(ListSidechainsResponse_Sidechain(slot: 2, title: 'BitNames'), [], []),
        9 => SidechainOverview(ListSidechainsResponse_Sidechain(slot: 9, title: 'Thunder'), [], []),
        _ => null,
      },
  ];

  @override
  bool loaded = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  _Conf(this.networkSupportsSidechains);

  @override
  final bool networkSupportsSidechains;

  @override
  BitcoinNetwork get network => BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History extends WithdrawalHistoryProvider {
  @override
  Future<void> fetch() async {}

  @override
  int? votesOf(String m6id) => 8214;

  @override
  int get voteThreshold => 13150;
}

void main() {
  late _M4 m4;
  late _Sidechains sidechains;
  final defaultHistory = withdrawalHistoryFor;

  void replace<T extends Object>(T value) {
    if (GetIt.I.isRegistered<T>()) {
      GetIt.I.unregister<T>();
    }
    GetIt.I.registerSingleton<T>(value);
  }

  setUp(() async {
    await registerTestDependencies();
    m4 = _M4();
    sidechains = _Sidechains();
    replace<M4Provider>(m4);
    replace<SidechainProvider>(sidechains);
    replace<BitcoinConfProvider>(_Conf(true));
    final history = _History();
    withdrawalHistoryFor = (slot) => history;
  });

  tearDown(() => withdrawalHistoryFor = defaultHistory);

  Finder key(String name) => find.byKey(ValueKey(name));

  for (final MapEntry(key: name, value: (size, phone, dark)) in modernSizes.entries) {
    testWidgets('the page and the panels fit $name', (tester) async {
      await loadBundledFonts();
      m4.upvotes = {9: _a};
      await pumpTool(tester, const M4ExplorerPage(), size: size, phone: phone, dark: dark, pushed: true);
      expect(tester.takeException(), isNull);
      await modernShot('m4-$name');
      await tapTool(tester, key('m4_chain_9'));
      expect(tester.takeException(), isNull);
      await modernShot('m4-chain-$name');
    });

    testWidgets('the default vote and the notice fit $name', (tester) async {
      await loadBundledFonts();
      await pumpTool(tester, const M4ExplorerPage(), size: size, phone: phone, dark: dark, pushed: true);
      await tapTool(tester, key('m4_policy'));
      expect(tester.takeException(), isNull);
      await modernShot('m4-policy-$name');
      await tester.pumpWidget(const SizedBox());
      replace<BitcoinConfProvider>(_Conf(false));
      await pumpTool(
        tester,
        const M4ExplorerPage(key: ValueKey('off')),
        size: size,
        phone: phone,
        dark: dark,
        pushed: true,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Unlock M4 Features with BIP300'), findsOneWidget);
      expect(find.text('What Is M4?'), findsOneWidget);
      await modernShot('m4-off-$name');
    });
  }

  testWidgets('the rows show what waits and the vote of each chain', (tester) async {
    await pumpTool(tester, const M4ExplorerPage(), pushed: true);
    expect(find.text('1 bundle waits for votes'), findsOneWidget);
    expect(find.text('No withdrawal bundles pending'), findsOneWidget);
    expect(find.text('Abstain'), findsNWidgets(2));
    m4.upvotes = {9: _a};
    m4.changed();
    await tester.pump();
    expect(find.text('Upvoted'), findsOneWidget);
  });

  testWidgets('an upvote goes to the bundle, and the default vote clears it', (tester) async {
    await pumpTool(tester, const M4ExplorerPage(initialSlot: 9), pushed: true);
    expect(find.text('8,214 of 13,150').evaluate().length + find.text('8 214 of 13 150').evaluate().length, 1);
    await tapTool(tester, key('m4_default_vote'));
    expect(m4.votes, isEmpty);
    await tapTool(tester, key('m4_upvote'));
    expect(m4.votes, [(9, _a)]);
    await tapTool(tester, key('m4_default_vote'));
    expect(m4.votes, [(9, _a), (9, null)]);
  });

  testWidgets('a selected upvote shows one check', (tester) async {
    m4.upvotes = {9: _a};
    await pumpTool(tester, const M4ExplorerPage(initialSlot: 9), pushed: true);
    final row = tester.widget<ModernChoiceRow>(key('m4_upvote'));
    expect(row.selected, isTrue);
    expect(row.icon, isNot(SailSVGAsset.check), reason: 'the selected row shows its own check');
  });

  testWidgets('a vote that fails shows its error in the panel', (tester) async {
    m4.failure = Exception('no node');
    await pumpTool(tester, const M4ExplorerPage(initialSlot: 9), pushed: true);
    await tapTool(tester, key('m4_upvote'));
    expect(find.textContaining('Could not set the upvote: no node'), findsOneWidget);
    await tapTool(tester, key('m4_policy'));
    await tapTool(tester, key('policy_VOTE_POLICY_ALARM'));
    expect(find.textContaining('Could not set the default vote: no node'), findsOneWidget);
    expect(m4.votePolicy, m4pb.VotePolicy.VOTE_POLICY_ABSTAIN);
  });

  testWidgets('the default vote changes', (tester) async {
    await pumpTool(tester, const M4ExplorerPage(), pushed: true);
    await tapTool(tester, key('m4_policy'));
    await tapTool(tester, key('policy_VOTE_POLICY_UPVOTE_KNOWN'));
    expect(m4.votePolicy, m4pb.VotePolicy.VOTE_POLICY_UPVOTE_KNOWN);
    expect(find.text('Upvote Own'), findsNWidgets(2));
  });

  testWidgets('more bundles show as rows, and a done one takes no vote', (tester) async {
    m4.withdrawalBundlesBySidechain[9]!.add(
      drivechainpb.WithdrawalBundle(m6id: _b, status: 'failed', blockHeight: 1200),
    );
    await pumpTool(tester, const M4ExplorerPage(initialSlot: 9), pushed: true);
    expect(
      tester.getTopLeft(key('m4_bundle_$_b')).dy,
      lessThan(tester.getTopLeft(key('m4_bundle_$_a')).dy),
    );
    await tapTool(tester, key('m4_bundle_$_b'));
    expect(find.text('Failed'), findsOneWidget);
    expect(key('m4_upvote'), findsNothing);
    await tapTool(tester, key('modern_panel_back'));
    await tapTool(tester, key('m4_bundle_$_a'));
    await tapTool(tester, key('m4_upvote'));
    expect(m4.votes, [(9, _a)]);
  });

  testWidgets('an upvote for another bundle leaves the default vote free to take', (tester) async {
    m4.withdrawalBundlesBySidechain[9]!.add(
      drivechainpb.WithdrawalBundle(m6id: _b, status: 'pending', maxAge: 26300, blocksLeft: 26300, blockHeight: 1200),
    );
    m4.upvotes = {9: _a};
    await pumpTool(tester, const M4ExplorerPage(initialSlot: 9), pushed: true);
    await tapTool(tester, key('m4_bundle_$_b'));
    bool selected(String name) => tester.widget<ModernChoiceRow>(key(name)).selected;
    expect(selected('m4_upvote'), isFalse);
    expect(selected('m4_default_vote'), isFalse);
    await tapTool(tester, key('m4_default_vote'));
    expect(m4.votes, [(9, null)]);
    expect(selected('m4_default_vote'), isTrue);
  });

  testWidgets('a block opens its votes', (tester) async {
    await pumpTool(tester, const M4ExplorerPage(), pushed: true);
    await tapTool(tester, key('m4_block_902117'));
    expect(find.text('Alarm'), findsOneWidget);
    await tapTool(tester, key('m4_block_902116'));
    expect(find.text('No withdrawal votes recorded in this block'), findsOneWidget);
  });

  testWidgets('empty, loading and error states', (tester) async {
    m4
      ..history = []
      ..withdrawalBundlesBySidechain = {}
      ..isLoading = true;
    sidechains
      ..sidechains = List.filled(256, null)
      ..loaded = false;
    await pumpTool(tester, const M4ExplorerPage(), pushed: true);
    expect(find.byType(ModernSkeletonRows), findsNWidgets(2));
    expect(find.text('No active sidechains'), findsNothing);
    m4.isLoading = false;
    sidechains.loaded = true;
    m4.changed();
    await tester.pump();
    expect(find.text('No active sidechains'), findsOneWidget);
    expect(find.text('No vote history available'), findsOneWidget);
    m4.modelError = 'boom';
    m4.changed();
    await tester.pump();
    expect(find.text('Boom'), findsOneWidget);
    expect(find.text('No vote history available'), findsNothing);
  });
}
