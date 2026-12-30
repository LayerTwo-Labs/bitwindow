import 'package:bitwindow/pages/more_page.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/modern_bitcoin_uri.dart';
import 'package:bitwindow/widgets/modern_message_signer.dart';
import 'package:bitwindow/widgets/modern_proof_of_funds.dart';
import 'package:bitwindow/widgets/modern_psbt_signer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'modern_page.dart';
import 'modern_panel_host.dart';
import 'modern_wallet_fakes.dart';

class _Bitwindow extends FakeBitwindow {
  @override
  final MockWalletAPI wallet = MockWalletAPI();
}

void main() {
  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    registerWalletFakes();
    GetIt.I
      ..unregister<BitwindowRPC>()
      ..registerSingleton<BitwindowRPC>(_Bitwindow())
      ..registerSingleton<AppRouter>(AppRouter());
  });

  for (final (label, panel) in [
    ('PSBT Signer', PsbtSignerPanel),
    ('Proof of Funds', ProofOfFundsPanel),
    ('Open URI Link', BitcoinUriPanel),
    ('Sign / Verify Message', MessageSignerPanel),
  ]) {
    testWidgets('$label on the More page opens its panel', (tester) async {
      await pumpModernPanel(
        tester,
        (context) =>
            moreGroups(context).values.expand((items) => items).firstWhere((item) => item.label == label).onTap!(),
      );
      expect(find.byType(panel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a panel of the More page takes the right column', (tester) async {
    await pumpModernPage(tester, const MorePage(), size: const Size(1440, 900));
    await tester.tap(find.byKey(const ValueKey('more_PSBT Signer')));
    await tester.pumpAndSettle();
    final panel = tester.getTopLeft(find.byType(PsbtSignerPanel));
    final page = tester.getRect(find.byKey(const ValueKey('modern_main')));
    expect(panel, Offset(page.right + modernGap, page.top));
  });

  testWidgets('each row of the wallet menu on a phone has an icon of its own', (tester) async {
    List<PlatformMenuItem> encryption({required bool encrypted}) => encryptionMenuGroups(
      encrypted: encrypted,
      hasWallet: true,
      onEncrypt: () {},
      onLock: () {},
      onChangePassword: () {},
      onRemoveEncryption: () {},
    );
    await pumpModernPage(
      tester,
      ShellMenus(
        menus: [
          PlatformMenu(
            label: 'Wallet',
            menus: [...encryption(encrypted: false), ...encryption(encrypted: true)],
          ),
        ],
        child: const MorePage(),
      ),
      size: const Size(390, 3000),
      phone: true,
    );
    for (final label in ['Encrypt Wallet', 'Lock Wallet', 'Change Password', 'Remove Encryption']) {
      final row = tester.widget<ModernRow>(find.byKey(ValueKey('more_$label')));
      expect(row.icon, isNot(SailSVGAsset.chevronRight), reason: label);
    }
  });
}
