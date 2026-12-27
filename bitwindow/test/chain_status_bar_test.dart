import 'dart:io';

import 'package:bitwindow/sidechains/chain_status_bar.dart';
import 'package:bitwindow/widgets/last_block_age.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sidechain_core/mocks/mocks.dart';

import 'test_utils.dart';

/// A Thunder node with two peers.
class _TwoPeers extends MockThunderRPC {
  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async => method == 'list_peers' ? [{}, {}] : null;
}

class _History extends ChangeNotifier implements WithdrawalHistoryProvider {
  @override
  pb.GetWithdrawalsResponse? own = pb.GetWithdrawalsResponse();

  @override
  final String? current;

  @override
  final List<String> attacks;

  @override
  final List<String> abandoned;

  @override
  bool get hasWarning => attacks.isNotEmpty || abandoned.isNotEmpty;

  @override
  final String? nodeError;

  @override
  bool get unjudged => nodeError != null;

  _History({this.current, this.attacks = const [], this.abandoned = const [], this.nodeError});

  @override
  int? votesOf(String m6id) => 7;

  @override
  int get voteThreshold => 13150;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sync extends ChangeNotifier implements SyncProvider {
  MainchainSyncPhase phase = MainchainSyncPhase.values.first;

  @override
  SyncInfo? sidechainSyncInfo(Binary chain) =>
      SyncInfo(progressCurrent: 120, progressGoal: 902118, lastBlockAt: null, mainchainSyncPhase: phase);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('the last block age reads in long units, as the Qt wallet does', () {
    expect(niceTimeOffset(const Duration(seconds: 1)), '1 second');
    expect(niceTimeOffset(const Duration(seconds: 3)), '3 seconds');
    expect(niceTimeOffset(const Duration(minutes: 119)), '119 minutes');
    expect(niceTimeOffset(const Duration(hours: 2)), '2 hours');
    expect(niceTimeOffset(const Duration(days: 3)), '3 days');
    expect(niceTimeOffset(const Duration(days: 30)), '4 weeks');
    expect(niceTimeOffset(const Duration(days: 380)), '1 year and 2 weeks');
    expect(niceTimeOffset(const Duration(seconds: -4)), '0 seconds', reason: 'a clock skew reads as now');
  });

  group('leading segments', () {
    late Directory appDir;
    late _TwoPeers rpc;

    setUp(() async {
      await GetIt.I.reset();
      appDir = await Directory.systemTemp.createTemp('status-bar');
      rpc = _TwoPeers()..setConnected(true);
      GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
      GetIt.I.registerSingleton<SidechainRPC>(rpc);
      GetIt.I.registerSingleton<ThunderRPC>(rpc);
      // ignore: invalid_use_of_visible_for_testing_member
      GetIt.I.registerSingleton<BinaryProvider>(BinaryProvider.test(appDir: appDir, binaries: [Thunder()]));
    });

    tearDown(() async {
      await GetIt.I.reset();
      await appDir.delete(recursive: true);
    });

    Future<List<Object>> pumpBar(WidgetTester tester, List<Widget> leading) async {
      await tester.pumpSailPage(
        ChainStatusBar(chain: () => Thunder(), onOpenBundles: () {}, leading: leading),
      );
      await tester.pump(const Duration(milliseconds: 10));
      final bar = find.byKey(const ValueKey('chain_status_bar'));
      final parts = [
        for (final e
            in find
                .descendant(of: bar, matching: find.byWidgetPredicate((w) => w is Text || w is DividerDot))
                .evaluate())
          (
            e.widget is Text ? (e.widget as Text).data! : 'dot',
            (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dx,
          ),
      ]..sort((a, b) => a.$2.compareTo(b.$2));
      await tester.pumpWidget(const SizedBox());
      // A DividerDot draws its own text.
      return [
        for (final (label, _) in parts)
          if (label != '|') label,
      ];
    }

    testWidgets('a leading segment comes first, then a divider', (tester) async {
      expect(await pumpBar(tester, [const Text('BTC: 12')]), ['BTC: 12', 'dot', '2 peers']);
    });

    testWidgets('the bar names the chain\'s own bundle, and glows red while an attack is voted on', (tester) async {
      final mine = 'ab' * 32;
      GetIt.I.registerSingleton<WithdrawalHistoryProvider>(_History(current: mine, attacks: ['cd' * 32]));
      final parts = await pumpBar(tester, []);
      expect(parts, ["ATTACK: bundle ${'cd' * 8}… is not this chain's", 'dot', 'Bundle: $mine', 'dot', '2 peers']);
    });

    testWidgets('a chain with no bundle reads None yet, whatever the mainchain votes on', (tester) async {
      GetIt.I.registerSingleton<WithdrawalHistoryProvider>(_History());
      expect(await pumpBar(tester, []), ['Bundle: None yet. Waiting for withdrawals.', 'dot', '2 peers']);
    });

    testWidgets('the headers of the mainchain do not count as blocks of the chain', (tester) async {
      final sync = _Sync();
      GetIt.I.registerSingleton<SyncProvider>(sync);
      expect(await pumpBar(tester, []), ['120 blocks', 'dot', '2 peers']);
      sync.phase = MainchainSyncPhase.values.last;
      expect(await pumpBar(tester, []), ['2 peers']);
    });

    testWidgets('a narrow card shows the whole line on more lines', (tester) async {
      GetIt.I.registerSingleton<WithdrawalHistoryProvider>(_History(current: 'ab' * 32));
      await tester.pumpSailPage(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 260,
            child: ChainStatusBar(
              chain: () => Thunder(),
              onOpenBundles: () {},
              leading: const [Text('100 000 blocks in the chain')],
              inCard: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 10));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.textContaining('Bundle:')).width, greaterThan(100));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a bundle the chain gave up shows its own alert', (tester) async {
      GetIt.I.registerSingleton<WithdrawalHistoryProvider>(_History(abandoned: ['cd' * 32]));
      final parts = await pumpBar(tester, []);
      expect(parts.first, "DROPPED: bundle ${'cd' * 8}… is no longer this chain's");
    });

    testWidgets('a node that cannot judge the bundles reads Unknown', (tester) async {
      GetIt.I.registerSingleton<WithdrawalHistoryProvider>(_History(nodeError: 'Method not found'));
      expect(await pumpBar(tester, []), ['Bundle: Unknown', 'dot', '2 peers']);
    });

    testWidgets('no leading segment leaves the bar as it was', (tester) async {
      expect(await pumpBar(tester, []), ['2 peers']);
    });

    testWidgets('a stopped node shows no segment', (tester) async {
      rpc.setConnected(false);
      final parts = await pumpBar(tester, [const Text('BTC: 12')]);
      expect(parts, isNot(contains('BTC: 12')));
      expect(parts, isNot(contains('2 peers')));
    });
  });
}
