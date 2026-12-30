import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

final _first = PageInfo('First', builder: (_) => const Text('first'));
final _second = PageInfo(
  'Second',
  builder: (_) => ModernColumns(
    child: Builder(
      builder: (context) => TextButton(
        onPressed: () => ModernColumns.show(
          context,
          (context, close) => ModernPanel(title: 'Panel', close: close, children: const []),
        ),
        child: const Text('open'),
      ),
    ),
  ),
);
final _tabs = PageInfo(
  'Tabs',
  builder: (_) => rootTabsRouter(
    routes: const [PageRouteInfo('First'), PageRouteInfo('Second')],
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
        AutoRoute(page: _first, initial: true),
        AutoRoute(page: _second),
      ],
    ),
  ];
}

SailThemeData _theme(SailThemeStyle style) =>
    SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style);

void main() {
  setUp(() async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
  });

  tearDown(GetIt.I.reset);

  testWidgets('the panel of a hidden tab opens no sheet until the tab shows', (tester) async {
    final config = _Router().config();
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpWidget(
      SailTheme(
        data: _theme(SailThemeStyle.bitwindowV2),
        child: MaterialApp.router(
          routerConfig: config,
          builder: (context, child) => Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tabs = AutoTabsRouter.of(tester.element(find.text('first')))..setActiveIndex(1);
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Panel'), findsOneWidget);

    tabs.setActiveIndex(0);
    await tester.pumpAndSettle();
    SailStyleValues.phoneLayoutOverride = true;
    tester.view.physicalSize = const Size(600, 800);
    tester.element(find.byType(ModernColumns, skipOffstage: false)).markNeedsBuild();
    await tester.pumpAndSettle();
    expect(find.text('Panel'), findsNothing);

    tabs.setActiveIndex(1);
    await tester.pumpAndSettle();
    expect(find.text('Panel'), findsOneWidget);
  });

  testWidgets('a full-screen panel closes when the look changes to Classic', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    final style = ValueNotifier(SailThemeStyle.bitwindowV2);
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: style,
        builder: (context, style, _) => SailTheme(
          data: _theme(style),
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => ModernPage.open(
                  context,
                  (context, close) => ModernPanel(title: 'Panel', close: close, children: const []),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Panel'), findsOneWidget);
    style.value = SailThemeStyle.classic;
    await tester.pumpAndSettle();
    expect(find.text('Panel'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a late close of a panel keeps the panel that replaced it', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    late Future<void> Function() closeFirst;
    await tester.pumpWidget(
      SailTheme(
        data: _theme(SailThemeStyle.bitwindowV2),
        child: const MaterialApp(
          home: Scaffold(
            body: ModernColumns(child: SizedBox(key: ValueKey('page'))),
          ),
        ),
      ),
    );
    final page = tester.element(find.byKey(const ValueKey('page')));
    ModernPanelBuilder panel(String title) => (context, close) {
      if (title == 'First') {
        closeFirst = close;
      }
      return ModernPanel(title: title, close: close, children: const []);
    };
    await ModernColumns.show(page, panel('First'));
    await tester.pumpAndSettle();
    await ModernColumns.show(page, panel('Second'));
    await closeFirst();
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsOneWidget);
  });
}
