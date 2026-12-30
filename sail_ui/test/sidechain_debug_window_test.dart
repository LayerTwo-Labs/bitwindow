import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

class _Rpc implements SidechainRPC {
  @override
  Future<dynamic> callRAW(String method, [List<dynamic>? params]) async => [
    {'address': '203.0.113.7:4009', 'status': 'Connected'},
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('offline');
}

void main() {
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<BinaryProvider>(
      BinaryProvider.test(appDir: Directory.systemTemp, binaries: [BitcoinCore(), Enforcer()]),
    );
  });

  tearDown(() async => GetIt.I.reset());

  Future<void> pumpWindow(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(960, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      SailTheme(
        data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, SailThemeStyle.classic),
        child: MaterialApp(
          home: Scaffold(
            body: SidechainDebugWindow(rpc: _Rpc(), sidechainName: 'Thunder'),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('Classic shows folder tabs with no card around them', (tester) async {
    await pumpWindow(tester);

    expect(find.byType(InlineTabBar), findsOneWidget);
    expect(find.byType(SailCard), findsNothing);
    await tester.tap(find.text('Processes'));
    await tester.pump();
    expect(find.text('Binaries'), findsOneWidget);
    expect(find.byType(SailStatusDot), findsNWidgets(2));

    await tester.tap(find.text('Peers'));
    await tester.pump();
    await tester.pump();
    expect(find.text('203.0.113.7:4009'), findsOneWidget);
    await tester.tap(find.widgetWithText(SailButton, 'Connect Peer'));
    await tester.pumpAndSettle();
    expect(find.text('Connect to Peer'), findsOneWidget);
  });
}
