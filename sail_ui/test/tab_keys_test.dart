import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

final _field = TextEditingController(text: 'one two');

// The router order of a Thunder window: Transfer, Explorer, BMM, Home, Console, Settings, Withdrawal Explorer.
const _names = ['Transfer', 'Explorer', 'BMM', 'Home', 'Console', 'Settings', 'Withdrawals'];

// The on-screen tabs: Parent Chain (Transfer, Withdrawals, BMM), Home, Explorer, Console, Settings.
const _groups = [
  [0, 6, 2],
  [3],
  [1],
  [4],
  [5],
];

void main() {
  late TabsRouter tabs;

  Future<void> pump(
    WidgetTester tester, {
    List<List<int>>? groups = _groups,
    List<bool>? enabled,
    Widget Function(Widget app)? wrap,
  }) async {
    final router = RootStackRouter.build(
      routes: [
        NamedRouteDef(
          name: 'Tabs',
          initial: true,
          builder: (context, data) => AutoTabsRouter(
            routes: [for (final name in _names) NamedRoute(name)],
            builder: (context, child) {
              tabs = AutoTabsRouter.of(context);
              return TopTabKeys(
                tabs: tabs,
                groups: groups,
                enabled: enabled,
                child: Material(child: child),
              );
            },
          ),
          children: [
            for (final name in _names)
              NamedRouteDef(
                name: name,
                builder: (_, _) => Column(
                  children: [
                    Text(name),
                    if (name == 'Home') TextField(controller: _field),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
    final app = MaterialApp.router(routerConfig: router.config());
    await tester.pumpWidget(wrap?.call(app) ?? app);
    await tester.pumpAndSettle();
  }

  Future<void> chord(WidgetTester tester, LogicalKeyboardKey mod, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(mod);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(mod);
    await tester.pumpAndSettle();
  }

  Future<void> right(WidgetTester tester) =>
      chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowRight);
  Future<void> left(WidgetTester tester) => chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowLeft);
  Future<void> alt(WidgetTester tester, LogicalKeyboardKey digit) => chord(tester, LogicalKeyboardKey.altLeft, digit);

  testWidgets('Ctrl+Right leaves a group as a whole, and lands on the first index of the next', (tester) async {
    await pump(tester);
    expect(tabs.activeIndex, 0);
    await right(tester);
    expect(tabs.activeIndex, 3, reason: 'Transfer to Home');

    tabs.setActiveIndex(6);
    await tester.pumpAndSettle();
    await right(tester);
    expect(tabs.activeIndex, 3, reason: 'Withdrawals to Home');
    await right(tester);
    expect(tabs.activeIndex, 1, reason: 'Home to Explorer, in on-screen order');
  });

  testWidgets('Ctrl+Left goes back to Transfer, and wraps to Settings', (tester) async {
    await pump(tester);
    tabs.setActiveIndex(3);
    await tester.pumpAndSettle();
    await left(tester);
    expect(tabs.activeIndex, 0);
    await left(tester);
    expect(tabs.activeIndex, 5);
  });

  testWidgets('Alt+N picks the Nth group; past the end does nothing; inside its group it stays', (tester) async {
    await pump(tester);
    await alt(tester, LogicalKeyboardKey.digit2);
    expect(tabs.activeIndex, 3);
    await alt(tester, LogicalKeyboardKey.digit6);
    expect(tabs.activeIndex, 3);
    tabs.setActiveIndex(2);
    await tester.pumpAndSettle();
    await alt(tester, LogicalKeyboardKey.digit1);
    expect(tabs.activeIndex, 2, reason: 'Parent Chain keeps the open sub-tab');
  });

  testWidgets('disabled groups are skipped by Ctrl+arrows and ignored by Alt+N', (tester) async {
    await pump(tester, enabled: [true, false, false, false, false]);
    await right(tester);
    expect(tabs.activeIndex, 0);
    await left(tester);
    expect(tabs.activeIndex, 0);
    await alt(tester, LogicalKeyboardKey.digit3);
    expect(tabs.activeIndex, 0);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, enabled: [true, true, false, true, true]);
    await right(tester);
    await right(tester);
    expect(tabs.activeIndex, 4, reason: 'Home skips Explorer to Console');
  });

  testWidgets('with no groups each router index is a tab', (tester) async {
    await pump(tester, groups: null);
    await right(tester);
    expect(tabs.activeIndex, 1);
    await alt(tester, LogicalKeyboardKey.digit7);
    expect(tabs.activeIndex, 6);
    await right(tester);
    expect(tabs.activeIndex, 0);
  });

  testWidgets('Ctrl+Shift and Ctrl+Alt are ignored, and a text field keeps Ctrl+Right', (tester) async {
    await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await right(tester);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await alt(tester, LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(tabs.activeIndex, 0);

    tabs.setActiveIndex(3);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    _field.selection = const TextSelection.collapsed(offset: 0);
    await right(tester);
    expect(tabs.activeIndex, 3);
    expect(_field.selection.baseOffset, greaterThan(0));
  });

  testWidgets('the keys rest while a dialog of an outer navigator covers the page', (tester) async {
    final outer = GlobalKey<NavigatorState>();
    await pump(
      tester,
      wrap: (app) => MaterialApp(navigatorKey: outer, home: app),
    );
    final before = tabs.activeIndex;
    showDialog<void>(context: outer.currentContext!, builder: (_) => const Text('dialog'));
    await tester.pumpAndSettle();
    await right(tester);
    expect(tabs.activeIndex, before);

    outer.currentState!.pop();
    await tester.pumpAndSettle();
    await right(tester);
    expect(tabs.activeIndex, isNot(before));
  });

  testWidgets('the keys rest while a dialog covers the route', (tester) async {
    await pump(tester);
    showDialog<void>(context: tester.element(find.text('Transfer')), builder: (_) => const Text('dialog'));
    await tester.pumpAndSettle();
    await right(tester);
    expect(tabs.activeIndex, 0);
  });
}
