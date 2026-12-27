import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

void main() {
  setUpAll(loadModernFonts);

  testWidgets('a narrow row wraps its title and its subtitle to two lines', (tester) async {
    const title = 'Withdrawal from Thunder';
    const subtitle = 'Minimizes number of inputs for lower fees now';
    await pumpModern(
      tester,
      const Center(
        child: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ModernRow(icon: SailSVGAsset.coins, title: title, subtitle: subtitle, onTap: null),
              ModernRow(
                icon: SailSVGAsset.coins,
                title: title,
                subtitle: subtitle,
                trailing: ModernAmount('0.2000,0000', 'ECX'),
                onTap: null,
              ),
            ],
          ),
        ),
      ),
    );
    for (final text in [title, subtitle]) {
      for (final element in find.text(text).evaluate()) {
        final paragraph = element.findRenderObject()! as RenderParagraph;
        expect(paragraph.didExceedMaxLines, isFalse, reason: text);
      }
    }
  });

  RenderParagraph paragraph(WidgetTester tester, String text) =>
      tester.renderObject(find.descendant(of: find.text(text), matching: find.byType(RichText)).first);

  int lines(RenderParagraph text) => {
    for (final box in text.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.text.toPlainText().length),
    ))
      box.top,
  }.length;

  Widget narrow(double width, Widget row) => Center(
    child: SizedBox(width: width, child: row),
  );

  testWidgets('a narrow row with an amount breaks no word of its title', (tester) async {
    for (var width = 200.0; width <= 320; width += 4) {
      await pumpModern(
        tester,
        narrow(
          width,
          const ModernRow(
            icon: SailSVGAsset.coins,
            title: 'Withdrawal',
            subtitle: 'Thunder',
            trailing: ModernAmount('0.2000,0000', 'ECX'),
            onTap: null,
          ),
        ),
      );
      expect(lines(paragraph(tester, 'Withdrawal')), 1, reason: '$width');
      expect(lines(paragraph(tester, '0.2000,0000')), 1, reason: '$width');
    }
  });

  testWidgets('a wrapped subtitle keeps each number and date on one line', (tester) async {
    final parts = {
      'Thunder · 1 506 of 6 048 votes': RegExp('6[  ]048'),
      'bc1qr…cfmv3 · Oct 24': RegExp('Oct[  ]24'),
      'Photon · 25 December': RegExp('25[  ]December'),
    };
    for (final MapEntry(key: subtitle, value: part) in parts.entries) {
      for (var width = 200.0; width <= 320; width += 2) {
        await pumpModern(
          tester,
          narrow(width, ModernRow(icon: SailSVGAsset.coins, title: 'Row', subtitle: subtitle, onTap: null)),
        );
        final text = paragraph(tester, subtitle);
        final match = part.firstMatch(text.text.toPlainText())!;
        final tops = text.getBoxesForSelection(TextSelection(baseOffset: match.start, extentOffset: match.end));
        expect({for (final box in tops) box.top}, hasLength(1), reason: '$subtitle at $width');
      }
    }
  });

  testWidgets('a fact row wraps a long subtitle to two lines', (tester) async {
    const subtitle = '0.0100,0000 ECX pending';
    await pumpModern(
      tester,
      narrow(
        260,
        const ModernFactRow(
          icon: SailSVGAsset.shield,
          title: 'Private (Shielded)',
          subtitle: subtitle,
          trailing: ModernAmount('0.3000,0000', 'ECX'),
        ),
      ),
    );
    final text = paragraph(tester, subtitle);
    expect(lines(text), 2);
    expect(text.didExceedMaxLines, isFalse);
  });

  testWidgets('a filter pill stands out from a card and from the page', (tester) async {
    await pumpModern(
      tester,
      Column(
        children: [
          ModernFilterPill('Page', onClear: () {}),
          ModernCard(child: ModernFilterPill('Card', onClear: () {})),
        ],
      ),
    );
    final colors = SailTheme.of(tester.element(find.text('Page'))).colors;
    Color? of(String label) {
      final box = find.ancestor(of: find.text(label), matching: find.byType(Container)).first;
      return (tester.widget<Container>(box).decoration! as BoxDecoration).color;
    }

    expect(of('Page'), colors.backgroundSecondary);
    expect(of('Card'), colors.background);
  });

  testWidgets('a filter pill on a list card stands out from the card', (tester) async {
    final query = TextEditingController();
    addTearDown(query.dispose);
    await pumpModern(
      tester,
      ModernListCard(
        title: 'List',
        query: query,
        searchHint: 'Search',
        menuItems: (_) => const [],
        pills: [ModernFilterPill('Filter', onClear: () {})],
        loadingText: '',
        emptyText: 'Nothing',
        itemCount: 0,
        itemBuilder: (_, _) => const SizedBox(),
      ),
    );
    final colors = SailTheme.of(tester.element(find.text('Filter'))).colors;
    final box = find.ancestor(of: find.text('Filter'), matching: find.byType(Container)).first;
    expect((tester.widget<Container>(box).decoration! as BoxDecoration).color, colors.background);
  });

  testWidgets('the head and a late error stay live while the list loads', (tester) async {
    final query = TextEditingController();
    addTearDown(query.dispose);
    Widget card(String? error) => ModernListCard(
      title: 'List',
      query: query,
      searchHint: 'Search',
      menuItems: (_) => const [],
      loading: true,
      loadingText: 'Loading',
      error: error,
      emptyText: 'Nothing',
      itemCount: 0,
      itemBuilder: (_, _) => const SizedBox(),
    );
    await pumpModern(tester, card(null));
    await tester.tap(find.byKey(const ValueKey('list_search')));
    await tester.pump();
    expect(find.byKey(const ValueKey('list_query')), findsOneWidget);

    await pumpModern(tester, card('Could not read'));
    expect(find.text('Could not read'), findsOneWidget);
  });
}
