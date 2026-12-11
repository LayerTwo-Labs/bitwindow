import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

SailThemeData _theme(SailThemeStyle style) =>
    SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style);

Future<void> _pump(WidgetTester tester, SailThemeStyle style, Widget bar, {double width = 800}) async {
  await tester.binding.setSurfaceSize(Size(width, 400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: SailTheme(
        data: _theme(style),
        child: Scaffold(body: bar),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

// The painted tab, without the margin that lowers an unselected one.
Rect _tab(WidgetTester tester, String label) => tester.getRect(
  find
      .descendant(
        of: find.ancestor(of: find.text(label), matching: find.byType(SailTabItem)).first,
        matching: find.byType(CustomPaint),
      )
      .first,
);

// The pane is the nearest box around the content of the selected tab.
Rect _pane(WidgetTester tester, String body) =>
    tester.getRect(find.ancestor(of: find.text(body), matching: find.byType(DecoratedBox)).first);

final _renamed = <String>[];

InlineTabBar _bar({Widget? leading, Widget? endWidget}) => InlineTabBar(
  leading: leading,
  endWidget: endWidget,
  tabs: [
    TabItem(label: 'Deposit', onLabelChanged: _renamed.add, child: const Text('Deposit body')),
    const TabItem(label: 'Withdrawals', child: Text('Withdrawals body')),
    const TabItem(label: 'Activity', child: Text('Activity body')),
    const TabItem(label: 'Fast Withdrawal', child: Text('Fast body')),
    const TabItem(label: 'Starters', child: Text('Starters body')),
    MultiSelectTabItem(
      title: 'Tools',
      items: const [
        TabItem(label: 'Deniability', child: Text('Deniability body')),
        TabItem(label: 'Consolidate', child: Text('Consolidate body')),
      ],
    ),
  ],
);

void main() {
  setUp(_renamed.clear);

  for (final style in [SailThemeStyle.classic, SailThemeStyle.win95]) {
    testWidgets('${style.name}: the selected tab stands taller and opens into the framed pane', (tester) async {
      await _pump(tester, style, _bar());
      final width = _theme(style).chrome.bevel?.width ?? 1;

      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      final pane = _pane(tester, 'Activity body');
      final selected = _tab(tester, 'Activity');
      final other = _tab(tester, 'Withdrawals');

      expect(selected.bottom, pane.top + 1, reason: 'reaches past the pane line under it');
      expect(other.bottom, pane.top - width, reason: 'sits on the pane line');
      expect(other.top, selected.top + 2);
      expect(pane.contains(tester.getCenter(find.text('Activity body'))), isTrue);

      final border =
          (tester
                          .widget<DecoratedBox>(
                            find.ancestor(of: find.text('Activity body'), matching: find.byType(DecoratedBox)).first,
                          )
                          .decoration
                      as BoxDecoration)
                  .border!
              as Border;
      expect(border.top, BorderSide.none, reason: 'the tab row draws the top line');
      for (final side in [border.left, border.right, border.bottom]) {
        expect(side.width, width);
      }

      await tester.tap(find.text('Starters'));
      await tester.pumpAndSettle();
      expect(find.text('Starters body'), findsOneWidget);
      expect(_tab(tester, 'Starters').bottom, pane.top + 1);
      expect(_tab(tester, 'Activity').bottom, pane.top - width);
    });
  }

  testWidgets('Classic: the label keeps its weight when selected, so tabs do not shift', (tester) async {
    await _pump(tester, SailThemeStyle.classic, _bar());
    final before = _tab(tester, 'Withdrawals').width;
    await tester.tap(find.text('Withdrawals'));
    await tester.pumpAndSettle();
    expect(_tab(tester, 'Withdrawals').width, before);
  });

  testWidgets('Classic: a renameable tab keeps its size when selected, at whole pixels', (tester) async {
    await _pump(tester, SailThemeStyle.classic, _bar(), width: 1400);
    final selected = _tab(tester, 'Deposit');
    final plain = _tab(tester, 'Withdrawals');
    await tester.tap(find.text('Withdrawals'));
    await tester.pumpAndSettle();
    final unselected = _tab(tester, 'Deposit');

    expect(unselected.width, selected.width);
    expect(unselected.height, selected.height - 4, reason: '2px lower, and stops above the pane line');
    expect(unselected.height, plain.height, reason: 'every unselected tab is the same height');
    for (final label in ['Deposit', 'Withdrawals', 'Activity', 'Tools']) {
      final rect = _tab(tester, label);
      expect(rect.left, rect.left.roundToDouble(), reason: '$label starts on a pixel');
      expect(rect.width, rect.width.roundToDouble(), reason: '$label is whole pixels wide');
    }
  });

  testWidgets('Classic: Tab moves from the selected renameable tab straight to the next tab', (tester) async {
    await _pump(tester, SailThemeStyle.classic, _bar());
    Focus.of(tester.element(find.byType(SailEditableText))).requestFocus();
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus!.nextFocus();
    await tester.pumpAndSettle();
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(find.ancestor(of: find.text('Withdrawals'), matching: find.byWidget(focused.widget)), findsOneWidget);
  });

  testWidgets('Classic: tabs start right after the leading widget', (tester) async {
    await _pump(tester, SailThemeStyle.classic, _bar(leading: const Text('Wallet')), width: 1400);
    expect(
      _tab(tester, 'Deposit').left,
      closeTo(tester.getRect(find.text('Wallet')).right + SailStyleValues.padding12, 1),
    );
  });

  testWidgets('Classic: arrows scroll an overflowing strip and hide when it fits', (tester) async {
    final arrows = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_ScrollArrow');
    await _pump(tester, SailThemeStyle.classic, _bar(), width: 1400);
    expect(arrows, findsNothing);

    await _pump(tester, SailThemeStyle.classic, _bar(), width: 393);
    final strip = find.descendant(of: find.byType(InlineTabBar), matching: find.byType(SingleChildScrollView));
    final position = tester
        .state<ScrollableState>(find.descendant(of: strip, matching: find.byType(Scrollable)).first)
        .position;
    expect(position.pixels, 0);
    expect(arrows, findsNWidgets(2));
    await tester.tap(arrows.last);
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    await tester.tap(arrows.first);
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
  });

  testWidgets('Modern keeps the segmented strip and puts no pane around the content', (tester) async {
    late bool inPane;
    await _pump(
      tester,
      SailThemeStyle.bitwindowV2,
      InlineTabBar(
        tabs: [
          TabItem(
            label: 'Overview',
            child: Builder(
              builder: (context) {
                inPane = SailFolderTabs.inPane(context);
                return const Text('Overview body');
              },
            ),
          ),
          const TabItem(label: 'Send', child: Text('Send body')),
        ],
      ),
    );
    expect(inPane, isFalse);
    Rect item(String label) => tester.getRect(find.ancestor(of: find.text(label), matching: find.byType(SailTabItem)));
    expect(item('Overview').top, item('Send').top);
  });

  testWidgets('a QtPage inside the pane draws no window fill or padding of its own', (tester) async {
    await _pump(
      tester,
      SailThemeStyle.classic,
      const InlineTabBar(
        tabs: [
          TabItem(
            label: 'Converter',
            child: QtPage(child: SizedBox.expand(key: Key('page'))),
          ),
        ],
      ),
    );
    final page = tester.getRect(find.byKey(const Key('page')));
    final pane = tester.getRect(find.ancestor(of: find.byType(QtPage), matching: find.byType(DecoratedBox)).first);
    final pad = SailDensity.compact.cardPadding;
    expect(page, Rect.fromLTRB(pane.left + pad + 1, pane.top + pad, pane.right - pad - 1, pane.bottom - pad - 1));
  });

  group('Classic at 393 wide', () {
    testWidgets('the end widget sits on the tab row, right of the strip', (tester) async {
      await _pump(tester, SailThemeStyle.classic, _bar(endWidget: const Text('End')), width: 393);
      expect(tester.takeException(), isNull);
      final end = tester.getRect(find.text('End'));
      expect(end.right, lessThanOrEqualTo(393));
      expect(end.bottom, lessThan(_pane(tester, 'Deposit body').top));
      expect(end.left, greaterThan(_tab(tester, 'Deposit').right));
    });

    testWidgets('the leading widget sits left of the tabs, over the pane', (tester) async {
      await _pump(tester, SailThemeStyle.classic, _bar(leading: const Text('Transaction')), width: 393);
      final title = tester.getRect(find.text('Transaction'));
      expect(title.left, 0);
      expect(title.bottom, lessThan(_pane(tester, 'Deposit body').top));
      expect(_tab(tester, 'Deposit').left, greaterThan(title.right));
    });

    testWidgets('the strip scrolls to its last tab, and the dropdown picks an item', (tester) async {
      await _pump(tester, SailThemeStyle.classic, _bar(), width: 393);
      final strip = find.descendant(of: find.byType(InlineTabBar), matching: find.byType(SingleChildScrollView));
      expect(tester.getSize(strip).width, lessThanOrEqualTo(393));

      await tester.drag(strip, const Offset(-600, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Consolidate'));
      await tester.pumpAndSettle();

      expect(find.text('Consolidate body'), findsOneWidget);
      expect(_tab(tester, 'Consolidate').bottom, _pane(tester, 'Consolidate body').top + 1);
    });

    testWidgets('a double-click renames the selected tab', (tester) async {
      await _pump(tester, SailThemeStyle.classic, _bar(), width: 393);
      await tester.tap(find.text('Deposit'));
      await tester.pump(kDoubleTapMinTime);
      await tester.tap(find.text('Deposit'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Rent');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(_renamed, ['Rent']);
    });
  });

  testWidgets('Classic: Enter on a focused tab selects it', (tester) async {
    await _pump(tester, SailThemeStyle.classic, _bar());
    Focus.of(tester.element(find.text('Starters'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Starters body'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('SailFolderTabs frames its child and reports the picked tab', (tester) async {
    var active = 0;
    await _pump(
      tester,
      SailThemeStyle.classic,
      StatefulBuilder(
        builder: (context, setState) => SailFolderTabs(
          labels: const ['Transfer', 'BMM'],
          activeIndex: active,
          onSelect: (i) => setState(() => active = i),
          child: Text('page $active'),
        ),
      ),
    );
    await tester.tap(find.text('BMM'));
    await tester.pumpAndSettle();
    expect(active, 1);
    expect(_tab(tester, 'BMM').bottom, _pane(tester, 'page 1').top + 1);
  });

  for (final after in [false, true]) {
    testWidgets('SailFolderTabs puts the end widget ${after ? 'right after the tabs' : 'at the right edge'}', (
      tester,
    ) async {
      await _pump(
        tester,
        SailThemeStyle.classic,
        SailFolderTabs(
          labels: const ['Transfer', 'BMM'],
          activeIndex: 0,
          onSelect: (_) {},
          endWidget: const Text('Total'),
          endAfterTabs: after,
          child: const Text('page'),
        ),
      );
      final total = tester.getRect(find.text('Total'));
      if (after) {
        expect(total.left - _tab(tester, 'BMM').right, inInclusiveRange(24, 48));
      } else {
        expect(total.right, greaterThan(700));
      }
    });
  }
}
