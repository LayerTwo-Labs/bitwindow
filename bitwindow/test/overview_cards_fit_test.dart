import 'package:bitwindow/widgets/chain_activity.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

/// The width of a modern Overview card at 1024x700, and at 1280x800.
const _narrowCard = 464.0;
const _wideCard = 592.0;

const _cardPadding = 2 * SailStyleValues.padding16;

final _entries = chainActivity(
  [
    Block(
      height: 102,
      hash: '13777845751f7ddb34167beb5fcc8f65fb4a9329f584dc51b1b3d8073707f5ce',
      blockTime: Timestamp(seconds: Int64(1797254880)),
      txCount: 4,
    ),
  ],
  [
    RecentTransaction(
      txid: '86881b72c5b0c2a1b8a7f3b0d0e3c1e4f8a2b6c4d9e7f1a3b5c7d9e1f8cff735b',
      time: Timestamp(seconds: Int64(1797254880)),
      feeSats: Int64(19740),
      virtualSize: 141,
      confirmedInBlock: 102,
    ),
  ],
);

/// The texts in [of] that the layout cuts or puts outside of [of].
List<String> _cutTexts(WidgetTester tester, Finder of) {
  final bounds = tester.getRect(of);
  return [
    for (final element in find.descendant(of: of, matching: find.byType(RichText)).evaluate())
      if (element.renderObject case final RenderParagraph p)
        if (p.didExceedMaxLines ||
            (TextPainter(text: p.text, textDirection: TextDirection.ltr, textScaler: p.textScaler)..layout()).width >
                p.size.width + 0.5 ||
            (p.localToGlobal(Offset.zero) & p.size).right > bounds.right + 0.5)
          p.text.toPlainText(),
  ];
}

void main() {
  setUp(registerTestDependencies);
  tearDown(GetIt.I.reset);

  Future<void> pump(WidgetTester tester, double width, Widget child, {double height = 440}) async {
    await loadBundledFonts();
    await tester.pumpSailPage(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
      style: SailThemeStyle.bitwindowV2,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a narrow Latest Chain Activity table drops the Time column and shows each hash and fee in full', (
    tester,
  ) async {
    await pump(tester, _narrowCard - _cardPadding, ChainActivityTable(entries: _entries));

    expect(find.text('Time'), findsNothing);
    expect(find.text('13777845...3707f5ce'), findsOneWidget);
    expect(find.text('140 sat/vB'), findsOneWidget);
    expect(_cutTexts(tester, find.byType(ChainActivityTable)), isEmpty);
  });

  testWidgets('a wide Latest Chain Activity table keeps the Time column with nothing cut', (tester) async {
    await pump(tester, _wideCard - _cardPadding, ChainActivityTable(entries: _entries));

    expect(find.text('Time'), findsOneWidget);
    expect(_cutTexts(tester, find.byType(ChainActivityTable)), isEmpty);
  });
}
