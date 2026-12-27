import 'dart:async';

import 'package:bitwindow/pages/sidechain_activation_management_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';
import 'modern_tool_harness.dart';
import 'test_utils.dart';

class _Sidechains extends ChangeNotifier implements SidechainProvider {
  @override
  List<SidechainOverview?> sidechains = [
    null,
    SidechainOverview(
      ListSidechainsResponse_Sidechain(slot: 9, title: 'Thunder', chaintipTxid: '77d0${'00' * 28}a9e4'),
      [],
      [],
    ),
    SidechainOverview(ListSidechainsResponse_Sidechain(slot: 2, title: 'BitNames'), [], []),
  ];

  @override
  List<SidechainProposal> sidechainProposals = [
    SidechainProposal(
      slot: 14,
      title: 'Photon',
      description: 'Fast payments',
      voteCount: 412,
      activationThreshold: 13150,
      proposalAge: 412,
      proposalHeight: 901700,
      dataHash: 'ab' * 32,
    ),
    SidechainProposal(slot: 9, title: 'Sidepot', voteCount: 3, proposalAge: 88, dataHash: 'cd' * 32),
  ];

  void changed() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  _Conf(this.networkSupportsSidechains);

  @override
  final bool networkSupportsSidechains;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Drivechain implements DrivechainAPI {
  final List<Map<Symbol, dynamic>> calls = [];
  late Completer<ProposeSidechainResponse> answer;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #proposeSidechain) {
      calls.add(invocation.namedArguments);
      answer = Completer();
      return answer.future;
    }
    return super.noSuchMethod(invocation);
  }
}

class _Bitwindow extends ChangeNotifier implements BitwindowRPC {
  _Bitwindow(this.drivechain);

  @override
  final DrivechainAPI drivechain;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Sidechains sidechains;
  late _Drivechain drivechain;

  void replace<T extends Object>(T value) {
    if (GetIt.I.isRegistered<T>()) {
      GetIt.I.unregister<T>();
    }
    GetIt.I.registerSingleton<T>(value);
  }

  setUp(() async {
    await registerTestDependencies();
    sidechains = _Sidechains();
    drivechain = _Drivechain();
    replace<SidechainProvider>(sidechains);
    replace<BitcoinConfProvider>(_Conf(true));
    replace<BitwindowRPC>(_Bitwindow(drivechain));
  });

  Finder key(String name) => find.byKey(ValueKey(name));
  final photon = key('proposal_14_${'ab' * 32}');
  final sidepot = key('proposal_9_${'cd' * 32}');

  for (final MapEntry(key: name, value: (size, phone, dark)) in modernSizes.entries) {
    testWidgets('the page and the panels fit $name', (tester) async {
      await loadBundledFonts();
      Future<void> open() async {
        await tester.pumpWidget(const SizedBox());
        await pumpTool(
          tester,
          const SidechainActivationManagementPage(),
          size: size,
          phone: phone,
          dark: dark,
          pushed: true,
        );
      }

      Future<void> shot(String part) async {
        expect(tester.takeException(), isNull);
        await modernShot('activation-$part-$name');
      }

      await open();
      await shot('list');
      await tapTool(tester, photon);
      await shot('proposal');
      await open();
      await tapTool(tester, key('active_9'));
      await shot('active');
      await open();
      await tapTool(tester, key('propose_sidechain'));
      await tester.enterText(toolField('proposal_slot'), '14');
      await settleTool(tester);
      await shot('propose');
      replace<BitcoinConfProvider>(_Conf(false));
      await open();
      expect(find.text('Unlock Sidechain Activation with BIP300'), findsOneWidget);
      await shot('off');
    });
  }

  testWidgets('the rows and the panels show each value of the tables', (tester) async {
    await pumpTool(tester, const SidechainActivationManagementPage(), pushed: true);
    expect(find.text('Slot 14 · 412 blocks'), findsOneWidget);
    expect(find.text('Slot 9 · Replacement · 88 blocks'), findsOneWidget);
    expect(find.text('Slot 2 · CTIP N/A'), findsOneWidget);
    await tapTool(tester, photon);
    for (final value in ['901 700', 'No', 'Fast payments', 'ab' * 32]) {
      expect(
        find.descendant(of: key('proposal_panel'), matching: find.text(value)),
        findsOneWidget,
        reason: value,
      );
    }
    await tapTool(tester, key('active_2'));
    expect(find.text('Show Chaintip Transaction'), findsNothing);
    await tapTool(tester, key('active_9'));
    expect(find.text('Show Chaintip Transaction'), findsOneWidget);
  });

