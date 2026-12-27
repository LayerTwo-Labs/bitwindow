import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  late List<String> ran;
  late FocusNode fieldFocus;
  late List<LogicalKeyboardKey> childKeys;

  PlatformMenuItem leaf(String label, {SingleActivator? shortcut, bool enabled = true}) =>
      PlatformMenuItem(label: label, shortcut: shortcut, onSelected: enabled ? () => ran.add(label) : null);

  Future<void> pump(WidgetTester tester, {bool shown = true}) async {
    ran = [];
    childKeys = [];
    fieldFocus = FocusNode();
    addTearDown(fieldFocus.dispose);
    await tester.pumpWidget(
      SailTheme(
        data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
        child: MaterialApp(
          home: Scaffold(
            body: SailMenuBar(
              shown: shown,
              menus: [
                PlatformMenu(
                  label: 'File',
                  menus: [
                    PlatformMenuItemGroup(
                      members: [
                        leaf('New Window'),
                        leaf('Disabled', enabled: false),
                        leaf('Open'),
                      ],
                    ),
                    PlatformMenuItemGroup(
                      members: [leaf('Quit', shortcut: const SingleActivator(LogicalKeyboardKey.keyQ, meta: true))],
                    ),
                  ],
                ),
                PlatformMenu(
                  label: 'View',
                  menus: [leaf('Zoom In'), leaf('Zoom Out')],
                ),
                PlatformMenu(
                  label: 'Wallet',
                  menus: [leaf('Send'), leaf('Receive')],
                ),
              ],
              child: Focus(
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent && event.logicalKey != LogicalKeyboardKey.altLeft) {
                    childKeys.add(event.logicalKey);
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(focusNode: fieldFocus, autofocus: true),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await tester.pumpAndSettle();
  }

  Future<void> altKey(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(k);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
  }

  bool underlined(WidgetTester tester, String label) {
    final text = tester.widget<Text>(find.text(label));
    var found = false;
    text.textSpan!.visitChildren((span) {
      found |= span.style?.decoration == TextDecoration.underline;
      return true;
    });
    return found;
  }

  testWidgets('a hidden bar keeps its shortcuts, and leaves Alt alone', (tester) async {
    await pump(tester, shown: false);
    expect(find.text('File'), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await key(tester, LogicalKeyboardKey.keyQ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(ran, ['Quit']);
    await key(tester, LogicalKeyboardKey.altLeft);
    await key(tester, LogicalKeyboardKey.f10);
    expect(childKeys, contains(LogicalKeyboardKey.f10));
  });

  testWidgets('Alt tap selects the first menu without opening it, arrows open and run items', (tester) async {
    await pump(tester);

    await key(tester, LogicalKeyboardKey.altLeft);
    expect(find.text('New Window'), findsNothing);
    expect(underlined(tester, 'File'), isTrue);

    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(find.text('Zoom In'), findsOneWidget);

    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.enter);
    expect(ran, ['Zoom Out']);
    expect(find.text('Zoom In'), findsNothing);
    expect(primaryFocus, fieldFocus);
  });

  testWidgets('arrows skip disabled items and wrap', (tester) async {
    await pump(tester);

    await key(tester, LogicalKeyboardKey.altLeft);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.enter);
    expect(ran, ['Open']);

    await key(tester, LogicalKeyboardKey.altLeft);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.space);
    expect(ran, ['Open', 'New Window']);
  });

  testWidgets('Alt+letter opens that menu and a plain letter runs an item', (tester) async {
    await pump(tester);

    await altKey(tester, LogicalKeyboardKey.keyW);
    expect(find.text('Send'), findsOneWidget);
    expect(childKeys, isNot(contains(LogicalKeyboardKey.keyW)));

    await key(tester, LogicalKeyboardKey.keyR);
    expect(ran, ['Receive']);
  });

  testWidgets('Left and Right move between open menus with wrap', (tester) async {
    await pump(tester);

    await altKey(tester, LogicalKeyboardKey.keyF);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Send'), findsOneWidget);
    expect(find.text('New Window'), findsNothing);

    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('New Window'), findsOneWidget);
  });

  testWidgets('Esc closes the menu, then leaves the bar and keys reach the field again', (tester) async {
    await pump(tester);

    await altKey(tester, LogicalKeyboardKey.keyV);
    await key(tester, LogicalKeyboardKey.escape);
    expect(find.text('Zoom In'), findsNothing);

    await key(tester, LogicalKeyboardKey.keyX);
    expect(childKeys, isEmpty, reason: 'keys are swallowed while the bar is selected');

    await key(tester, LogicalKeyboardKey.escape);
    await key(tester, LogicalKeyboardKey.keyX);
    expect(childKeys, [LogicalKeyboardKey.keyX]);
    expect(primaryFocus, fieldFocus);
    expect(underlined(tester, 'File'), isFalse);
  });

  testWidgets('Alt+digit and unmatched Alt+letter pass through', (tester) async {
    await pump(tester);

    await altKey(tester, LogicalKeyboardKey.digit1);
    await altKey(tester, LogicalKeyboardKey.keyZ);
    expect(childKeys, [LogicalKeyboardKey.digit1, LogicalKeyboardKey.keyZ]);
    expect(find.text('New Window'), findsNothing);
  });

  testWidgets('a menu shortcut authored with meta fires on Ctrl', (tester) async {
    await pump(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(ran, ['Quit']);
  });

  testWidgets('a click leaves keyboard mode', (tester) async {
    await pump(tester);

    await key(tester, LogicalKeyboardKey.altLeft);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.keyX);
    expect(childKeys, [LogicalKeyboardKey.keyX]);
  });

  testWidgets('Alt released after a synthesized Alt down does not select the bar', (tester) async {
    await pump(tester);

    // ignore: deprecated_member_use
    ServicesBinding.instance.keyEventManager.handleKeyData(
      ui.KeyData(
        timeStamp: Duration.zero,
        type: ui.KeyEventType.down,
        physical: PhysicalKeyboardKey.altLeft.usbHidUsage,
        logical: LogicalKeyboardKey.altLeft.keyId,
        character: null,
        synthesized: true,
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await key(tester, LogicalKeyboardKey.keyX);
    expect(childKeys, [LogicalKeyboardKey.keyX]);
  });

  testWidgets('the bar ignores Alt and shortcuts while a dialog is open', (tester) async {
    await pump(tester);

    showDialog<void>(context: tester.element(find.byType(TextField)), builder: (_) => const Text('dialog'));
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(ran, isEmpty);

    Navigator.of(tester.element(find.text('dialog'))).pop();
    await tester.pumpAndSettle();
    expect(underlined(tester, 'File'), isFalse);
    await key(tester, LogicalKeyboardKey.altLeft);
    expect(underlined(tester, 'File'), isTrue);
  });
}
