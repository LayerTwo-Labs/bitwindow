import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:zside/widgets/containers/tabs/dashboard_tab_widgets.dart';

import 'test_utils.dart';

void main() {
  setUpAll(() async {
    await registerTestDependencies();
  });

  Future<void> open(
    WidgetTester tester,
    Future<void> Function(BuildContext context) show,
  ) async {
    await tester.pumpWidget(
      SailTheme(
        data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, SailThemeStyle.classic),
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

  Future<void> failed(BuildContext context) => showSendFailedDialog(context, error: 'not enough coins');

  testWidgets('a failed send shows its error in a dialog', (tester) async {
    await open(tester, failed);
    expect(find.byType(ModernPanel), findsNothing);
    expect(find.text('Could not execute withdrawal'), findsOneWidget);
    expect(find.text('not enough coins'), findsOneWidget);
  });
}
