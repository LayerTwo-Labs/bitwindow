import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:thunder/pages/throughput_page.dart';

import '../../sail_ui/test/modern_harness.dart';
import 'test_utils.dart';

class _Node extends MockThunderRPC {
  Object? fault;

  @override
  Future<int> getBlockCount() async => fault == null ? 4400 : throw fault!;

  @override
  Future<Map<String, dynamic>?> getBlock(String hash) async => {
    'header': {
      'roots': ['a', 'b', 'c'],
    },
  };
}

void main() {
  late _Node node;

  setUp(() async {
    await loadModernFonts();
    await registerTestDependencies();
    node = _Node();
    GetIt.I.registerSingleton<ThunderRPC>(node);
    throughputView.value = 0;
  });

  tearDown(() async {
    throughputView.value = 0;
    await GetIt.I.reset();
  });

  Future<void> open(WidgetTester tester, String tab, {String window = 'desktop'}) async {
    final (:size, :phone, :dark) = modernWindows[window]!;
    throughputView.value = ThroughputPage.labels.indexOf(tab);
    await pumpModern(
      tester,
      const ThroughputPage(),
      size: size,
      phone: phone,
      dark: dark,
      shell: true,
      onBack: () async {},
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('each tab shows its facts, its table, its explanation and its source', (tester) async {
    await open(tester, 'Block Size');
    expect(find.text('8.32 MiB at block 4,400'), findsOneWidget);
    expect(find.text('8.65 MiB at block 8,640 (in 4,240 blocks)'), findsOneWidget);
    expect(find.text('Year 10'), findsOneWidget);
    expect(find.text('888 MiB'), findsOneWidget);
    expect(find.text('How It Works'), findsOneWidget);
    expect(find.text('How This Helps Scaling'), findsOneWidget);
    expect(find.text('Sidechains for Scaling: Thunder Network'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pill_Validation Speed')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('10 blocks of 960 MB in 303.5 s, about 30 s a block'), findsOneWidget);
    expect(find.text('29.4 s'), findsOneWidget);
    expect(find.text('4.9% of 600 s'), findsOneWidget);
    expect(find.text('888 MiB · 12.4 Mbit/s'), findsOneWidget);
    expect(find.text('The Thunder Performance Contest'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pill_UTreeXO')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('3 (96 bytes)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pill_Fraud Proofs')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('A Total That Lies'), findsOneWidget);
    expect(find.text('One node, its two children and the branch to the root'), findsOneWidget);
    expect(find.text('Meditations on Fraud Proofs'), findsOneWidget);
    expect(throughputView.value, 3);
  });

  testWidgets('a node that does not answer shows the error', (tester) async {
    node.fault = Exception('refused');
    await open(tester, 'UTreeXO');
    expect(find.textContaining('Could not read the Thunder node'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    await modernShot('thunder_error');
  });

  for (final window in modernWindows.keys) {
    for (final tab in ThroughputPage.labels) {
      testWidgets('$tab fits the $window window', (tester) async {
        await open(tester, tab, window: window);
        expect(tester.takeException(), isNull);
        await modernShot('thunder_${tab.toLowerCase().replaceAll(' ', '_')}_$window');
      });
    }
  }
}
