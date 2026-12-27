import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/network_switch_page.dart';
import 'package:sail_ui/pages/router.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

const _message = 'The M4 Explorer is where you would see the status of sidechain withdrawals.';

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  final swaps = <String>[];
  Completer<void>? swap;

  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_MAINNET;

  @override
  List<NetworkOption> drivechainNetworkOptions = [
    NetworkOption(id: 'ecash', displayName: 'eCash', network: 'ecash'),
    NetworkOption(id: 'signet', displayName: 'Signet', network: 'signet'),
    NetworkOption(id: 'regtest', displayName: 'Regtest', network: 'regtest'),
  ];

  @override
  BitcoinNetwork networkFromOption(NetworkOption option) => switch (option.id) {
    'ecash' => BitcoinNetwork.BITCOIN_NETWORK_ECASH,
    'signet' => BitcoinNetwork.BITCOIN_NETWORK_SIGNET,
    _ => BitcoinNetwork.BITCOIN_NETWORK_REGTEST,
  };

  @override
  Future<void> swapNetworkById(BuildContext context, String id) {
    swaps.add(id);
    return (swap = Completer()).future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Conf conf;

  setUpAll(loadModernFonts);
  setUp(() => GetIt.I.registerSingleton<BitcoinConfProvider>(conf = _Conf()));
  tearDown(() => GetIt.I.reset());

  for (final MapEntry(key: window, value: (:size, :phone, :dark)) in modernWindows.entries) {
    testWidgets('Drivechains Not Enabled on $window', (tester) async {
      await pumpModern(tester, const NetworkSwitchPage(), size: size, phone: phone, dark: dark);
      await modernShot('network-switch-$window');
      expect(tester.takeException(), isNull);
      expect(find.text('Drivechains Not Enabled'), findsOneWidget);
      expect(tester.widget<ModernChoiceRow>(find.byKey(const ValueKey('network_signet'))).selected, isTrue);
      expect(find.byKey(const ValueKey('modern_step_back')), findsNothing);
    });

    testWidgets('Coming soon on $window', (tester) async {
      await pumpModern(
        tester,
        ComingSoonPage(router: AppRouter(), message: _message),
        size: size,
        phone: phone,
        dark: dark,
      );
      await modernShot('coming-soon-$window');
      expect(tester.takeException(), isNull);
      expect(find.text('This Could Be Bitcoin'), findsOneWidget);
      expect(find.textContaining('take a peek into the future'), findsOneWidget);
      expect(find.text(_message), findsOneWidget);
      expect(find.text('Switch to Signet'), findsOneWidget);
    });
  }

  testWidgets('a switch sends the selected network, locks the page and shows its error', (tester) async {
    await pumpModern(tester, const NetworkSwitchPage());
    await tester.tap(find.text('eCash'));
    await tester.pump();
    await tester.tap(find.text('Switch Network'));
    await tester.pump();
    expect(conf.swaps, ['ecash']);
    await tester.tap(find.text('Regtest'), warnIfMissed: false);
    await tester.pump();
    expect(tester.widget<ModernChoiceRow>(find.byKey(const ValueKey('network_ecash'))).selected, isTrue);

    conf.swap!.completeError('no peers');
    await tester.pump();
    await tester.pump();
    await modernShot('network-switch-error');
    expect(find.text('Error switching network: no peers'), findsOneWidget);
  });

  testWidgets('a catalog without Signet selects its first network', (tester) async {
    conf.drivechainNetworkOptions = [conf.drivechainNetworkOptions.first];
    await pumpModern(tester, const NetworkSwitchPage());
    await tester.tap(find.text('Switch Network'));
    await tester.pump();
    expect(conf.swaps, ['ecash']);
    conf.swap!.completeError('stop');
    await tester.pump();
  });

  testWidgets('Back closes Coming soon', (tester) async {
    await pumpModern(
      tester,
      Builder(
        builder: (context) => ModernLink(
          'open',
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => ComingSoonPage(router: AppRouter(), message: _message),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('modern_step_back')));
    await tester.pumpAndSettle();
    expect(find.byType(ComingSoonPage), findsNothing);
  });
}
