import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';

import 'dart:io';

import 'package:bitwindow/pages/wallet/wallet_hd.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

const _walletPath = "m/84'/1'/0'/0";
const _taprootAddress = 'bcrt1plelv4m5avu2p8vszg53ap3hlktf9hvd36zgrqcpcgmqtgjuv4r8qapj79j';
const _publicKey = '020953e9f40d8c1fe3a6b7b2e9f1f0a2c3d4e5f60718293a4b5c6d7e8f90a1b2c3';
const _wif = 'cVt4o7BGAig1UXywgGSmARhxMdzP5qvQsxKkSsc1XEkw3tDTQFpy';

class _Wallet implements OrchestratorWalletRPC {
  @override
  Future<wmpb.ExploreSeedResponse> exploreSeed({
    String mnemonic = '',
    String passphrase = '',
    String walletId = '',
    required String basePath,
    required int startIndex,
    required int count,
  }) async {
    final path = basePath.isEmpty ? _walletPath : basePath;
    final tracked = walletId.isNotEmpty && path == _walletPath;
    return wmpb.ExploreSeedResponse(
      mnemonic: walletId.isEmpty ? '' : 'words of the wallet',
      basePath: path,
      seedHex: 'seed',
      xprv: 'xprv',
      xpub: 'xpub',
      walletTracksKeys: tracked,
      keys: [
        wmpb.ExploredKey(
          path: '$path/0',
          address: _taprootAddress,
          publicKey: _publicKey,
          wif: _wif,
          useKnown: tracked,
          used: tracked,
          balanceSats: Int64(tracked ? 12345678 : 0),
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final OrchestratorWalletRPC wallet = _Wallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BitcoinConf implements BitcoinConfProvider {
  @override
  bool get usesMainnetParams => false;

  @override
  BitcoinNetwork get network => BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  String ecashNetworkId = '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(loadBundledFonts);

  setUp(() async {
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<BitcoinConfProvider>(_BitcoinConf());
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator());
    final reader = WalletReaderProvider(Directory.systemTemp)
      ..wallets = [
        WalletData(
          version: 1,
          master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
          l1: L1Wallet(mnemonic: ''),
          sidechains: const [],
          id: 'wallet-one',
          name: 'Wallet one',
          gradient: WalletGradient.fromWalletId('wallet-one'),
          createdAt: DateTime.utc(2026),
          walletType: BinaryType.BINARY_TYPE_BITCOIND,
        ),
      ]
      ..activeWalletId = 'wallet-one';
    GetIt.I.registerSingleton<WalletReaderProvider>(reader);
    await registerTestDependencies();
  });

  tearDown(() => GetIt.I.reset());

  Future<void> showKeys(WidgetTester tester, double width) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 1400);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            false,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: const Scaffold(
            body: Padding(
              padding: EdgeInsets.symmetric(horizontal: SailStyleValues.padding12),
              child: HDWalletTab(),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(SailRowMenuButton));
    await tester.pumpAndSettle();
    for (final label in ['Use Wallet', 'Derive Addresses', 'Show Private Keys']) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
  }

  Future<void> showTypedSeedKeys(WidgetTester tester, double width) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 1400);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            false,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: const Scaffold(
            body: Padding(
              padding: EdgeInsets.symmetric(horizontal: SailStyleValues.padding12),
              child: HDWalletTab(),
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'a typed seed');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Derive Addresses'));
    await tester.pumpAndSettle();
  }

  bool cutShort(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(find.text(text)).didExceedMaxLines;

  for (final width in [1024.0, 1280.0]) {
    testWidgets('every column of a taproot key fits in a $width wide window', (tester) async {
      await showKeys(tester, width);

      final right = tester.getRect(find.byType(HDWalletTab)).right;
      for (final header in ['Path', 'Address', 'Used', 'Balance', 'Public Key', 'Private Key (WIF)']) {
        final cell = tester.getRect(find.text(header));
        expect(cell.right, lessThanOrEqualTo(right), reason: '$header ends past the window');
        expect(cutShort(tester, header), isFalse, reason: '$header is cut short');
      }
      expect(find.text(middleEllipsis(_publicKey, keep: 7)), findsOneWidget);
      expect(find.text(_wif), findsOneWidget);
    });
  }

  testWidgets('the address and the public key keep both ends, next to a 480 wide seed panel', (tester) async {
    await showKeys(tester, 1920);

    expect(tester.getSize(find.byType(SailSidePanel)).width, 480);
    expect(find.text(_taprootAddress), findsNothing);
    expect(find.text(_publicKey), findsNothing);
    for (final key in [_taprootAddress, _publicKey]) {
      final cut = middleEllipsis(key, keep: 7);
      expect(cut, startsWith(key.substring(0, 7)));
      expect(cut, endsWith(key.substring(key.length - 7)));
      expect(cutShort(tester, cut), isFalse);
    }
  });

  testWidgets('a copy of a cut address or public key gives the full value', (tester) async {
    await showKeys(tester, 1024);
    for (final key in [_taprootAddress, _publicKey]) {
      final cell = tester.widget<SailTableCell>(
        find.ancestor(
          of: find.text(middleEllipsis(key, keep: 7)),
          matching: find.byType(SailTableCell),
        ),
      );
      expect(cell.copyValue, key);
    }
  });

  testWidgets('the address, use and public key of a wallet key fit the card at 1280', (tester) async {
    await showKeys(tester, 1280);
    await tester.tap(find.text('Hide Private Keys'));
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byType(SailCard).last);
    expect(cutShort(tester, middleEllipsis(_taprootAddress, keep: 7)), isFalse);
    expect(tester.getRect(find.text(middleEllipsis(_publicKey, keep: 7))).right, lessThanOrEqualTo(card.right));
  });

  testWidgets('the address and the whole balance of a wallet key fit the card at 1024', (tester) async {
    await showKeys(tester, 1024);
    await tester.tap(find.text('Hide Private Keys'));
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byType(SailCard).last);
    final balance = GetIt.I.get<FormatterProvider>().formatSats(12345678);
    expect(cutShort(tester, middleEllipsis(_taprootAddress, keep: 7)), isFalse);
    expect(find.text('…/0/0'), findsOneWidget);
    expect(
      tester.getRect(find.text(balance)).right,
      lessThanOrEqualTo(card.right - SailStyleValues.padding16),
    );
  });

  for (final width in [1024.0, 1280.0]) {
    testWidgets(
      'a typed seed key fits the card in a $width wide window, and its private key waits for Show Private Keys',
      (tester) async {
        await showTypedSeedKeys(tester, width);

        final card = tester.getRect(find.byType(SailCard).last);
        expect(find.text('Private Key (WIF)'), findsNothing);
        for (final header in ['Path', 'Address', 'Public Key']) {
          expect(
            tester.getRect(find.text(header)).right,
            lessThanOrEqualTo(card.right),
            reason: '$header ends past the card',
          );
          expect(cutShort(tester, header), isFalse, reason: '$header is cut short');
        }
        for (final key in [_taprootAddress, _publicKey]) {
          expect(cutShort(tester, middleEllipsis(key, keep: 7)), isFalse, reason: '$key loses an end');
        }
      },
    );
  }

  testWidgets('the private key of a typed seed shows after Show Private Keys', (tester) async {
    await showTypedSeedKeys(tester, 1280);
    await tester.tap(find.text('Show Private Keys'));
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byType(SailCard).last);
    expect(tester.getRect(find.text('Private Key (WIF)')).right, lessThanOrEqualTo(card.right));
    expect(find.text(_wif), findsOneWidget);
  });
}
