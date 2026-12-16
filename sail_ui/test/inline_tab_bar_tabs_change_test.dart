import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

TabItem _tab(String label) => TabItem(label: label, child: Text('$label page'));

final _long = [
  for (final label in ['A', 'B', 'C', 'D', 'E', 'F']) _tab(label),
];
final _short = [
  _tab('A'),
  MultiSelectTabItem(title: 'Tools', items: [_tab('E'), _tab('F')]),
];

void main() {
  Future<GlobalKey<InlineTabBarState>> pump(
    WidgetTester tester,
    List<TabItem> tabs,
    GlobalKey<InlineTabBarState> key,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: Scaffold(
            body: SizedBox(
              width: 800,
              height: 400,
              child: InlineTabBar(key: key, tabs: tabs),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return key;
  }

  testWidgets('a shorter tab list keeps the open page when a menu item shows it', (tester) async {
    final key = await pump(tester, _long, GlobalKey<InlineTabBarState>());
    key.currentState!.setIndex(5, null);
    await tester.pumpAndSettle();
    expect(find.text('F page'), findsOneWidget);

    await pump(tester, _short, key);

    expect(tester.takeException(), isNull);
    expect(find.text('F page'), findsOneWidget);
  });

  testWidgets('a shorter tab list with no tab for the open page opens the first tab', (tester) async {
    final key = await pump(tester, _long, GlobalKey<InlineTabBarState>());
    key.currentState!.setIndex(3, null);
    await tester.pumpAndSettle();

    await pump(tester, _short, key);

    expect(tester.takeException(), isNull);
    expect(find.text('A page'), findsOneWidget);
  });

  testWidgets('a parent that picks the tab keeps it open when its label changes', (tester) async {
    Future<void> pumpControlled(String label) => tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: Scaffold(
            body: SizedBox(
              width: 800,
              height: 400,
              child: InlineTabBar(tabs: [_tab('Create'), _tab(label)], selectedIndex: 1),
            ),
          ),
        ),
      ),
    );

    await pumpControlled('Draft');
    await tester.pumpAndSettle();
    expect(find.text('Draft page'), findsOneWidget);

    await pumpControlled('Rent');
    await tester.pumpAndSettle();

    expect(find.text('Rent page'), findsOneWidget);
    expect(find.text('Create page'), findsNothing);
  });

  test('tabSelectionForLabel finds a tab, a menu item, or the first tab', () {
    expect(tabSelectionForLabel(_short, 'A'), (index: 0, subItem: null));
    expect(tabSelectionForLabel(_short, 'E'), (index: 1, subItem: 'E'));
    expect(tabSelectionForLabel(_short, 'Z'), (index: 0, subItem: null));
  });
}
