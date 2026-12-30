import 'dart:io';
import 'dart:ui' as ui;

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

class _Module extends SidechainModule {
  @override
  Sidechain get chain => Thunder();

  @override
  String get appName => 'Thunder';

  @override
  List<ShellTab> get tabs => const [ShellTab(label: 'Swaps', route: NamedRoute('SwapsTabRoute'))];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _screenKey = ValueKey('sub-tabs-screen');
const _screenDir = String.fromEnvironment('QA_SCREEN_DIR');

Future<void> _capture(WidgetTester tester, String name) async {
  if (_screenDir.isEmpty) {
    return;
  }
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_screenKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(_screenDir).create(recursive: true);
      await File('$_screenDir/$name.png').writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  final index = ShellTabIndex.of(_Module());

  setUpAll(() async {
    for (final (family, file) in [(SailFonts.inter, 'Inter'), (SailFonts.mono, 'IBMPlexMono')]) {
      final loader = FontLoader(family);
      for (final weight in ['Regular', 'Medium', 'Bold']) {
        loader.addFont(rootBundle.load('packages/sail_ui/assets/fonts/$file-$weight.ttf'));
      }
      await loader.load();
    }
    final gothic = FontLoader(SailFonts.specialGothic);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      gothic.addFont(rootBundle.load('packages/sail_ui/assets/fonts/SpecialGothic-$weight.ttf'));
    }
    await gothic.load();
  });

  tearDown(() {
    SailStyleValues.phoneLayoutOverride = null;
    withdrawalExplorerView.value = 0;
  });

  Future<void> pumpAt(WidgetTester tester, double width, SailThemeStyle style, {Widget? trailing, int? active}) async {
    SailStyleValues.phoneLayoutOverride = true;
    await tester.binding.setSurfaceSize(Size(width, 200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        builder: (context, child) => SailTheme(
          data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style),
          child: child!,
        ),
        home: RepaintBoundary(
          key: _screenKey,
          child: Scaffold(
            body: ParentChainSection(
              index: index,
              activeIndex: active ?? index.withdrawalExplorer,
              onSelect: (_) {},
              trailing: trailing,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a Classic phone shows each Withdrawal Explorer segment in the screen', (tester) async {
    await pumpAt(tester, 390, SailThemeStyle.classic);
    await _capture(tester, 'phone-390-classic');

    expect(tester.takeException(), isNull);
    for (final label in ['Transfer', 'Withdrawal Explorer', 'BMM', 'Bundle Explorer', 'Next Bundle']) {
      final rect = tester.getRect(find.text(label));
      expect(rect.right, lessThanOrEqualTo(390), reason: label);
    }

    await tester.tap(find.text('Next Bundle'));
    expect(withdrawalExplorerView.value, 1);
  });

  testWidgets('a Modern phone shows the pages as pills, and the page shows its own views', (tester) async {
    await pumpAt(tester, 390, SailThemeStyle.bitwindowV2);

    expect(tester.takeException(), isNull);
    for (final label in ['Transfer', 'Withdrawal Explorer', 'BMM']) {
      expect(tester.getRect(find.text(label)).right, lessThanOrEqualTo(390), reason: label);
    }
    expect(find.text('Bundle Explorer'), findsNothing);
  });

  for (final (name, active) in [('Transfer', index.parentChain), ('Withdrawal Explorer', index.withdrawalExplorer)]) {
    testWidgets('a phone keeps the slot total in the screen on $name', (tester) async {
      await pumpAt(
        tester,
        390,
        SailThemeStyle.bitwindowV2,
        active: active,
        trailing: SailText.secondary13('Total in the Thunder slot: 12.34567890 BTC'),
      );
      await _capture(tester, 'phone-390-total-${name.replaceAll(' ', '-')}');

      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.textContaining('Total in the Thunder slot')).right, lessThanOrEqualTo(390));
    });
  }

  Future<void> pumpDesktop(WidgetTester tester, double width) async {
    SailStyleValues.phoneLayoutOverride = false;
    await tester.binding.setSurfaceSize(Size(width, 200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: ParentChainSection(
            index: index,
            activeIndex: index.withdrawalExplorer,
            onSelect: (_) {},
            trailing: SailText.secondary13('Total in the Thunder slot: 12.34567890 BTC'),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a wide window keeps the tabs and the slot total on one line', (tester) async {
    await pumpDesktop(tester, 1280);

    expect(tester.takeException(), isNull);
    final line = tester.getCenter(find.text('BMM')).dy;
    expect(tester.getCenter(find.textContaining('Total in the Thunder slot')).dy, closeTo(line, 1));
  });

  testWidgets('a narrow window keeps the slot total in the window', (tester) async {
    await pumpDesktop(tester, 700);

    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.textContaining('Total in the Thunder slot')).right, lessThanOrEqualTo(700));
  });
}
