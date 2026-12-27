import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';
import 'modern_page.dart';

export 'modern_page.dart' show settleModern, tapModern;

/// The sizes that each panel is tested at, by the end of its picture name.
const panelSizes = {
  '': (size: Size(1256, 900), phone: false, dark: false),
  '_wide': (size: Size(1920, 1080), phone: false, dark: false),
  '_narrow_dark': (size: Size(760, 900), phone: false, dark: true),
  '_phone': (size: Size(390, 844), phone: true, dark: false),
};

/// Shows a page with the panel that [open] shows beside it.
Future<void> pumpModernPanel(
  WidgetTester tester,
  Future<void> Function(BuildContext context) open, {
  String at = '',
}) async {
  final (:size, :phone, :dark) = panelSizes[at]!;
  await pumpModern(
    tester,
    QtPageInsets(
      insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
      child: QtPage(
        child: ModernToolPage(
          title: 'Page',
          children: (context) => [ModernCard(child: ModernButton('Open panel', onPressed: () => open(context)))],
        ),
      ),
    ),
    size: size,
    phone: phone,
    dark: dark,
  );
  await tapModern(tester, find.text('Open panel'));
}

/// Waits for the panel to settle. A spinner can turn.
/// Lets real file work run until [shown] is on screen.
Future<void> waitFor(WidgetTester tester, Finder shown) async {
  for (var i = 0; i < 200 && shown.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(shown, findsWidgets);
  await settleModern(tester);
}

/// Taps [finder], whose action reads or writes a file, until [shown] is on screen.
Future<void> tapFile(WidgetTester tester, Finder finder, Finder shown) async {
  await tapModern(tester, finder);
  await waitFor(tester, shown);
}

Future<void> typeModern(WidgetTester tester, String field, String text) async {
  await tester.enterText(
    find.descendant(of: find.byKey(ValueKey(field)), matching: find.byType(EditableText)),
    text,
  );
  await settleModern(tester);
}

Finder modernButton(String label) => find.byWidgetPredicate((w) => w is ModernButton && w.label == label);

bool modernButtonOn(WidgetTester tester, String label) =>
    tester.widget<ModernButton>(modernButton(label)).onPressed != null;
