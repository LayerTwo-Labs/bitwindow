import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  Future<void> open(WidgetTester tester, void Function(BuildContext context) show) async {
    await tester.pumpWidget(
      SailTheme(
        data: SailThemeData.lightTheme(
          SailColorScheme.orange,
          false,
          SailFontValues.inter,
          SailThemeStyle.bitwindowV2,
        ),
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(onPressed: () => show(context), child: const Text('open')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a side panel can hold a text field', (tester) async {
    await open(
      tester,
      (context) => showSailSidePanel(context, (context, close) => const SizedBox(width: 380, child: TextField())),
    );

    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField), 'text');
  });

  testWidgets('a sheet can hold a text field', (tester) async {
    await open(tester, (context) => showSailSheet<void>(context: context, builder: (context) => const TextField()));

    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField), 'text');
  });
}
