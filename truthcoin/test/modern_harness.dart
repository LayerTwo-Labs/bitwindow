import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../sail_ui/test/modern_harness.dart' as harness;
import '../../sail_ui/test/modern_harness.dart' show modernShot;
import 'test_utils.dart';

export '../../sail_ui/test/modern_harness.dart' show modernShot;

const Size desktopSize = Size(1256, 900);
const Size phoneSize = Size(390, 844);

/// The lines of the text of [finder], and whether it ends with an ellipsis.
(int, bool) textLinesModern(WidgetTester tester, Finder finder) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: paragraph.text.toPlainText().length),
  );
  return ({for (final box in boxes) box.top}.length, paragraph.didExceedMaxLines);
}

/// Pumps the page [child] in the Modern look, inside the insets and the way back of the chain view.
Future<void> pumpModern(
  WidgetTester tester,
  Widget child, {
  Size size = desktopSize,
  bool phone = false,
  bool dark = false,
}) async {
  await registerTestDependencies();
  await harness.pumpModern(tester, child, size: size, phone: phone, dark: dark, shell: true, onBack: () async {});
  await settleModern(tester);
}

Future<void> settleModern(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// Taps [finder], and scrolls the page to it when its card is not built yet.
Future<void> tapModern(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    final page = find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(finder, 200, scrollable: page);
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settleModern(tester);
}

/// Types [text] in the field of [finder].
Future<void> typeModern(WidgetTester tester, Finder finder, String text) async {
  await tester.ensureVisible(finder);
  await tester.enterText(finder, text);
  await settleModern(tester);
}

/// Draws the page of [pump] in each window: wide, narrow and dark, and on a phone. [open] shows its panel.
Future<void> modernShots(
  WidgetTester tester,
  String name,
  Widget Function() page, {
  Future<void> Function()? open,
}) async {
  for (final (suffix, size, phone, dark) in const [
    ('', desktopSize, false, false),
    ('_wide', Size(1920, 1080), false, false),
    ('_narrow', Size(760, 900), false, true),
    ('_phone', phoneSize, true, false),
  ]) {
    await tester.pumpWidget(const SizedBox());
    await pumpModern(tester, page(), size: size, phone: phone, dark: dark);
    if (size.width < 1000) {
      await modernShot('$name$suffix');
    }
    await open?.call();
    if (size.width >= 1000 || open != null) {
      await modernShot('$name$suffix${size.width < 1000 ? '_panel' : ''}');
    }
    expect(tester.takeException(), isNull);
  }
}
