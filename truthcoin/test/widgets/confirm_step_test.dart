import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/widgets/confirm_trade.dart';

import '../../../sail_ui/test/modern_harness.dart';

void main() {
  testWidgets('a confirm stands over the open panel, and Back leaves that panel', (tester) async {
    late BuildContext page;
    await pumpModern(
      tester,
      ModernColumns(
        child: Builder(
          builder: (context) {
            page = context;
            return const SizedBox.expand();
          },
        ),
      ),
      size: const Size(1400, 900),
    );
    await ModernColumns.show(
      page,
      (context, close) => ModernPanel(title: 'Channel', close: close, children: const [ModernText('channel c9')]),
    );
    await tester.pumpAndSettle();

    final answer = confirmStepInPanel(page, title: 'Open the Channel', action: 'Open', rows: const [('Fee', '1')]);
    await tester.pumpAndSettle();
    expect(find.text('Confirm Open'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('modern_panel_back')));
    await tester.pumpAndSettle();
    expect(await answer, isFalse);
    expect(find.text('channel c9'), findsOneWidget);
  });
}
