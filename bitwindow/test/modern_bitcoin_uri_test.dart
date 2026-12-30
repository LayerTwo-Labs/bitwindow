import 'package:bitwindow/utils/bitcoin_uri.dart';
import 'package:bitwindow/widgets/modern_bitcoin_uri.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';
import 'modern_panel_host.dart';
import 'test_utils.dart';

const _address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';

void main() {
  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    (GetIt.I.get<BitcoinConfProvider>() as FakeConf).network = BitcoinNetwork.BITCOIN_NETWORK_MAINNET;
  });

  for (final at in panelSizes.keys) {
    testWidgets('Use gives the link that the panel shows$at', (tester) async {
      final used = <BitcoinURI>[];
      await pumpModernPanel(tester, (context) => showBitcoinUri(context, onUse: used.add), at: at);
      expect(modernButtonOn(tester, 'Use'), isFalse);

      await typeModern(tester, 'bitcoin_uri_text', 'bitcoin:$_address?amount=0.05&label=Shop&message=Order%20118');
      expect(find.text('Shop'), findsOneWidget);
      expect(find.text('Order 118'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('uri$at');

      await tapModern(tester, modernButton('Use'));
      expect((used.single.address, used.single.amount), (_address, 0.05));
      expect(find.byKey(const ValueKey('bitcoin_uri_panel')), findsNothing);
    });
  }

  testWidgets('a wrong link shows its error, and Use stays off', (tester) async {
    await pumpModernPanel(tester, (context) => showBitcoinUri(context, onUse: (_) => fail('no link to use')));
    await typeModern(tester, 'bitcoin_uri_text', 'http://example.com');

    expect(tester.widget<ModernField>(find.byKey(const ValueKey('bitcoin_uri_text'))).error, isNotEmpty);
    expect(modernButtonOn(tester, 'Use'), isFalse);
    await modernShot('uri_error');
  });
}
