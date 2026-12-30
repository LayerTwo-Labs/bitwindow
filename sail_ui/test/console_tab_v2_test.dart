import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/console_tab_page.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'modern_harness.dart';

void main() {
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<FormatterProvider>(BtcFormatter());
  });

  for (final style in SailThemeStyle.values) {
    testWidgets('the console tab sits in one card in the $style style', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SailTheme(
            data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style),
            child: const Scaffold(body: ConsoleTabPage()),
          ),
        ),
      );
      await tester.pump();

      final console = find.byType(CLIConsoleView);
      final classic = style == SailThemeStyle.classic;
      expect(console, findsOneWidget);
      expect(find.ancestor(of: console, matching: find.byType(SailCard)), classic ? findsOneWidget : findsNothing);
      expect(
        find.descendant(of: console, matching: find.byType(ModernConsoleCard)),
        classic ? findsNothing : findsOneWidget,
      );
      expect(find.text('Console'), classic ? findsNothing : findsOneWidget);
    });
  }

  Future<void> pumpConsole(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
          child: const Scaffold(body: ConsoleTabPage()),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the console of a chain offers the CLI of that chain', (tester) async {
    GetIt.I.registerSingleton<SidechainRPC>(MockThunderRPC());

    await pumpConsole(tester);

    expect(tester.widget<CLIConsoleView>(find.byType(CLIConsoleView)).sidechain, BinaryType.BINARY_TYPE_THUNDER);
  });

  testWidgets('a console with no chain leaves the choice of CLI open', (tester) async {
    await pumpConsole(tester);

    expect(tester.widget<CLIConsoleView>(find.byType(CLIConsoleView)).sidechain, isNull);
  });
}
