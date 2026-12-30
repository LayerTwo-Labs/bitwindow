import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

const modernDesktop = Size(1256, 900);

/// The sizes and themes that each page of the Modern look gets a picture of.
const modernLooks = {
  'desktop': (size: modernDesktop, phone: false, dark: false),
  'wide': (size: Size(1920, 1080), phone: false, dark: false),
  'narrow_dark': (size: Size(760, 900), phone: false, dark: true),
  'phone': (size: Size(390, 844), phone: true, dark: false),
};

/// Pumps [page] as a tool page of the Modern shell.
Future<void> pumpModernPage(
  WidgetTester tester,
  Widget page, {
  Size size = modernDesktop,
  bool phone = false,
  bool dark = false,
}) => pumpModern(
  tester,
  QtPageInsets(
    insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
    child: ModernBack(
      onBack: () async {},
      child: QtPage(child: page),
    ),
  ),
  size: size,
  phone: phone,
  dark: dark,
);

/// Pumps a page whose panels end their animations.
Future<void> settleModern(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// Scrolls to [finder], taps it and lets the page settle.
Future<void> tapModern(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settleModern(tester);
}
