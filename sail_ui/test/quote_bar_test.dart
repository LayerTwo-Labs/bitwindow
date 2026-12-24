import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

Widget _wrap(Widget child, {SailThemeStyle style = SailThemeStyle.bitwindowV2}) {
  return MaterialApp(
    home: SailTheme(
      data: SailThemeData.lightTheme(
        SailColorScheme.orange,
        true,
        SailFontValues.inter,
        style,
      ),
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(8),
          child: child,
        ),
      ),
    ),
  );
}

const _testQuotes = <Map<String, String>>[
  {'quote': 'Stay humble. Stack sats.', 'author': 'Alice'},
  {'quote': 'Fix the money, fix the world.', 'author': 'Bob'},
  {'quote': 'A third quote for navigation.', 'author': 'Carol'},
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('QuoteBar renders a quote with an author dash', (tester) async {
    await tester.pumpWidget(
      _wrap(const QuoteBar(quotes: _testQuotes)),
    );
    await tester.pump();

    // Author line is always prefixed with "— ".
    expect(find.textContaining('—'), findsWidgets);
  });

  testWidgets('Classic keeps its quote however long it shows', (tester) async {
    await tester.pumpWidget(_wrap(const QuoteBar(quotes: _testQuotes), style: SailThemeStyle.classic));
    await tester.pump(const Duration(hours: 1));

    expect(find.text('— Alice'), findsOneWidget);
  });

  testWidgets('Classic shows the quote at 14 and the author at 13', (tester) async {
    await tester.pumpWidget(_wrap(const QuoteBar(quotes: _testQuotes), style: SailThemeStyle.classic));
    await tester.pump();

    final quote = tester.widget<Text>(find.text('Stay humble. Stack sats.')).style!;
    expect(quote.fontSize, 14);
    expect(quote.fontStyle, FontStyle.italic);
    expect(tester.widget<Text>(find.text('— Alice')).style!.fontSize, 13);
  });

  testWidgets('Modern moves to the next quote after 5 minutes', (tester) async {
    await tester.pumpWidget(_wrap(const QuoteBar(quotes: _testQuotes), style: SailThemeStyle.bitwindowV2));
    await tester.pump();
    await tester.pump(const Duration(minutes: 5));

    expect(find.text('— Bob'), findsOneWidget);
  });

  testWidgets('QuoteBar changes quote after tapping the next arrow', (tester) async {
    await tester.pumpWidget(
      _wrap(const QuoteBar(quotes: _testQuotes)),
    );
    await tester.pump();

    String? currentAuthor() {
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        final data = text.data ?? '';
        if (data.startsWith('— ')) {
          return data;
        }
      }
      return null;
    }

    final before = currentAuthor();
    expect(before, isNotNull);

    await tester.tap(find.byKey(const ValueKey('quote_bar_next')));
    await tester.pump();

    final after = currentAuthor();
    expect(after, isNotNull);
    expect(after, isNot(equals(before)));
  });

  testWidgets('QuoteBar changes quote after tapping the prev arrow', (tester) async {
    await tester.pumpWidget(
      _wrap(const QuoteBar(quotes: _testQuotes)),
    );
    await tester.pump();

    String? currentAuthor() {
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        final data = text.data ?? '';
        if (data.startsWith('— ')) {
          return data;
        }
      }
      return null;
    }

    final before = currentAuthor();
    await tester.tap(find.byKey(const ValueKey('quote_bar_prev')));
    await tester.pump();
    final after = currentAuthor();
    expect(after, isNot(equals(before)));
  });
}
