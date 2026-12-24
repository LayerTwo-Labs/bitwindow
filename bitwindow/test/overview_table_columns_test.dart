import 'dart:io';

import 'package:bitwindow/main.dart' show SubWindowTypes;
import 'package:bitwindow/pages/overview_page.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final v2 = SailThemeData.lightTheme(SailColorScheme.orange, false, SailFontValues.inter, SailThemeStyle.bitwindowV2);
  final time = Timestamp.fromDateTime(DateTime(2026, 12, 10, 16, 56, 13));
  const blockHash = '755d0de198a38b9cfa234804fda288ac13f2c14b9bb4727599d512ab1502375c';

  Future<void> pump(WidgetTester tester, Widget table) async {
    SailStyleValues.phoneLayoutOverride = false;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    await tester.pumpSailPage(
      SailTheme(
        data: v2,
        child: SizedBox(width: 700, height: 400, child: table),
      ),
    );
    await tester.pumpAndSettle();
  }

  void expectOwnColumn(WidgetTester tester, String header, String value) {
    final cell = find.text(value);
    expect(cell, findsOneWidget, reason: '$value must be a cell of its own');
    expect(
      tester.getTopLeft(cell).dx,
      closeTo(tester.getTopLeft(find.text(header)).dx, 2),
      reason: '$value must start under $header',
    );
  }

  testWidgets('latest transactions keep each value in its own column', (tester) async {
    const txid = '8c1f0a3e9b7d4e52a6f1c0d93b2e7a845f6c1d0e2b3a4c5d6e7f8091a2b3c4d5';
    await pump(
      tester,
      LatestTransactionTable(
        entries: [
          RecentTransaction(txid: txid, feeSats: Int64(226), virtualSize: 141, time: time, confirmedInBlock: 1022814),
        ],
      ),
    );

    for (final (header, value) in [
      ('Time', 'Dec 10 16:56'),
      ('Fee', '226'),
      ('TxID', '8c1f0a3e...a2b3c4d5'),
      ('Size', '141'),
      ('Height', '1022814'),
    ]) {
      expectOwnColumn(tester, header, value);
    }
    expect(find.textContaining('·'), findsNothing);
  });

  final block = Block(height: 1022814, hash: blockHash, blockTime: time, txids: ['coinbase'], txCount: 1);

  testWidgets('latest blocks keep each value in its own column', (tester) async {
    await pump(tester, LatestBlocksTable(blocks: [block]));

    expectOwnColumn(tester, 'Time', 'Dec 10 16:56');
    expectOwnColumn(tester, 'Height', '1022814');
    expectOwnColumn(tester, 'Block Hash', '755d0de1...1502375c');
    expectOwnColumn(tester, 'Txs', '1');
  });

  group('a latest block opens the block explorer', () {
    late List<(String, Map<String, dynamic>)> opened;

    setUp(() async {
      opened = [];
      final windows = await WindowProvider.newInstance(File('/data/bitwindow.log'), Directory('/data'))
        ..desktopWindows = false
        ..openInApp = (window, arguments) async => opened.add((window.identifier, arguments));
      GetIt.I.allowReassignment = true;
      GetIt.I.registerSingleton<WindowProvider>(windows);
    });

    tearDown(() => GetIt.I.unregister<WindowProvider>());

    for (final style in SailThemeStyle.values) {
      testWidgets('on a double click and from the right-click menu in the ${style.name} theme', (tester) async {
        SailStyleValues.phoneLayoutOverride = false;
        addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
        await tester.pumpSailPage(
          SizedBox(width: 700, height: 400, child: LatestBlocksTable(blocks: [block])),
          style: style,
        );
        await tester.pumpAndSettle();
        expect(find.byType(SailRowMenuButton), findsNothing, reason: 'right click opens the menu');
        final height = style == SailThemeStyle.classic ? '1,022,814' : '1022814';

        await tester.tap(find.text(height));
        await tester.pump(kDoubleTapMinTime);
        await tester.tap(find.text(height));
        await tester.pumpAndSettle();
        expect(opened.single.$1, SubWindowTypes.blockExplorerId);
        expect(opened.single.$2, {'block_hash': blockHash});

        await tester.tap(find.text('755d0de1...1502375c'), buttons: kSecondaryButton);
        await tester.pumpAndSettle();
        expect(find.text('Copy'), findsOneWidget);
        await tester.tap(find.text('View on Block Explorer'));
        await tester.pumpAndSettle();
        expect(opened, hasLength(2));
        expect(opened.last.$2, {'block_hash': blockHash});
      });
    }

    testWidgets('Copy copies the full hash', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pump(tester, LatestBlocksTable(blocks: [block]));

      await tester.tap(find.text('755d0de1...1502375c'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      expect(copied, blockHash);
    });
  });

  test('a hash shows its first and last 8 characters', () {
    expect(shortHash(blockHash), '755d0de1...1502375c');
    expect(shortHash('hash1'), 'hash1');
  });
}