  testWidgets('the proposals sort by each column, both ways', (tester) async {
    await pumpTool(tester, const SidechainActivationManagementPage(), pushed: true);
    bool photonFirst() => tester.getTopLeft(photon).dy < tester.getTopLeft(sidepot).dy;
    expect(photonFirst(), isFalse);
    await tapTool(tester, key('sort_proposals'));
    await tapTool(tester, find.text('Sort by Title'));
    expect(photonFirst(), isTrue);
    await tapTool(tester, key('sort_proposals'));
    await tapTool(tester, find.text('Sort by Title ↑'));
    expect(photonFirst(), isFalse);
    await tapTool(tester, key('sort_active'));
    await tapTool(tester, find.text('Sort by #  ↑'.replaceAll('  ', ' ')));
    expect(tester.getTopLeft(key('active_9')).dy, lessThan(tester.getTopLeft(key('active_2')).dy));
  });

  testWidgets('empty lists show their texts', (tester) async {
    sidechains
      ..sidechains = []
      ..sidechainProposals = [];
    await pumpTool(tester, const SidechainActivationManagementPage(), pushed: true);
    expect(find.text('No pending sidechain proposals'), findsOneWidget);
    expect(find.text('No active sidechains'), findsOneWidget);
  });

  group('a new proposal', () {
    Future<void> open(WidgetTester tester) async {
      await pumpTool(tester, const SidechainActivationManagementPage(), pushed: true);
      await tapTool(tester, key('propose_sidechain'));
    }

    final button = find.text('Propose Sidechain');

    testWidgets('does not go out with a wrong field', (tester) async {
      await open(tester);
      expect(find.text('Title is required'), findsNothing);
      await tester.tap(button);
      await settleTool(tester);
      expect(find.text('Slot number is required'), findsOneWidget);
      expect(find.text('Title is required'), findsOneWidget);
      await tester.enterText(toolField('proposal_slot'), '14');
      await tester.enterText(toolField('proposal_title'), 'New');
      await tester.enterText(toolField('proposal_version'), '-1');
      await tester.enterText(toolField('proposal_tarball'), 'abcd');
      await tester.enterText(toolField('proposal_commit'), 'zz' * 20);
      await settleTool(tester);
      expect(find.text('Slot 14 already has a pending proposal'), findsOneWidget);
      expect(find.text('Version must be a positive integer'), findsOneWidget);
      expect(find.text('Hash must be 256 bits long'), findsOneWidget);
      expect(find.text('Hash must contain only hexadecimal characters'), findsOneWidget);
      await tester.tap(button);
      await settleTool(tester);
      expect(drivechain.calls, isEmpty);
    });

    testWidgets('goes out one time with each value, then the panel closes', (tester) async {
      await open(tester);
      await tester.enterText(toolField('proposal_slot'), '20');
      await tester.enterText(toolField('proposal_title'), 'New');
      await tester.enterText(toolField('proposal_description'), 'About it');
      await tester.enterText(toolField('proposal_version'), '2');
      await tester.enterText(toolField('proposal_tarball'), 'ab' * 32);
      await tester.enterText(toolField('proposal_commit'), 'cd' * 20);
      await tester.tap(button);
      await tester.pump();
      await tester.tapAt(tester.getCenter(find.byType(ModernButton)));
      await tester.pump();
      expect(drivechain.calls, [
        {
          #slot: 20,
          #title: 'New',
          #description: 'About it',
          #version: 2,
          #hashid1: 'ab' * 32,
          #hashid2: 'cd' * 20,
        },
      ]);
      drivechain.answer.complete(ProposeSidechainResponse(message: 'Proposal sent'));
      await settleTool(tester);
      expect(find.text('Proposal sent'), findsOneWidget);
      expect(key('propose_panel'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('keeps the form and shows the error when it fails', (tester) async {
      await open(tester);
      await tester.enterText(toolField('proposal_slot'), '20');
      await tester.enterText(toolField('proposal_title'), 'New');
      await tester.tap(button);
      await tester.pump();
      await tester.tap(key('modern_panel_close'));
      await tester.pump();
      drivechain.answer.completeError(Exception('no enforcer'));
      await settleTool(tester);
      expect(find.textContaining('Failed to propose sidechain: no enforcer'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
    });

    testWidgets('has a help panel that keeps the form', (tester) async {
      await open(tester);
      await tester.enterText(toolField('proposal_title'), 'New');
      await tapTool(tester, key('proposal_help'));
      expect(find.textContaining('These fields are optional'), findsOneWidget);
      await tapTool(tester, key('modern_panel_back'));
      expect(find.text('New'), findsOneWidget);
    });
  });
}
