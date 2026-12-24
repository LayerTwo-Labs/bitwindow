import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  testWidgets('a squeezed dropdown keeps its label on one line', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 120,
                child: SailDropdownButton<String>(
                  items: const [SailDropdownItem(value: 'a', label: 'Japan Weekly (pending)')],
                  value: 'a',
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final label = tester.widget<Text>(find.text('Japan Weekly (pending)'));
    expect(label.maxLines, 1);
    expect(label.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
  });

  for (final variant in [null, ButtonVariant.outline]) {
    for (final enabled in [true, false]) {
      testWidgets('variant ${variant?.name}, enabled $enabled: a tap opens the menu only when enabled', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SailTheme(
              data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SailDropdownButton<String>(
                    items: const [SailDropdownItem(value: 'a', label: 'Row')],
                    value: null,
                    hint: 'Pick',
                    variant: variant,
                    enabled: enabled,
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Pick'));
        await tester.pumpAndSettle();

        expect(find.text('Row'), enabled ? findsOneWidget : findsNothing);
      });
    }
  }
}
