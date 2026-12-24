import 'dart:io';
import 'dart:ui' as ui;

import 'package:bitnames/bitnames_module.dart';
// The finders need the Material TextField type.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

// sidechain-orchestrator/bitnames_app_ui_integration_test.go starts the
// regtest stack, funds the BitNames wallet, and runs this file.
const shotsDir = String.fromEnvironment('BITNAMES_UI_SHOTS');

const name = 'freedommonk';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('BitNames app registers a name with no domain', (tester) async {
    final errorHandler = FlutterError.onError;
    final errorBuilder = ErrorWidget.builder;
    final layoutFaults = <String>[];
    final faults = <String>[];
    FlutterError.onError = (details) {
      final text = details.exceptionAsString();
      if (text.contains('mouse_tracker.dart') ||
          text.contains('KeyDownEvent is dispatched') ||
          text.contains('_debugDuringDeviceUpdate')) {
        return;
      }
      if (text.contains('overflowed')) {
        layoutFaults.add(text);
        return;
      }
      faults.add('${details.exceptionAsString()}\n${details.stack}');
    };

    try {
      await runSidechainApp(BitnamesModule());
      final ui = _AppDriver(tester);
      await ui.waitFor(() => tester.any(find.text('BitNames').hitTestable()), 'the app', timeout: 120);
      await ui.tap(find.text('BitNames').hitTestable());
      await ui.waitFor(() => tester.any(find.text('Register New Bitname')), 'the BitNames page');
      await ui.shot('bitnames');

      await ui.tap(find.text('Register New Bitname'));
      await ui.tap(find.text('Reserve').hitTestable());
      await ui.enter('Enter name to reserve', name);
      await ui.shot('reserve-form');
      await ui.tap(find.widgetWithText(SailButton, 'Reserve'));
      await ui.waitFor(
        () => tester.any(find.textContaining('reserved successfully')),
        'the reservation',
        timeout: 60,
      );
      await ui.shot('reserved');

      // The node registers only a confirmed reservation.
      await ui.waitBlocks(2);

      await ui.tap(find.text('Register').hitTestable());
      await ui.enter('Enter name to register', name);
      await ui.shot('register-form');
      await ui.tap(find.widgetWithText(SailButton, 'Register'));
      await ui.waitFor(
        () => tester.any(find.textContaining('registered successfully')),
        'the registration with no domain',
        timeout: 60,
      );
      await ui.shot('registered');

      final mine = find.widgetWithText(SailCard, 'Your Bitnames');
      await ui.waitFor(
        () => tester.any(find.descendant(of: mine, matching: find.text(name))),
        'the name in Your Bitnames',
        timeout: 120,
      );
      await ui.shot('your-bitnames');
    } finally {
      FlutterError.onError = errorHandler;
      ErrorWidget.builder = errorBuilder;
      for (final fault in layoutFaults.toSet()) {
        debugPrint('LAYOUT FAULT: $fault');
      }
    }
    expect(faults, isEmpty, reason: faults.join('\n\n'));
  });
}

class _AppDriver {
  final WidgetTester tester;
  int _shotIndex = 0;

  _AppDriver(this.tester);

  Future<void> waitFor(bool Function() ready, String what, {int timeout = 90}) async {
    final deadline = DateTime.now().add(Duration(seconds: timeout));
    while (true) {
      await tester.pump(const Duration(milliseconds: 250));
      if (ready()) {
        return;
      }
      if (DateTime.now().isAfter(deadline)) {
        await shot('timeout');
        fail('timed out after ${timeout}s waiting for $what');
      }
    }
  }

  Future<void> waitBlocks(int count) async {
    final rpc = GetIt.I<BitnamesRPC>();
    final start = await rpc.getBlockCount();
    final deadline = DateTime.now().add(Duration(seconds: 30 * count + 30));
    while (await rpc.getBlockCount() < start + count) {
      if (DateTime.now().isAfter(deadline)) {
        fail('the BitNames chain stayed below height ${start + count}');
      }
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> tap(Finder finder) async {
    await waitFor(() => tester.any(finder), 'a widget to tap: $finder');
    await tester.ensureVisible(finder.first);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(finder.first);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> enter(String hint, String text) async {
    final field = find.widgetWithText(TextField, hint).last;
    await waitFor(() => tester.any(field), 'a text field: $hint');
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> shot(String name) async {
    if (shotsDir.isEmpty) {
      return;
    }
    await tester.pump(const Duration(milliseconds: 300));
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & view.size, pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    _shotIndex++;
    final file = File('$shotsDir/bitnames-${_shotIndex.toString().padLeft(2, '0')}-$name.png');
    await file.writeAsBytes(png!.buffer.asUint8List());
    debugPrint('screenshot: ${file.path}');
  }
}
