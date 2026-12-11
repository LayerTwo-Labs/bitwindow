import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork networkFromOption(NetworkOption option) => switch (option.network) {
    'mainnet' => BitcoinNetwork.BITCOIN_NETWORK_MAINNET,
    'ecash' => BitcoinNetwork.BITCOIN_NETWORK_ECASH,
    _ => BitcoinNetwork.BITCOIN_NETWORK_UNSPECIFIED,
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final options = [
    NetworkOption(id: 'bitcoin', network: 'mainnet', displayName: 'Bitcoin'),
    NetworkOption(id: 'ecash', network: 'ecash', displayName: 'eCash'),
    NetworkOption(id: 'other', network: 'other', displayName: 'Other'),
  ];

  test('each item carries the colour dot of its network, and the label rule names it', () {
    final items = networkDropdownItems(_Conf(), options, label: (o) => '${o.displayName}!');

    expect([for (final i in items) i.value], ['bitcoin', 'ecash', 'other']);
    final labels = [for (final i in items) i.child! as NetworkOptionLabel];
    expect([for (final l in labels) l.name], ['Bitcoin!', 'eCash!', 'Other!']);
    expect([for (final l in labels) l.color], [SailColorScheme.orange, SailColorScheme.red, null]);
  });

  testWidgets('a long name cuts to fit a narrow row', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: const Center(
            child: SizedBox(
              width: 60,
              child: NetworkOptionLabel(name: 'A very long network name', color: SailColorScheme.red),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
