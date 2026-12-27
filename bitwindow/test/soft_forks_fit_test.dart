import 'package:bitwindow/widgets/soft_forks_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

/// The texts in [of] that the layout cuts or puts outside of [of].
List<String> _cutTexts(WidgetTester tester, Finder of) {
  final bounds = tester.getRect(of);
  return [
    for (final element in find.descendant(of: of, matching: find.byType(RichText)).evaluate())
      if (element.renderObject case final RenderParagraph p)
        if (p.didExceedMaxLines ||
            (TextPainter(text: p.text, textDirection: TextDirection.ltr, textScaler: p.textScaler)..layout()).width >
                p.size.width + 0.5 ||
            (p.localToGlobal(Offset.zero) & p.size).right > bounds.right + 0.5)
          p.text.toPlainText(),
  ];
}

void main() {
  setUp(registerTestDependencies);
  tearDown(GetIt.I.reset);

  Future<void> pump(
    WidgetTester tester,
    double width,
    Widget child, {
    double height = 440,
    SailThemeStyle style = SailThemeStyle.bitwindowV2,
  }) async {
    await loadBundledFonts();
    await tester.pumpSailPage(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
      style: style,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the Soft forks card on a phone shows each enforcer name in full', (tester) async {
    GetIt.I.registerSingleton<NodeModeProvider>(NodeModeProvider()..mode = wmpb.NodeMode.NODE_MODE_FULL);
    await pump(tester, 406, const SoftForksWidget(), height: 300);

    expect(find.text('bip300301_enforcer'), findsOneWidget);
    expect(_cutTexts(tester, find.byType(SoftForksWidget)), isEmpty);
  });
}
