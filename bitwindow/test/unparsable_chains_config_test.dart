import 'dart:io';

import 'package:bitwindow/pages/unparsable_chains_config_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/config/chains_config_provider.dart';

void main() {
  late ChainsConfigProvider config;
  late bool resolved;
  File? opened;

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('chains_config_');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/chains_config.json').writeAsString('{"binaries": {"zside": "" // note}}');
      config = await ChainsConfigProvider.create(appDir: dir, paranoidMode: true);
      addTearDown(config.dispose);
    });
    resolved = false;
    opened = null;
    await tester.pumpWidget(
      MaterialApp(
        home: UnparsableChainsConfigPage(
          config: config,
          onResolved: () => resolved = true,
          openEditor: (file) async => opened = file,
        ),
      ),
    );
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
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();

    expect(resolved, isTrue);
    expect(config.loadError, isNull);
    expect(config.getConfig('zside'), isNotNull);
  });
}
