import 'package:bitwindow/widgets/hash_calculator_modal.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

const _sha256d = '4f8b42c22dd3729b519ba6f68d2da7cc5b2d606d05daed5ad5128cc03e6c6358';

void main() {
  tearDown(() {
    SailStyleValues.phoneLayoutOverride = null;
    return GetIt.I.reset();
  });

  Future<void> pumpCalculator(WidgetTester tester, {SailThemeStyle? style}) async {
    await tester.pumpSailPage(const HashCalculator(), style: style);
    await tester.enterText(find.byType(EditableText).first, 'abc');
    await tester.pumpAndSettle();
  }

  Future<void> pumpPhone(WidgetTester tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    await loadBundledFonts();
    await tester.pumpSailPage(const HashCalculator());
    await tester.binding.setSurfaceSize(const Size(390, 800));
    await tester.enterText(find.byType(EditableText).first, 'abc');
    await tester.pumpAndSettle();
  }

  Finder menu() => find.byType(SailRowMenuButton);
  Finder hexBox() => find.descendant(of: find.byType(SailCheckbox), matching: find.text('Hex'));

  testWidgets('the Input card head holds Hex, HMAC, "…" and the ? help', (tester) async {
    await pumpCalculator(tester);

    final title = tester.getRect(find.text('Input'));
    for (final part in [hexBox(), find.text('HMAC'), menu(), find.byType(SailIconBoxButton).last]) {
      final rect = tester.getRect(part);
      expect(rect.center.dy, closeTo(title.center.dy, 8));
      expect(rect.left, greaterThan(title.right));
    }
    expect(find.text('Clear'), findsNothing);
    expect(find.text('Paste'), findsNothing);
  });

  testWidgets('the "…" holds Clear and Paste, and Flip Bytes only in hex mode', (tester) async {
    await pumpCalculator(tester);

    await tester.tap(menu());
    await tester.pumpAndSettle();
    expect(find.text('Clear'), findsOneWidget);
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Flip Bytes'), findsNothing);

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text(_sha256d), findsNothing);

    await tester.tap(hexBox());
    await tester.pumpAndSettle();
    await tester.tap(menu());
    await tester.pumpAndSettle();
    expect(find.text('Flip Bytes'), findsOneWidget);
  });

  testWidgets('Modern: a result is a grey label over its value with a copy icon at the right', (tester) async {
    await pumpCalculator(tester, style: SailThemeStyle.bitwindowV2);

    final label = tester.getRect(find.text('SHA256D:'));
    final value = tester.getRect(find.text(_sha256d));
    expect(value.top, greaterThanOrEqualTo(label.bottom));
    expect(value.left, closeTo(label.left, 1));

    final copy = find.byWidgetPredicate((w) => w is CopyButton && w.text == _sha256d);
    expect(copy, findsOneWidget);
    expect(tester.getRect(copy).left, greaterThanOrEqualTo(value.right));
    expect(find.byType(CopyButton), findsNWidgets(8));
  });

  testWidgets('Modern: bad hex shows its error under the input', (tester) async {
    await pumpCalculator(tester, style: SailThemeStyle.bitwindowV2);
    await tester.tap(hexBox());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, '68656c6c6');
    await tester.pumpAndSettle();

    final error = tester.getRect(find.text('Input: Invalid length'));
    expect(error.top, greaterThan(tester.getRect(find.byType(SailTextField).first).bottom));
    expect(find.byType(CopyButton), findsNothing);
  });

  testWidgets('Classic: Decode, Hex and Bin, then each hash with its binary, in two tables', (tester) async {
    await loadBundledFonts();
    await pumpCalculator(tester, style: SailThemeStyle.classic);

    final tables = find.byType(Table);
    expect(tables, findsNWidgets(2));
    List<String> labels(int table) => [
      for (final row in tester.widget<Table>(tables.at(table)).children)
        ((row.children.first as Padding).child! as Text).data!,
    ];
    expect(labels(0), ['Decode', 'Hex', 'Bin']);
    expect(labels(1), ['Ripemd-160', 'Hash160', 'Sha256', 'Sha256d', 'Sha512']);

    expect(find.text('abc'), findsWidgets);
    expect(find.text('616263'), findsOneWidget);
    expect(find.text(_sha256d), findsOneWidget);
    expect(
      find.text(_sha256d.split('').map((c) => int.parse(c, radix: 16).toRadixString(2).padLeft(4, '0')).join()),
      findsOneWidget,
    );

    final sha512 = tester.widget<Text>(
      find.byWidgetPredicate((w) => w is Text && RegExp(r'^[0-9a-f]{64}\n[0-9a-f]{64}$').hasMatch(w.data ?? '')),
    );
    final lines = sha512.data!.split('\n');
    expect(lines.map((line) => line.length), [64, 64]);
    final hashColumn = tester.getSize(find.text(_sha256d)).width;
    expect(tester.getSize(find.text(lines.join('\n'))).width, hashColumn);

    int drawnLines(String text) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      );
      final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: text.length));
      return {for (final box in boxes) box.top.round()}.length;
    }

    expect(drawnLines(_sha256d), 1);
    expect(drawnLines(lines.join('\n')), 2);
    expect(drawnLines('Ripemd-160'), 1);

    final decode = tester.getTopLeft(find.text('616263')).dx;
    expect(tester.getTopLeft(find.text(_sha256d)).dx, decode);
    expect(
      find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal),
      findsNWidgets(6),
    );
    expect(find.byType(CopyButton), findsNWidgets(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Classic: Hex, HMAC and Reverse Endianness follow Input, and "…" and ? sit at the right', (tester) async {
    await pumpCalculator(tester, style: SailThemeStyle.classic);

    final title = tester.getRect(find.text('Input'));
    final hex = tester.getRect(hexBox());
    final hmac = tester.getRect(find.text('HMAC'));
    final reverse = tester.getRect(find.text('Reverse Endianness'));
    expect(hex.left - title.right, lessThan(40));
    expect(hmac.left, greaterThan(hex.right));
    expect(reverse.left, greaterThan(hmac.right));
    expect(tester.getRect(menu()).left, greaterThan(reverse.right + 200));
    expect(tester.getRect(find.byType(SailIconBoxButton).last).right, greaterThan(1000));
  });

  testWidgets('Classic: Reverse Endianness reverses the bytes of each hash', (tester) async {
    await pumpCalculator(tester, style: SailThemeStyle.classic);
    final reversed = [
      for (var i = _sha256d.length - 2; i >= 0; i -= 2) _sha256d.substring(i, i + 2),
    ].join();

    await tester.tap(find.text('Reverse Endianness'));
    await tester.pumpAndSettle();
    expect(find.text(reversed), findsOneWidget);
    expect(find.text(_sha256d), findsNothing);
    expect(find.text('616263'), findsOneWidget, reason: 'The input keeps its order');

    await tester.tap(find.text('Reverse Endianness'));
    await tester.pumpAndSettle();
    expect(find.text(_sha256d), findsOneWidget);
  });

  testWidgets('Classic: a hash copies from its right-click menu and from the copy button at its right', (tester) async {
    await pumpCalculator(tester, style: SailThemeStyle.classic);
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(find.text(_sha256d), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied, [_sha256d]);

    final button = find.byKey(const ValueKey('copy Sha256d'));
    final hash = tester.getRect(find.text(_sha256d));
    expect(tester.getRect(button).left, greaterThan(hash.right));
    expect(tester.getRect(button).left - hash.right, lessThan(24));
    expect(tester.getCenter(button).dy, closeTo(hash.center.dy, 2));
  });

  testWidgets('Classic: HMAC shows only the hash table with the HMAC rows', (tester) async {
    await pumpCalculator(tester, style: SailThemeStyle.classic);
    await tester.tap(find.text('HMAC'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).at(1), 'key');
    await tester.pumpAndSettle();

    expect(find.byType(Table), findsOneWidget);
    expect(find.text('HMAC-Sha256'), findsOneWidget);
    expect(find.text('HMAC-Sha512'), findsOneWidget);
    expect(find.text('Decode'), findsNothing);
  });

  testWidgets('the help is a dialog with a ×', (tester) async {
    await pumpCalculator(tester);

    await tester.tap(find.byType(SailIconBoxButton).last);
    await tester.pumpAndSettle();

    expect(find.text('Hash Calculator Help'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is SailIconBoxButton && w.icon == SailSVGAsset.x), findsOneWidget);
  });

  testWidgets('on a phone the input controls fit at 390 px in hex and HMAC mode', (tester) async {
    await pumpPhone(tester);
    await tester.tap(hexBox());
    await tester.pumpAndSettle();
    await tester.tap(find.text('HMAC'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (final part in [find.text('Input'), hexBox(), find.text('HMAC'), menu()]) {
      expect(tester.getRect(part).right, lessThanOrEqualTo(390));
    }
    expect(tester.getRect(find.byType(SailIconBoxButton).last).right, lessThanOrEqualTo(390));
    final hmac = tester.getRect(find.text('HMAC'));
    expect(tester.getRect(find.byType(SailTextField).first).top, greaterThan(hmac.bottom));
    expect(find.byType(SailTextField), findsNWidgets(2));
  });
}
