import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

class _Row extends StatefulWidget {
  const _Row();

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  String value = 'abc';

  @override
  Widget build(BuildContext context) => ModernSavedRow(
    label: 'Key',
    hint: 'Enter a key',
    value: value,
    onSave: (text) async {
      setState(() => value = text.toUpperCase());
      return null;
    },
  );
}

void main() {
  testWidgets('a save that changes the text shows the stored text and no Save', (tester) async {
    await pumpModern(tester, const _Row());
    await tester.enterText(find.byType(EditableText), 'xyz');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('XYZ'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
  });
}
