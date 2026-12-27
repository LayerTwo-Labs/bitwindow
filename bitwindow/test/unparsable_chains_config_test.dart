import 'dart:io';

import 'package:bitwindow/pages/unparsable_chains_config_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import '../../sail_ui/test/modern_harness.dart';

void main() {
  setUpAll(loadModernFonts);

  late ChainsConfigProvider config;
  late bool resolved;
  File? opened;

  Future<void> pumpPage(WidgetTester tester, {String? window}) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('chains_config_');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/chains_config.json').writeAsString('{"binaries": {"zside": "" // note}}');
      config = await ChainsConfigProvider.create(appDir: dir, paranoidMode: true);
      addTearDown(config.dispose);
    });
    resolved = false;
    opened = null;
    final page = UnparsableChainsConfigPage(
      config: config,
      onResolved: () => resolved = true,
      openEditor: (file) async => opened = file,
      modern: window != null,
    );
    if (window == null) {
      await tester.pumpWidget(MaterialApp(home: page));
      return;
    }
    final (:size, :phone, :dark) = modernWindows[window]!;
    await pumpModern(tester, page, size: size, phone: phone, dark: dark);
  }

  testWidgets('the caret of the Modern page points at the bad character', (tester) async {
    await pumpPage(tester, window: 'desktop');
    final source = find.byKey(const ValueKey('parse_error_source'));
    final text = tester.widget<Text>(source).data!;
    final [line, caretLine] = text.split('\n');
    final caret = caretLine.indexOf('^');
    expect(line[caret], '/');
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: source, matching: find.byType(RichText)),
    );
    double x(int offset) => paragraph.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dx;
    expect(x(line.length + 1 + caret), moreOrLessEquals(x(caret), epsilon: 0.5));
  });

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  for (final window in modernWindows.keys) {
    testWidgets('the Modern page on $window names the file, its error and both ways out', (tester) async {
      await pumpPage(tester, window: window);
      expect(tester.takeException(), isNull);
      expect(find.text(config.configFile.path), findsOneWidget);
      expect(find.text(plainError(config.loadError!.split('\n').first)), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Manually Edit'));
        await until(() => opened != null);
      });
      await tester.pump();
      await modernShot('unparsable-$window');
      expect(opened?.path, config.configFile.path);
      expect(find.textContaining('BitWindow continues once it parses'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Restore Defaults'));
        await until(() => resolved);
      });
      await tester.pump();
      expect(resolved, isTrue);
    });
  }

  testWidgets('names the file and offers both ways out', (tester) async {
    await pumpPage(tester);

    expect(find.text('Unparsable chains_config.json'), findsOneWidget);
    expect(find.text(config.configFile.path), findsOneWidget);
    expect(find.text('Restore Defaults'), findsOneWidget);
    expect(find.text('Manually Edit'), findsOneWidget);
  });

  testWidgets('Manually Edit opens the file and continues once it parses', (tester) async {
    await pumpPage(tester);

    // Real time, so the page's recheck timer and file reads both run.
    await tester.runAsync(() async {
      await tester.tap(find.text('Manually Edit'));
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    });
    expect(opened?.path, config.configFile.path);
    expect(resolved, isFalse);

    await tester.runAsync(() async {
      await config.configFile.writeAsString('{"version": 1, "binaries": {}}');
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    });
    expect(resolved, isTrue);
  });

  testWidgets('Restore Defaults rewrites the file and continues', (tester) async {
    await pumpPage(tester);

    await tester.runAsync(() async {
      await tester.tap(find.text('Restore Defaults'));
      await until(() => resolved);
    });
    await tester.pump();

    expect(resolved, isTrue);
    expect(config.loadError, isNull);
    expect(config.getConfig('zside'), isNotNull);
  });
}
