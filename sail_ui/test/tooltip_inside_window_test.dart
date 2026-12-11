import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

const _message = 'List of all active sidechains with their balance, and all empty slots where future sidechains go';

Future<void> _hover(WidgetTester tester, Alignment alignment) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: SailTheme(
        data: SailThemeData.darkTheme(SailColorScheme.orange, false, SailFontValues.ibmMono, SailThemeStyle.classic),
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (_) => Align(
                alignment: alignment,
                child: const SailTooltip(
                  title: 'Sidechains',
                  message: _message,
                  maxWidth: 360,
                  showDuration: null,
                  child: SizedBox(key: Key('target'), width: 14, height: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: const Offset(400, 300));
  await mouse.moveTo(tester.getCenter(find.byKey(const Key('target'))));
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 200));
  addTearDown(mouse.removePointer);
}

Rect _bubble(WidgetTester tester) => tester.getRect(
  find.ancestor(of: find.text(_message), matching: find.byType(Container)).first,
);

void main() {
  for (final (name, alignment) in [
    ('left', Alignment.topLeft),
    ('right', Alignment.topRight),
    ('centre', Alignment.topCenter),
  ]) {
    testWidgets('a tooltip at the $name edge stays inside the window', (tester) async {
      await _hover(tester, alignment);
      final window = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
      final bubble = _bubble(tester);
      expect(bubble.left, greaterThanOrEqualTo(window.left));
      expect(bubble.right, lessThanOrEqualTo(window.right));
    });
  }

  testWidgets('the arrow points at the target when the bubble moves', (tester) async {
    await _hover(tester, Alignment.topLeft);
    final arrow = tester.getRect(find.byWidgetPredicate((w) => w is CustomPaint && w.size == const Size(10, 5)));
    final target = tester.getCenter(find.byKey(const Key('target')));
    expect(arrow.center.dx, moreOrLessEquals(target.dx));
    expect(_bubble(tester).center.dx, greaterThan(target.dx));
  });
}
