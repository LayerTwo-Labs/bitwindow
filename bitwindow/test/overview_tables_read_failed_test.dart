import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/widgets/chain_activity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget sized(Widget child) => SizedBox(width: 1400, height: 600, child: child);

  testWidgets('an empty table after a good read says that the chain has none', (tester) async {
    await tester.pumpSailPage(
      sized(
        const Column(
          children: [
            Expanded(child: LatestTransactionTable(entries: [])),
            Expanded(child: LatestBlocksTable(blocks: [])),
            Expanded(child: ChainActivityTable(entries: [])),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No transactions yet'), findsOneWidget);
    expect(find.text('No blocks yet'), findsOneWidget);
    expect(find.text('No blocks or transactions yet'), findsOneWidget);
  });

  testWidgets('an empty table after a failed read says nothing about the chain', (tester) async {
    await tester.pumpSailPage(
      sized(
        const Column(
          children: [
            Expanded(child: LatestTransactionTable(entries: [], readFailed: true)),
            Expanded(child: LatestBlocksTable(blocks: [], readFailed: true)),
            Expanded(child: ChainActivityTable(entries: [], readFailed: true)),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No transactions yet'), findsNothing);
    expect(find.text('No blocks yet'), findsNothing);
    expect(find.text('No blocks or transactions yet'), findsNothing);
    expect(find.text('Height'), findsNWidgets(2), reason: 'the headers stay');
    expect(find.text('Detail'), findsOneWidget, reason: 'the headers stay');
  });
}
