import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

const _tabs = [
  TopNavRoute(label: 'Overview', icon: SailSVGAsset.house),
  TopNavRoute(label: 'Network', icon: SailSVGAsset.iconGlobe),
  TopNavRoute(label: 'Settings', icon: SailSVGAsset.settings, drawerFooter: true),
];

Future<void> _pumpNav(WidgetTester tester, {double width = 1400, List<TopNavRoute> tabs = _tabs}) async {
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = RootStackRouter.build(
    routes: [
      NamedRouteDef(
        name: 'HomeRoute',
        initial: true,
        builder: (context, data) => AutoTabsRouter(
          routes: [for (final tab in tabs) NamedRoute('${tab.label}Route')],
          builder: (context, child) => Scaffold(
            appBar: TopNav(routes: tabs, showBell: false, height: classicChrome.density.topNavHeight),
            body: child,
          ),
        ),
        children: [
          for (final tab in tabs) NamedRouteDef(name: '${tab.label}Route', builder: (_, _) => const SizedBox()),
        ],
      ),
    ],
  );
  await tester.pumpWidget(
    SailTheme(
      data: SailThemeData.lightTheme(SailColorScheme.black, false, SailFontValues.inter, SailThemeStyle.classic),
      child: MaterialApp.router(routerConfig: router.config()),
    ),
  );
  await tester.pump();
}

BoxDecoration _box(WidgetTester tester, String label) {
  final container = find.descendant(of: find.widgetWithText(QtTab, label), matching: find.byType(Container)).first;
  return tester.widget<Container>(container).decoration! as BoxDecoration;
}

void main() {
  testWidgets('each tab shows its icon and its label', (tester) async {
    await _pumpNav(tester);

    expect(tester.takeException(), isNull);
    for (final tab in _tabs) {
      final qtTab = find.widgetWithText(QtTab, tab.label!);
      expect(qtTab, findsOneWidget);
      final svg = tester.widget<SvgPicture>(find.descendant(of: qtTab, matching: find.byType(SvgPicture)));
      expect((svg.bytesLoader as SvgAssetLoader).assetName, tab.icon!.toAssetPath());
    }
  });

  testWidgets('a rounded box in the highlight colour marks the active tab, and moves on a tap', (tester) async {
    await _pumpNav(tester);

    final active = _box(tester, 'Overview');
    expect((active.border! as Border).top.color, classicChrome.navIndicator);
    expect(active.color, classicChrome.tableSelection);
    expect(active.borderRadius, BorderRadius.circular(6));
    expect((_box(tester, 'Network').border! as Border).top.color, Colors.transparent);
    expect(_box(tester, 'Network').color, isNull);

    await tester.tap(find.text('Network'));
    await tester.pumpAndSettle();

    expect((_box(tester, 'Network').border! as Border).top.color, classicChrome.navIndicator);
    expect((_box(tester, 'Overview').border! as Border).top.color, Colors.transparent);
  });

  testWidgets('a narrow bar shrinks the tabs, and does not overflow', (tester) async {
    await _pumpNav(tester, width: 260);

    expect(tester.takeException(), isNull);
    expect(tester.getTopRight(find.text('Settings')).dx, lessThanOrEqualTo(260));
  });

  testWidgets('a disabled tab dims and ignores taps, and a separator draws before its tab', (tester) async {
    await _pumpNav(
      tester,
      tabs: const [
        TopNavRoute(label: 'Overview', icon: SailSVGAsset.house),
        TopNavRoute(label: 'Network', icon: SailSVGAsset.iconGlobe, enabled: false, separatorBefore: true),
      ],
    );

    final network = find.widgetWithText(QtTab, 'Network');
    expect(tester.widget<QtTab>(network).onTap, isNull);
    expect(
      tester.widget<Opacity>(find.ancestor(of: find.text('Network'), matching: find.byType(Opacity)).first).opacity,
      0.4,
    );
    expect(find.byType(VerticalDivider), findsOneWidget);
    expect(
      tester.getCenter(find.byType(VerticalDivider)).dx,
      inExclusiveRange(tester.getRect(find.widgetWithText(QtTab, 'Overview')).right, tester.getRect(network).left),
    );

    await tester.tap(find.text('Network'));
    await tester.pumpAndSettle();
    expect((_box(tester, 'Overview').border! as Border).top.color, classicChrome.navIndicator);
  });
}
