import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  setUp(() {
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
  });

  tearDown(() async => GetIt.I.reset());

  testWidgets('two toasts with the same text show at the same time', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
          child: const Scaffold(body: Stack(children: [NotificationToastOverlay()])),
        ),
      ),
    );

    final notifications = GetIt.I.get<NotificationProvider>();
    for (var i = 0; i < 2; i++) {
      notifications.add(title: 'News send failed', content: 'Not enough coins', dialogType: DialogType.error);
      await tester.pump();
    }

    expect(tester.takeException(), isNull);
    expect(find.text('Not enough coins'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 6));
  });
}
