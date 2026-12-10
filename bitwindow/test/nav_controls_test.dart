import 'package:bitwindow/widgets/nav_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

Future<void> _pump(WidgetTester tester, {bool? inQuoteBar}) async {
  await tester.binding.setSurfaceSize(const Size(1024, 300));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  const bar = BitwindowQuoteBar();
  await tester.pumpWidget(
    SailTheme(
      data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
      child: MaterialApp(
        home: Scaffold(
          body: inQuoteBar == null
              ? bar
              : NavControls(
                  wallet: const Text('wallet-dropdown'),
                  network: const Text('network-dropdown'),
                  inQuoteBar: inQuoteBar,
                  child: bar,
                ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUp(() {
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
  });

  tearDown(() async => GetIt.I.reset());

  testWidgets('the quote bar holds network, wallet, Telegram and notifications', (tester) async {
    await _pump(tester, inQuoteBar: true);

    expect(tester.takeException(), isNull);
    for (final text in ['Network:', 'network-dropdown', 'Wallet:', 'wallet-dropdown']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Open Telegram'), findsWidgets);
    expect(find.text('Set Notifications'), findsWidgets);
  });

  testWidgets('the quote bar is bare while the controls sit in the top nav', (tester) async {
    await _pump(tester, inQuoteBar: false);
    expect(find.text('Network:'), findsNothing);
    expect(find.text('wallet-dropdown'), findsNothing);
  });

  testWidgets('the quote bar is bare outside the root page', (tester) async {
    await _pump(tester);
    expect(find.byType(QuoteBarControls), findsNothing);
    expect(find.byType(QuoteBar), findsOneWidget);
  });
}
