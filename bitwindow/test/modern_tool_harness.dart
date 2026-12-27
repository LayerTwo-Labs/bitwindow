import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

/// The window sizes of the pictures of a tool page.
const modernSizes = {
  '1256': (Size(1256, 900), false, false),
  '1920': (Size(1920, 1080), false, false),
  '760_dark': (Size(760, 900), false, true),
  'phone': (Size(390, 844), true, false),
};

/// Lets the panels slide in and the fakes answer.
Future<void> settleTool(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// Pumps the tool page [child] in the space of the shell, with a way back. A [pushed] page brings its own space.
Future<void> pumpTool(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(1256, 900),
  bool phone = false,
  bool dark = false,
  bool pushed = false,
}) async {
  final page = ModernBack(
    onBack: () async {},
    child: pushed ? child : QtPage(child: child),
  );
  await pumpModern(
    tester,
    pushed
        ? page
        : QtPageInsets(
            insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
            child: page,
          ),
    size: size,
    phone: phone,
    dark: dark,
  );
  await settleTool(tester);
}

/// Scrolls to [finder] and taps it. A list builds a row only when it comes near the screen.
Future<void> tapTool(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    final page = find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;
    tester.state<ScrollableState>(page).position.jumpTo(0);
    await tester.pump();
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(finder, 200, scrollable: page);
    }
  }
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(finder);
    await tester.pump();
  }
  await tester.tap(finder);
  await settleTool(tester);
}

/// The text field in the [ModernField] with [key].
Finder toolField(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));
