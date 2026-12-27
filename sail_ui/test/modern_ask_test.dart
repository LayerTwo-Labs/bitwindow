import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

void main() {
  setUpAll(loadModernFonts);

  late List<bool> answers;
  setUp(() => answers = []);

  Widget page() => ModernToolPage(
    title: 'Page',
    children: (context) => [
      ModernCard(
        child: ModernRow(
          icon: SailSVGAsset.trash,
          title: 'Delete',
          onTap: () async => answers.add(
            await confirmInPanel(
              context,
              title: 'Delete Check',
              text: 'Are you sure you want to delete this check?',
              action: 'Delete it',
              destructive: true,
            ),
          ),
        ),
      ),
    ],
  );

  for (final MapEntry(key: name, value: window) in modernWindows.entries) {
    testWidgets('a confirm panel gives its answer$name', (tester) async {
      await pumpModern(tester, page(), size: window.size, phone: window.phone, dark: window.dark, shell: true);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await modernShot('confirm_$name');
      expect(answers, isEmpty);
      await tester.tap(find.text('Delete it'));
      await tester.pumpAndSettle();
      expect(answers, [true]);
      expect(find.text('Delete it'), findsNothing);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('modern_panel_close')));
      await tester.pumpAndSettle();
      expect(answers, [true, false]);
      expect(tester.takeException(), isNull);
    });
  }

  for (final MapEntry(key: name, value: window) in modernWindows.entries) {
    testWidgets('a long title wraps and keeps a gap to the close button$name', (tester) async {
      const title = 'Are You Sure You Want to Delete This Transaction?';
      await pumpModern(tester, page(), size: window.size, phone: window.phone, dark: window.dark, shell: true);
      unawaited(confirmInPanel(tester.element(find.text('Delete')), title: title, text: 'Text', action: 'Yes'));
      await tester.pumpAndSettle();
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(title), matching: find.byType(RichText)),
      );
      expect(text.didExceedMaxLines, isFalse);
      final gap =
          tester.getTopLeft(find.text(title)).dx -
          tester.getTopRight(find.byKey(const ValueKey('modern_panel_close'))).dx;
      expect(gap, greaterThanOrEqualTo(12));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a second question ends the first with no', (tester) async {
    await pumpModern(tester, page(), shell: true);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    expect(find.text('Delete it'), findsOneWidget);
  });

  /// A page whose panel holds a field and a Delete button that asks first.
  final name = TextEditingController();
  Widget formPage() => ModernColumns(
    child: Builder(
      builder: (page) => ModernButton(
        'Open form',
        onPressed: () => ModernColumns.show(
          page,
          (context, close) => ModernPanel(
            title: 'Form',
            close: close,
            children: [
              ModernField(label: 'Name', controller: name),
              ModernButton(
                'Ask',
                onPressed: () async => answers.add(
                  await confirmInPanel(context, title: 'Sure?', text: 'Text', action: 'Yes'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> typeAndAsk(WidgetTester tester) async {
    name.clear();
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'typed');
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    expect(find.text('Sure?'), findsOneWidget);
  }

  for (final MapEntry(key: name, value: window) in modernWindows.entries) {
    testWidgets('a form keeps its input under a question$name', (tester) async {
      await pumpModern(tester, formPage(), size: window.size, phone: window.phone, dark: window.dark);
      await typeAndAsk(tester);
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      expect(answers, [true]);
      expect(find.text('Sure?'), findsNothing);
      expect(find.text('typed').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a question of the page keeps the open form', (tester) async {
    name.clear();
    late BuildContext page;
    await pumpModern(
      tester,
      ModernColumns(
        child: Builder(
          builder: (context) {
            page = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    unawaited(
      ModernColumns.show(
        page,
        (context, close) => ModernPanel(
          title: 'Form',
          close: close,
          children: [ModernField(label: 'Name', controller: name)],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'typed');
    Future<void> ask(String title) async {
      unawaited(confirmInPanel(page, title: title, text: '', action: 'Yes').then(answers.add));
      await tester.pumpAndSettle();
    }

    await ask('First?');
    await ask('Second?');
    expect(answers, [false]);
    expect(find.text('First?'), findsNothing);
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(answers, [false, true]);
    expect(find.text('typed').hitTestable(), findsOneWidget);
  });

  testWidgets('a question shows with no columns, and over a page that covers the caller', (tester) async {
    late BuildContext page;
    Widget leaf(Widget child) => Builder(
      builder: (context) {
        page = context;
        return child;
      },
    );
    await pumpModern(tester, leaf(const SizedBox.expand()));
    unawaited(confirmInPanel(page, title: 'Sure?', text: 'Text', action: 'Yes').then(answers.add));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(answers, [false]);

    await pumpModern(tester, ModernColumns(child: leaf(const SizedBox.expand())));
    unawaited(Navigator.of(page).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Over')))));
    await tester.pumpAndSettle();
    unawaited(confirmInPanel(page, title: 'Sure?', text: 'Text', action: 'Yes').then(answers.add));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes').hitTestable());
    await tester.pumpAndSettle();
    expect(answers, [false, true]);
    expect(find.text('Over'), findsOneWidget);
  });

  testWidgets('a question while an action holds the panel gets no and leaves the panel', (tester) async {
    late BuildContext page;
    await pumpModern(
      tester,
      ModernColumns(
        child: Builder(
          builder: (context) {
            page = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    unawaited(
      ModernColumns.show(
        page,
        (context, close) => ModernPanel(title: 'Busy', close: close, busy: true, children: const []),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    unawaited(confirmInPanel(page, title: 'Sure?', text: '', action: 'Yes').then(answers.add));
    await tester.pump(const Duration(seconds: 1));
    expect(answers, [false]);
    expect(find.text('Busy'), findsOneWidget);
    expect(find.text('Sure?'), findsNothing);
  });

  testWidgets('rows that scroll under the footer fade into the panel', (tester) async {
    await pumpModern(
      tester,
      Center(
        child: SizedBox(
          height: 500,
          child: ModernPanel(
            close: null,
            footer: const ModernText('Footer', key: ValueKey('footer')),
            children: [for (var i = 0; i < 30; i++) ModernText('Row $i')],
          ),
        ),
      ),
    );
    final fade = tester.getRect(find.byKey(const ValueKey('modern_panel_foot_fade')));
    expect(fade.bottom, closeTo(tester.getRect(find.byKey(const ValueKey('footer'))).top, 0.5));
  });

  for (final dark in [false, true]) {
    testWidgets('a disabled button keeps a readable label, ${dark ? 'dark' : 'light'}', (tester) async {
      await pumpModern(
        tester,
        const Center(
          child: SizedBox(width: 300, child: ModernButton('Reset', destructive: true, onPressed: null)),
        ),
        dark: dark,
      );
      final button = find.byType(ModernButton);
      expect(find.descendant(of: button, matching: find.byType(Opacity)), findsNothing);
      final fill =
          (tester.widget<Container>(find.descendant(of: button, matching: find.byType(Container)).first).decoration!
                  as BoxDecoration)
              .color!;
      final ink = tester.widget<Text>(find.descendant(of: button, matching: find.byType(Text))).style!.color!;
      final (light, deep) = (
        max(fill.computeLuminance(), ink.computeLuminance()),
        min(fill.computeLuminance(), ink.computeLuminance()),
      );
      expect((light + 0.05) / (deep + 0.05), greaterThanOrEqualTo(3));
    });
  }
}
