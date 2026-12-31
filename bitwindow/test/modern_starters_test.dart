import 'dart:io';

import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/widgets/starters_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';
import 'modern_page.dart';
import 'test_utils.dart';

const _master = 'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const _thunder = 'zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo zoo wrong';

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  bool networkSupportsSidechains = true;

  @override
  BitcoinNetwork get network => BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? get activeWalletId => 'first';

  @override
  WalletData? get primaryWallet => WalletData(
    version: 1,
    master: MasterWallet(mnemonic: _master, seedHex: '', masterKey: '', chainCode: ''),
    l1: L1Wallet(mnemonic: _master),
    sidechains: const [],
    id: 'first',
    name: 'Savings',
    gradient: WalletGradient.fromWalletId('first'),
    createdAt: DateTime.utc(2026),
    walletType: BinaryType.BINARY_TYPE_UNSPECIFIED,
    isElectrum: true,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletWriter extends ChangeNotifier implements WalletWriterProvider {
  bool passphrase = false;
  String? thunder = _thunder;
  Object? failure;

  @override
  Future<Map<String, dynamic>?> loadMasterStarter() async {
    if (failure case final failure?) {
      throw failure;
    }
    return {'name': 'Master', 'mnemonic': _master, 'has_passphrase': passphrase};
  }

  @override
  Future<String?> getL1Starter() async => _master;

  @override
  Future<String?> getSidechainStarter(int sidechainSlot) async => sidechainSlot == Thunder().slot ? thunder : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _WalletWriter wallet;
  late _WalletReader reader;
  late _Conf conf;
  final copied = <String>[];

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    copied.clear();
    wallet = _WalletWriter();
    reader = _WalletReader();
    conf = _Conf();
    GetIt.I.allowReassignment = true;
    addTearDown(() => GetIt.I.allowReassignment = false);
    GetIt.I
      ..registerSingleton<BitcoinConfProvider>(conf)
      ..registerSingleton<WalletReaderProvider>(reader)
      ..registerSingleton<WalletWriterProvider>(wallet)
      ..registerSingleton<BinaryProvider>(
        BinaryProvider.test(appDir: Directory.systemTemp, binaries: [BitcoinCore(), Thunder(), BitNamesII()]),
      );
  });

  Future<void> show(WidgetTester tester, {Size size = modernDesktop, bool phone = false, bool dark = false}) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return call.method == 'Clipboard.getData' ? {'text': copied.last} : null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpModernPage(tester, const StartersTab(), size: size, phone: phone, dark: dark);
    await settleModern(tester);
  }

  Finder button(String label) => find.widgetWithText(ModernButton, label);
  bool enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label)).onPressed != null;

  Future<void> confirm(WidgetTester tester) async {
    await tapModern(tester, find.text(understoodRiskText));
    await tapModern(tester, find.text(verifiedPlaceText));
  }

  testWidgets('the rows hide the words, and a chain with no starter opens nothing', (tester) async {
    await show(tester);
    expect(find.text('Wallet: Savings'), findsOneWidget);
    expect(find.text('Reveal'), findsNWidgets(3));
    expect(find.text('No starter generated'), findsOneWidget);
    expect(find.textContaining('zoo'), findsNothing);
    await tapModern(tester, find.text('BitNames II'));
    expect(find.byType(ModernPanel), findsNothing);
  });

  testWidgets('a network with no sidechains shows no Layer 2', (tester) async {
    conf.networkSupportsSidechains = false;
    await show(tester);
    expect(find.text('Layer 1'), findsOneWidget);
    expect(find.text('Layer 2'), findsNothing);
  });

  testWidgets('the words show only after both confirmations, and Hide asks again', (tester) async {
    await show(tester);
    await tapModern(tester, find.text('Thunder'));
    for (final warning in seedWarnings) {
      expect(find.text(warning), findsOneWidget);
    }
    expect((enabled(tester, 'Reveal'), enabled(tester, 'Copy')), (false, false));
    await tapModern(tester, find.text(understoodRiskText));
    expect((enabled(tester, 'Reveal'), enabled(tester, 'Copy')), (false, false));
    await tapModern(tester, find.text(verifiedPlaceText));
    await tapModern(tester, button('Reveal'));
    expect(find.text(_thunder), findsOneWidget);
    await modernShot('starters-revealed');

    await tapModern(tester, button('Hide'));
    expect(find.text(_thunder), findsNothing);
    expect(enabled(tester, 'Reveal'), isFalse);
  });

  testWidgets('Copy needs both confirmations and keeps the words hidden', (tester) async {
    await show(tester);
    await tapModern(tester, find.text('Thunder'));
    await tapModern(tester, button('Copy'));
    expect(copied, isEmpty);
    await confirm(tester);
    await tapModern(tester, button('Copy'));
    expect(copied, [_thunder]);
    expect(find.text(_thunder), findsNothing);
    expect(find.text('Thunder seed phrase copied to clipboard'), findsOneWidget);
    await tester.pump(const Duration(seconds: 60));
    expect(copied, [_thunder, '']);
  });

  testWidgets('a starter that goes away does not stay on screen', (tester) async {
    await show(tester);
    await tapModern(tester, find.text('Thunder'));
    await confirm(tester);
    await tapModern(tester, button('Reveal'));
    wallet.thunder = null;
    reader.notifyListeners();
    await settleModern(tester);
    expect(find.text(_thunder), findsNothing);
    expect(find.text('No starter generated'), findsWidgets);
  });

  testWidgets('a seed with a passphrase says to keep the passphrase', (tester) async {
    wallet.passphrase = true;
    await show(tester);
    expect(find.textContaining('+ passphrase'), findsNWidgets(2));
    await tapModern(tester, find.widgetWithText(ModernRow, 'Master'));
    expect(find.text(seedPassphraseText), findsOneWidget);
    await confirm(tester);
    await tapModern(tester, button('Reveal'));
    expect(find.text(seedPassphraseText), findsOneWidget);
    await modernShot('starters-passphrase');
  });

  testWidgets('a failed read says why', (tester) async {
    wallet.failure = 'could not read the wallet';
    await show(tester);
    expect(find.text('Could not read the wallet'), findsOneWidget);
  });

  testWidgets('About opens as a panel with its links', (tester) async {
    await pumpModernPage(
      tester,
      Builder(builder: (context) => ModernButton('Open', onPressed: () => showAbout(context))),
    );
    await tapModern(tester, find.text('Open'));
    expect(find.text('About Drivechain'), findsOneWidget);
    expect(find.textContaining('MIT software license'), findsOneWidget);
    await modernShot('about');
  });

  for (final MapEntry(key: name, value: look) in modernLooks.entries) {
    testWidgets('picture $name', (tester) async {
      await show(tester, size: look.size, phone: look.phone, dark: look.dark);
      await modernShot('starters-$name');
      expect(tester.takeException(), isNull);
      await tapModern(tester, find.text('Thunder'));
      await modernShot('starters-$name-panel');
      expect(tester.takeException(), isNull);
    });
  }
}
