import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

Future<MouseCursor?> _cursorOver(WidgetTester tester, Finder target) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  await mouse.moveTo(tester.getCenter(target));
  await tester.pump();
  return RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
}

Widget _page(Widget child, {SailThemeStyle style = SailThemeStyle.bitwindowV2}) => SailTheme(
  data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style),
  child: MaterialApp(
    home: Scaffold(
      body: SelectionArea(child: SizedBox(width: 800, height: 400, child: child)),
    ),
  ),
);

const _tabs = InlineTabBar(
  tabs: [
    TabItem(label: 'Overview', child: Text('Overview body')),
    TabItem(label: 'Send', child: Text('Send body')),
  ],
);

void main() {
  for (final style in SailThemeStyle.values) {
    testWidgets('a tab label in a selection area shows the click cursor (${style.name})', (tester) async {
      await tester.pumpWidget(_page(_tabs, style: style));
      expect(await _cursorOver(tester, find.text('Send')), SystemMouseCursors.click);
    });
  }

  testWidgets('a menu item label in a selection area shows the click cursor', (tester) async {
    await tester.pumpWidget(
      _page(
        SailMenu(
          items: [SailMenuItem(onSelected: () {}, child: SailText.primary13('Deniability'))],
        ),
      ),
    );
    expect(await _cursorOver(tester, find.text('Deniability')), SystemMouseCursors.click);
  });

  testWidgets('a disabled menu item does not show the click cursor', (tester) async {
    await tester.pumpWidget(_page(SailMenu(items: [SailMenuItem(child: SailText.primary13('Off'))])));
    expect(await _cursorOver(tester, find.text('Off')), isNot(SystemMouseCursors.click));
  });
}
