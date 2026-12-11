import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

Widget _classic(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: SailTheme(
    data: SailThemeData.lightTheme(SailColorScheme.orange, false, SailFontValues.ibmMono, SailThemeStyle.classic),
    child: Center(child: child),
  ),
);

Text _label(WidgetTester tester, String text) =>
    tester.widgetList<Text>(find.byType(Text)).firstWhere((t) => t.data == text);

void main() {
  testWidgets('a label is bold and keeps its case', (tester) async {
    await tester.pumpWidget(_classic(SailButton(label: 'Create market', onPressed: () async {})));

    expect(_label(tester, 'Create market').style?.fontWeight, SailStyleValues.boldWeight);
  });

  testWidgets('a plain label keeps its case and the regular weight', (tester) async {
    await tester.pumpWidget(_classic(SailButton(label: 'Create market', plainLabel: true, onPressed: () async {})));

    expect(_label(tester, 'Create market').style?.fontWeight, FontWeight.w400);
  });
}
