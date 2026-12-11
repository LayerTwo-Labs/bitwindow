import 'package:bitwindow/sidechains/chain_status_bar.dart';

import 'dart:io';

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
  final List<BundleRecord> bundles;
  final Map<String, int> votes;

  _History(this.bundles, [this.votes = const {}]);

  @override
  bool get loaded => true;

  @override
  int? votesOf(String m6id) => votes[m6id];

  @override
  int get voteThreshold => 13150;

  @override
  BundleRecord? get leading => bundles.where((b) => (votes[b.m6id] ?? 0) > 0).lastOrNull;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  String? banner({WithdrawalHistoryProvider? history, pb.GetWithdrawalsResponse? next, int? blockCount}) =>
      bundleBanner(history: history, next: next, blockCount: blockCount);

  test('the bundle text follows the Qt sidechain wallet', () {
    expect(banner(), isNull, reason: 'nothing read yet');
    expect(banner(next: pb.GetWithdrawalsResponse(), blockCount: 23), 'Bundle: None yet. Waiting for withdrawals.');
    expect(
      banner(
        next: pb.GetWithdrawalsResponse(bundle: pb.WithdrawalBundle(present: true, m6id: 'ab' * 32)),
      ),
      'Bundle: ${'ab' * 32}',
      reason: 'the whole hash, as Qt shows it',
    );
    expect(banner(next: pb.GetWithdrawalsResponse(bundle: pb.WithdrawalBundle(present: true))), 'Bundle: Pending');
    expect(
      banner(next: pb.GetWithdrawalsResponse(lastFailedHeight: 20), blockCount: 21),
      'Bundle: None right now. Next in: 3 blocks.',
    );
    expect(
      banner(next: pb.GetWithdrawalsResponse(lastFailedHeight: 20), blockCount: 24),
      'Bundle: None yet. Waiting for withdrawals.',
      reason: 'the failure gap has passed',
    );
  });

  test('a past bundle reads "None right now", and the leading bundle shows its hash in display order', () {
    const old = BundleRecord(m6id: '01', height: 5, status: BundleStatus.paidOut);
    expect(banner(history: _History([old])), 'Bundle: None right now. Waiting for withdrawals.');
    expect(banner(history: _History([])), 'Bundle: None yet. Waiting for withdrawals.');

    final id = '00' * 31 + 'ff';
    final pending = BundleRecord(m6id: id, height: 9, status: BundleStatus.pending);
    expect(banner(history: _History([old, pending], {id: 3})), 'Bundle: ${txidOrder(id)}');
  });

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
          (e.widget is Text ? (e.widget as Text).data! : 'dot', tester.getTopLeft(find.byWidget(e.widget)).dx),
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
