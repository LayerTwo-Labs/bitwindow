import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

const _quotes = <Map<String, String>>[
  {'quote': 'Poorly paid labor is inefficient labor, the world over.', 'author': 'Henry George'},
];

final _wallet = WalletMetadata(
  id: 'w1',
  name: 'wallet1',
  gradient: WalletGradient.fromWalletId('w1'),
  createdAt: DateTime(2026),
  lastUsed: DateTime(2026),
);

Future<void> _pump(WidgetTester tester, SailThemeStyle style) async {
  await tester.binding.setSurfaceSize(const Size(1024, 400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    SailTheme(
      data: SailThemeData.lightTheme(SailColorScheme.orange, false, SailFontValues.inter, style),
      child: MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(8),
            child: QuoteBar(
              quotes: _quotes,
              leading: QuoteBarControls(
                rows: [
                  (
                    label: 'Network:',
                    control: SailDropdownButton<String>(
                      key: const Key('network'),
                      value: 'regtest',
                      items: [SailDropdownItem<String>(value: 'regtest', label: 'Regtest')],
                      onChanged: (_) {},
                    ),
                    action: SailButton(
                      key: const Key('telegram'),
                      label: 'Open Telegram',
                      variant: ButtonVariant.outline,
                      small: true,
                      onPressed: () async {},
                    ),
                  ),
                  (
                    label: 'Wallet:',
                    control: WalletDropdown(
                      key: const Key('wallet'),
                      currentWallet: _wallet,
                      availableWallets: [_wallet],
                      onWalletSelected: (_) {},
                      onCreateWallet: () {},
                    ),
                    action: const NotificationBell(key: Key('bell'), label: 'Set Notifications'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUp(() {
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
  });

  tearDown(() async => GetIt.I.reset());

  for (final style in [SailThemeStyle.classic, SailThemeStyle.bitwindowV2]) {
    testWidgets('the controls stack in aligned columns left of the quote (${style.name})', (tester) async {
      await _pump(tester, style);

      expect(tester.takeException(), isNull);
      double left(String key) => tester.getTopLeft(find.byKey(Key(key))).dx;
      expect(left('network'), left('wallet'));
      expect(left('telegram'), left('bell'));
      expect(tester.getTopLeft(find.text('Network:')).dx, tester.getTopLeft(find.text('Wallet:')).dx);
      expect(
        tester.getTopLeft(find.byKey(const Key('network'))).dy,
        lessThan(tester.getTopLeft(find.text('Wallet:')).dy),
      );
      expect(left('telegram'), lessThan(tester.getTopLeft(find.textContaining('Poorly paid')).dx));
      expect(find.text('Set Notifications'), findsOneWidget);
    });
  }

  testWidgets('Set Notifications opens the notification panel', (tester) async {
    await _pump(tester, SailThemeStyle.bitwindowV2);

    await tester.tap(find.text('Set Notifications'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Notifications'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
