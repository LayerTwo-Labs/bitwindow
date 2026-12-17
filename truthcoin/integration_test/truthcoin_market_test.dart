import 'dart:io';
import 'dart:ui' as ui;

// The finders need the Material Dialog and TextField types.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:truthcoin/truthcoin_module.dart';

// sidechain-orchestrator/truthcoin_app_ui_integration_test.go starts the
// regtest stack, funds the Truthcoin wallet, and runs this file once per phase.
const phase = String.fromEnvironment('TRUTHCOIN_UI_PHASE');
const shotsDir = String.fromEnvironment('TRUTHCOIN_UI_SHOTS');

const binaryTitle = 'Will it rain in Oslo on 1 June 2027?';
const categoryTitle = 'Which color wins the 2027 vote?';
const buyShares = 100;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Truthcoin market sticks: $phase', (tester) async {
    expect(phase, isNotEmpty, reason: 'run this through TestTruthcoinAppUI');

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
      await runSidechainApp(TruthcoinModule());
      final ui = _AppDriver(tester, phase);
      await ui.waitFor(() => tester.any(find.text('Markets').hitTestable()), 'the app', timeout: 120);
      await ui.tap(find.text('Markets').hitTestable());
      await ui.waitFor(() => tester.any(find.text('Prediction markets').hitTestable()), 'the market page');
      await ui.shot('markets');

      switch (phase) {
        case 'create':
          await ui.createMarket(binaryTitle, 'Yes if the Oslo station logs rain.', () async {
            await ui.enter('Decision-specific question', 'Rain in Oslo on 1 June 2027?');
            await ui.enter('No / False', 'No');
            await ui.enter('Yes / True', 'Yes');
          });
          await ui.waitForMarket(binaryTitle, 'binary');

          await ui.createMarket(categoryTitle, 'The color with the most votes wins.', () async {
            await ui.tap(find.text('Category').hitTestable());
            await ui.enter('Decision-specific question', 'Which color wins?');
            await ui.enter('Red, Green, Blue', 'Red, Green, Blue');
          });
          await ui.waitForMarket(categoryTitle, 'category');

        case 'app-restart':
          await ui.waitForMarket(binaryTitle, 'binary');
          await ui.waitForMarket(categoryTitle, 'category');

        case 'node-restart-buy':
          await ui.waitForMarket(binaryTitle, 'binary');
          await ui.waitForMarket(categoryTitle, 'category');
          await ui.tap(find.text(binaryTitle).hitTestable());
          await ui.waitFor(() => tester.any(find.widgetWithText(TextField, 'Shares to buy')), 'the trade card');
          await ui.shot('detail');
          await ui.enter('Shares to buy', '$buyShares');
          await ui.waitFor(() => tester.any(find.text('Chance after trade')), 'the buy preview');
          await ui.shot('buy-preview');
          await ui.tap(find.textContaining(RegExp(r'^Buy ')).hitTestable());
          await ui.waitFor(() => tester.any(find.text('Confirm buy')), 'the buy confirmation');
          await ui.shot('buy-confirm');
          await ui.tap(find.text('Confirm buy'));
          await ui.waitFor(() => !tester.any(find.text('Confirm buy')), 'the dialog to close');
          await ui.shot('buy-sent');
          await ui.waitForPosition();

        case 'position':
          await ui.waitForMarket(binaryTitle, 'binary');
          await ui.waitForPosition();

        default:
          fail('unknown phase $phase');
      }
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
  final String phase;
  int _shotIndex = 0;

  _AppDriver(this.tester, this.phase);

  Future<void> createMarket(String title, String resolution, Future<void> Function() fillDecision) async {
    await tap(find.text('Create market').hitTestable());
    await waitFor(() => tester.any(find.text('Create a market')), 'the create page');
    await enter('Will the coin price close above 200,000 dollars on 31 December 2027?', title);
    await enter('State the source and the exact condition a voter reads.', resolution);
    await waitFor(() => !tester.any(find.text('Periods load')), 'the open periods');
    await fillDecision();
    await shot('create-form');
    final create = find.widgetWithText(SailButton, 'Create market').hitTestable();
    await waitFor(
      () => tester.any(create) && !tester.widget<SailButton>(create.first).disabled,
      'Create market to enable',
    );
    await tap(create);
    await waitFor(() => tester.any(find.text('Confirm create')), 'the create confirmation');
    await shot('create-confirm');
    await tap(find.text('Confirm create'));
    await waitFor(() => tester.any(find.textContaining('Market created')), 'the created toast', timeout: 60);
    await shot('created');
  }

  /// Waits on the market page, with no extra tap, until the card of [title] shows.
  Future<void> waitForMarket(String title, String name) async {
    await waitFor(() => tester.any(find.text(title).hitTestable()), 'the market "$title" in the list', timeout: 120);
    await shot('list-$name');
  }

  /// Waits on the portfolio, with no extra tap, until it lists the bought shares.
  Future<void> waitForPosition() async {
    await tap(find.text('Portfolio').hitTestable());
    final positions = find.widgetWithText(SailCard, 'Open positions');
    await waitFor(
      () =>
          tester.any(find.descendant(of: positions, matching: find.text(binaryTitle))) &&
          tester.any(find.descendant(of: positions, matching: find.text('$buyShares'))),
      'the position in "$binaryTitle"',
      timeout: 120,
    );
    await shot('position');
  }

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
    final file = File('$shotsDir/$phase-${_shotIndex.toString().padLeft(2, '0')}-$name.png');
    await file.writeAsBytes(png!.buffer.asUint8List());
    debugPrint('screenshot: ${file.path}');
  }
}
