import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

final _field = TextEditingController(text: 'one two');
final _key = GlobalKey<AutoTabsRouterState>();

PageInfo _page(String name, {Widget? extra}) => PageInfo(
  name,
  builder: (_) => Material(child: Column(children: [Text(name), ?extra])),
);

final _tabs = PageInfo(
  'Tabs',
  builder: (_) => rootTabsRouter(
    key: _key,
    routes: const [PageRouteInfo('A'), PageRouteInfo('B'), PageRouteInfo('C')],
    builder: (context, child, _) => child,
  ),
);

class _Router extends RootStackRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(
      page: _tabs,
      initial: true,
      children: [
        AutoRoute(
          page: _page('A', extra: TextField(controller: _field)),
          initial: true,
        ),
        AutoRoute(page: _page('B')),
        AutoRoute(page: _page('C')),
      ],
    ),
  ];
}

void main() {
  late TabsRouter tabs;

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: _Router().config()));
    await tester.pumpAndSettle();
    tabs = _key.currentState!.controller!;
    bool handler(KeyEvent e) => handleTabKey(e, tabs);
    HardwareKeyboard.instance.addHandler(handler);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(handler));
  }

  Future<void> chord(WidgetTester tester, LogicalKeyboardKey mod, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(mod);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(mod);
    await tester.pumpAndSettle();
  }

  testWidgets('Ctrl+Right moves to the next tab and wraps', (tester) async {
    await pumpApp(tester);
    await chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowRight);
    expect(tabs.activeIndex, 1);
    await chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowRight);
    await chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowRight);
    expect(tabs.activeIndex, 0);
  });

  testWidgets('Ctrl+Left moves to the previous tab and wraps', (tester) async {
    await pumpApp(tester);
    await chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowLeft);
    expect(tabs.activeIndex, 2);
    await chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowLeft);
    expect(tabs.activeIndex, 1);
  });

  testWidgets('Alt+3 jumps to the third tab, Alt+9 past the end does nothing', (tester) async {
    await pumpApp(tester);
    await chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.digit3);
    expect(tabs.activeIndex, 2);
    expect(find.text('C'), findsOneWidget);
    await chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.digit9);
    expect(tabs.activeIndex, 2);
    await chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.digit1);
    expect(tabs.activeIndex, 0);
  });

  testWidgets('a named current group moves from there, and onSelect opens the group', (tester) async {
    await pumpApp(tester);
    final opened = <int>[];
    // The router shows the page of group 1, which belongs to group 2 at this time.
    tabs.setActiveIndex(1);
    await tester.pumpAndSettle();
    bool handler(KeyEvent e) => handleTabKey(e, tabs, current: 2, onSelect: opened.add);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    handler(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.digit2,
        logicalKey: LogicalKeyboardKey.digit2,
        timeStamp: Duration.zero,
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    handler(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.arrowRight,
        logicalKey: LogicalKeyboardKey.arrowRight,
        timeStamp: Duration.zero,
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    handler(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.digit3,
        logicalKey: LogicalKeyboardKey.digit3,
        timeStamp: Duration.zero,
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(opened, [1, 0, 2], reason: 'the key of the current group selects it again');
    expect(tabs.activeIndex, 1);
  });

  testWidgets('Ctrl+Shift+Right and Ctrl+Alt+3 keep the tab', (tester) async {
    await pumpApp(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.digit3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(tabs.activeIndex, 0);
  });

  testWidgets('in a text field Ctrl+Right jumps a word and keeps the tab', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    _field.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();
    await chord(tester, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.arrowRight);
    expect(tabs.activeIndex, 0);
    expect(_field.selection.baseOffset, greaterThan(0));
  });

  testWidgets('in a macOS text field Option+3 types and keeps the tab', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await pumpApp(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.digit3);
    expect(tabs.activeIndex, 0);
    debugDefaultTargetPlatformOverride = null;
  });
}
