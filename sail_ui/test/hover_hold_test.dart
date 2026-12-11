import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  testWidgets('an open dropdown counts as an open menu under a hover hold', (tester) async {
    final openMenus = ValueNotifier(0);
    addTearDown(openMenus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
          child: Scaffold(
            body: HoverHold(
              openMenus: openMenus,
              child: Center(
                child: SailDropdownButton<String>(
                  value: 'a',
                  items: const [
                    SailDropdownItem(value: 'a', label: 'Alpha'),
                    SailDropdownItem(value: 'b', label: 'Beta'),
                  ],
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(openMenus.value, 1);

    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(openMenus.value, 0);
  });
}
