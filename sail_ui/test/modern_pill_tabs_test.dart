import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

void main() {
  const labels = ['Overview', 'Deposits', 'Withdrawals', 'BMM', 'Proposals'];
  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> pump(WidgetTester tester, double width, {int selected = 0}) async {
    await pumpModern(
      tester,
      Center(
        child: SizedBox(
          width: width,
          child: ModernPillTabs(labels: labels, selected: selected, onChanged: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('tabs that fit show no fade', (tester) async {
    await pump(tester, 800);
    expect(key('pill_fade_start'), findsNothing);
    expect(key('pill_fade_end'), findsNothing);
  });

  testWidgets('a cut tab row fades the edge where more tabs are', (tester) async {
    await pump(tester, 300);
    expect(key('pill_fade_start'), findsNothing);
    expect(key('pill_fade_end'), findsOneWidget);

    await tester.drag(find.text('Deposits'), const Offset(-1000, 0));
    await tester.pumpAndSettle();
    expect(key('pill_fade_start'), findsOneWidget);
    expect(key('pill_fade_end'), findsNothing);
  });

  testWidgets('the end fade covers a part of a label at each width', (tester) async {
    for (var width = 300.0; width < 520; width += 4) {
      await pump(tester, width);
      final fade = tester.getRect(key('pill_fade_end'));
      final covered = labels
          .map((label) => tester.getRect(find.text(label).first).intersect(fade).width)
          .fold(0.0, (a, b) => b > a ? b : a);
      expect(covered, greaterThanOrEqualTo(16), reason: 'width $width');
    }
  });

  testWidgets('no tab moves when the selection changes', (tester) async {
    Future<double> leftOfLast(int selected) async {
      await pumpModern(
        tester,
        ModernPillTabs(
          labels: const ['Block Size', 'Validation Speed', 'UTreeXO'],
          selected: selected,
          onChanged: (_) {},
        ),
      );
      return tester.getTopLeft(find.byKey(const ValueKey('pill_UTreeXO'))).dx;
    }

    expect(await leftOfLast(1), await leftOfLast(0));
    expect(find.text('Validation Speed'), findsOneWidget);
  });
}
