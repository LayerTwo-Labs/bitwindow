import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:thunder/pages/throughput_page.dart';
import 'package:thunder/thunder_module.dart';

import 'test_utils.dart';

class _Tip extends MockThunderRPC {
  @override
  Future<int> getBlockCount() async => 4400;

  @override
  Future<Map<String, dynamic>?> getBlock(String hash) async => {
    'header': {
      'roots': ['a', 'b', 'c'],
    },
  };
}

void main() {
  test('the limit follows the node: 8 MiB, 4% a step for 120 steps, then 888 MiB', () {
    expect(thunderBodySizeLimit(0), 8388608);
    expect(thunderBodySizeLimit(4319), 8388608);
    expect(thunderBodySizeLimit(4320), 8724152);
    expect(thunderBodySizeLimit(120 * 4320 - 1), lessThan(8388608 * 111));
    expect(thunderBodySizeLimit(120 * 4320), 8388608 * 111);
    expect(thunderBodySizeLimit(10000000), 8388608 * 111);
    expect(nextLimitStep(4400), 8640);
    expect(nextLimitStep(120 * 4320), isNull);
  });

  test('capacity and projections scale with the block size', () {
    expect(txPerSecond(8388608).round(), 101);
    expect(txPerSecond(8388608 * 111).round(), 11246);
    expect(projectedSeconds(960000000), closeTo(30.35, 1e-9));
    expect(megabitsPerSecond(8388608 * 111), closeTo(12.4, 0.05));
  });

  test('Throughput is the chain tab of Thunder, with an icon', () {
    final tabs = ThunderModule().tabs;
    expect(tabs.map((t) => t.label), ['Throughput']);
    expect(tabs.single.icon, SailSVGAsset.activity);
  });

  testWidgets('four sub-tabs: the live limit, the speed, the UTreeXO roots and the fraud proof commitments', (
    tester,
  ) async {
    await registerTestDependencies();
    GetIt.I.registerSingleton<ThunderRPC>(_Tip());
    addTearDown(() => GetIt.I.unregister<ThunderRPC>());
    addTearDown(() => throughputView.value = 0);

    await tester.pumpSailPage(const ThroughputPage());
    await tester.pumpAndSettle();
    for (final label in ThroughputPage.labels) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('8.32 MiB at block 4,400'), findsOneWidget);
    expect(find.text('8.65 MiB at block 8,640 (in 4,240 blocks)'), findsOneWidget);
    expect(find.text('888 MiB'), findsOneWidget);

    await tester.tap(find.text('Validation Speed'));
    await tester.pumpAndSettle();
    expect(find.text('10 blocks of 960 MB in 303.5 s, about 30 s a block'), findsOneWidget);
    expect(find.text('29.4 s'), findsOneWidget);

    await tester.tap(find.text('UTreeXO'));
    await tester.pumpAndSettle();
    expect(find.text('3 (96 bytes)'), findsOneWidget);

    await tester.tap(find.text('Fraud Proofs'));
    await tester.pumpAndSettle();
    expect(find.text('each node commits to the total fees and total size below it'), findsOneWidget);
    expect(find.text('Meditations on Fraud Proofs'), findsOneWidget);
    expect(throughputView.value, 3);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
