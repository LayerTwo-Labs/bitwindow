import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

void main() {
  setUpAll(loadModernFonts);

  for (final MapEntry(:key, value: window) in modernWindows.entries) {
    testWidgets('the shutdown page says which program stops: $key', (tester) async {
      final progress = StreamController<ShutdownProgress>();
      addTearDown(progress.close);
      await pumpModern(
        tester,
        ShutDownPage(binaries: [Thunder()], shutdownStream: progress.stream, onComplete: () {}),
        size: window.size,
        phone: window.phone,
        dark: window.dark,
      );
      await tester.pump(const Duration(seconds: 4));
      progress.add(ShutdownProgress(totalCount: 2, completedCount: 1, currentBinary: 'Thunder'));
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        find.widgetWithText(ModernText, 'Shutting down Thunder is taking longer than usual. Hang tight...'),
        findsOneWidget,
      );
      await modernShot('shutdown_$key');
      await tester.pumpWidget(const SizedBox());
    });
  }
}
