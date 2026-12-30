import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

void main() {
  late List<String> ran;
  late Completer<dynamic>? pending;

  setUpAll(loadModernFonts);
  setUp(() {
    ran = [];
    pending = null;
  });

  ConsoleService service(String name, List<String> commands) => ConsoleService(
    name: name,
    commands: commands,
    execute: (command, args) async {
      ran.add([name, command, ...args].join(' '));
      if (pending case final pending?) {
        return pending.future;
      }
      return switch (command) {
        'getblockcount' => '902118',
        'getmempoolinfo' => {'loaded': true, 'size': 4210},
        _ => throw 'Method not found',
      };
    },
  );

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) => pumpModern(
    tester,
    QtPage(
      child: ModernToolPage(
        title: 'Console',
        children: (context) => [
          ModernFillSliver(
            child: ModernConsoleCard(
              child: ConsoleView(
                services: [
                  service('bitcoin-cli', ['help', 'getblockchaininfo', 'getblockcount', 'getmempoolinfo']),
                  service('enforcer-cli', ['help', 'GetChainTip']),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
    size: size,
    phone: phone,
    dark: dark,
    shell: true,
    onBack: () async {},
  );

  Future<void> run(WidgetTester tester, String command) async {
    await tester.enterText(find.byType(TextField), command);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  String input(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('shows every command first, and a tap puts it in the input', (tester) async {
    await show(tester);
    expect(find.text('Commands'), findsOneWidget);
    expect(find.text('help'), findsNWidgets(2));
    await modernShot('console-empty');

    await tester.tap(find.text('GetChainTip'));
    await tester.pump();
    expect(input(tester), 'GetChainTip ');
    expect(tester.widget<ModernField>(find.byType(ModernField)).hint, 'enforcer-cli');
  });

  testWidgets('a result stands under its grey command', (tester) async {
    await show(tester);
    await run(tester, 'getblockcount');
    await run(tester, 'getmempoolinfo');
    await run(tester, 'nosuch 1 2');

    expect(ran, ['bitcoin-cli getblockcount', 'bitcoin-cli getmempoolinfo', 'bitcoin-cli nosuch 1 2']);
    expect(input(tester), isEmpty);
    final command = tester.getRect(find.text('getblockcount'));
    final result = tester.getRect(find.text('902118'));
    expect(result.top, greaterThanOrEqualTo(command.bottom));
    expect(result.left, command.left);
    final colors = SailTheme.of(tester.element(find.byType(ConsoleView))).colors;
    expect(tester.widget<Text>(find.text('getblockcount')).style!.color, colors.textSecondary);
    expect(
      tester.widget<SelectableText>(find.widgetWithText(SelectableText, 'Error: Method not found')).style!.color,
      colors.error,
    );
    await modernShot('console');
  });

  testWidgets('the send button runs the command, which spins until it answers', (tester) async {
    pending = Completer();
    await show(tester);
    await tester.enterText(find.byType(TextField), 'getblockcount');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Run'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    pending!.complete('902118');
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('902118'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('Tab completes, Escape hides the matches and the arrows walk the history', (tester) async {
    await show(tester);
    await run(tester, 'getblockcount');
    await run(tester, 'getmempoolinfo');

    await tester.enterText(find.byType(TextField), 'getblock');
    await tester.pump();
    expect(find.text('getblockchaininfo'), findsOneWidget);
    expect(find.text('tab'), findsOneWidget);
    await modernShot('console-suggestions');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('getblockchaininfo'), findsNothing);

    await tester.enterText(find.byType(TextField), 'getmem');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(input(tester), 'getmempoolinfo ');

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(input(tester), 'getblockcount');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    expect(input(tester), 'getmempoolinfo');
  });

  modernWindows.forEach((suffix, window) {
    testWidgets('fits: console_$suffix', (tester) async {
      await show(tester, size: window.size, phone: window.phone, dark: window.dark);
      await run(tester, 'getblockcount');
      await run(tester, 'getmempoolinfo');
      await tester.enterText(find.byType(TextField), 'get');
      await tester.pump();
      expect(tester.takeException(), isNull);
      await modernShot('console-fit_$suffix');
    });
  });
}
