import 'dart:io';

import 'package:bitwindow/pages/wallet/wallet_hd.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'modern_harness.dart';
import 'modern_tool_harness.dart';
import 'test_utils.dart';

const _phrase = 'fixture words of the wallet';
const _master = '5eb00bbddcf069084889a8ab9155568165f5c453ccb85e70811aaed6f6da5fc1';
const _xprv =
    'xprv9s21ZrQH143K3GJpoapnV8SFfukcVBSfeCficPSGfubmSFDxo1kuHnLisriDvSnRRuL2Qrg5ggqHKNVpxR86QEC8w35uxmGoggxtQTPvfUu';
const _xpub =
    'xpub661MyMwAqRbcFtXgS5sYJABqqG9YLmC4Q1Rdap9gSE8NqtwybGhePY2gZ29ESFjqJoCu1Rupje8YtGqsefD265TMg7usUDFdp6W1EGMcet8';

class _Wallet implements OrchestratorWalletRPC {
  final calls = <(String, String, int)>[];
  String? failure;

  @override
  Future<wmpb.ExploreSeedResponse> exploreSeed({
    String mnemonic = '',
    String passphrase = '',
    String walletId = '',
    required String basePath,
    required int startIndex,
    required int count,
  }) async {
    if (failure case final failure?) {
      throw Exception(failure);
    }
    calls.add((walletId, basePath, startIndex));
    final path = basePath.isEmpty ? "m/84'/0'/0'/0" : basePath;
    return wmpb.ExploreSeedResponse(
      mnemonic: walletId.isEmpty ? '' : _phrase,
      basePath: path,
      seedHex: _master,
      xprv: _xprv,
      xpub: _xpub,
      bip47PaymentCode: 'PM8TJTLJbPRGxSbc8EJi42Wrr6QbNSaSSVJ5Y3E4pbCYiTHUskHg13935Ubb7q8tx9GVbh2UuRnBc3WSyJHhUrw8KhprKnn9eDznYGieTzFcwQRya4GA',
      watchDescriptor: "wpkh([d34db33f/84'/0'/0']$_xpub/<0;1>/*)#g8l47ngv",
      walletTracksKeys: walletId.isNotEmpty,
      keys: [
        for (var i = startIndex; i < startIndex + count; i++)
          wmpb.ExploredKey(
            path: '$path/$i',
            address: 'bc1q7cyrfmck2ffu2ud3rn5l5a8yv6f0chkp0zpe$i',
            publicKey: '0330d54fd0dd420a6e5f8d3624f5f3482cae350f79d5f0753bf5beef9c2d91af$i',
            wif: 'wif-of-key-$i',
            useKnown: i != 2,
            used: i == 0,
            balanceSats: Int64(i == 0 ? 12345678 : 0),
          ),
      ],
    );
  }

  @override
  Future<String> generateMnemonic() async => 'twelve random words';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _Wallet wallet = _Wallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conf extends FakeConf {
  @override
  bool get usesMainnetParams => true;
}

void main() {
  late _Wallet rpc;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    final orchestrator = _Orchestrator();
    rpc = orchestrator.wallet;
    final wallet = testWalletData('w1', 'wallet1');
    GetIt.I
      ..unregister<BitcoinConfProvider>()
      ..unregister<WalletReaderProvider>()
      ..registerSingleton<BitcoinConfProvider>(_Conf())
      ..registerSingleton<OrchestratorRPC>(orchestrator)
      ..registerSingleton<WalletReaderProvider>(
        WalletReaderProvider(Directory.systemTemp)
          ..wallets = [wallet]
          ..activeWalletId = 'w1',
      );
  });

  Finder derive() => find.widgetWithText(ModernButton, 'Derive Addresses');

  Future<void> deriveWallet(WidgetTester tester) async {
    await tapTool(tester, find.text('Use Wallet'));
    await tapTool(tester, derive());
  }

  testWidgets('the wallet seed gives its addresses, and the secrets stay hidden until Show', (tester) async {
    await pumpTool(tester, const HDWalletTab());
    expect(find.text('Enter a mnemonic and derivation path to derive addresses'), findsOneWidget);
    expect(tester.widget<ModernButton>(derive()).onPressed, isNull);

    await deriveWallet(tester);
    expect(rpc.calls.last, ('w1', "m/84'/0'/0'/0", 0));
    expect(find.text("m/84'/0'/0'/0/0"), findsOneWidget);
    expect(tester.widget<TextField>(toolField('hd_mnemonic')).obscureText, isTrue);
    expect(find.text(_master), findsNothing);
    expect(find.text(_xprv), findsNothing);
    await modernShot('hd');

    await tapTool(tester, find.byKey(const ValueKey('hd_secrets')));
    expect(tester.widget<TextField>(toolField('hd_mnemonic')).obscureText, isFalse);
    expect(find.text(_master), findsOneWidget);
    expect(find.text(_xprv), findsOneWidget);

    await tapTool(tester, find.text('Use Wallet'));
    expect(tester.widget<TextField>(toolField('hd_mnemonic')).obscureText, isTrue);
  });

  testWidgets('a private key shows only after Show Private Keys', (tester) async {
    await pumpTool(tester, const HDWalletTab());
    await deriveWallet(tester);
    await tapTool(tester, find.byKey(const ValueKey("hd_m/84'/0'/0'/0/0")));

    expect(find.byKey(const ValueKey('hd_address_panel')), findsOneWidget);
    expect(find.text('Yes'), findsOneWidget);
    expect(find.textContaining('wif-of-key-0'), findsNothing);
    await modernShot('hd_address');

    await tapTool(tester, find.byKey(const ValueKey('hd_panel_private_keys')));
    expect(find.text('wif-of-key-0'), findsOneWidget);
    expect(find.textContaining('· wif-of-key-1'), findsWidgets);

    await tapTool(tester, find.byKey(const ValueKey('hd_private_keys')));
    expect(find.textContaining('wif-of-key-0'), findsNothing);

    await tapTool(tester, find.byKey(const ValueKey('modern_panel_close')));
    expect(find.byKey(const ValueKey('hd_seed_panel')), findsOneWidget);
  });

  testWidgets('Next asks for the next page, and a read error shows', (tester) async {
    await pumpTool(tester, const HDWalletTab());
    await deriveWallet(tester);
    await tapTool(tester, find.text('Next'));
    expect(rpc.calls.last.$3, 20);
    expect(find.text('Page 2 · 20 addresses'), findsOneWidget);
    await tapTool(tester, find.text('Prev'));
    expect(rpc.calls.last.$3, 0);

    rpc.failure = 'node is off';
    await tapTool(tester, derive());
    expect(find.textContaining('node is off'), findsOneWidget);
  });

  testWidgets('the menu copies and clears the seed', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await pumpTool(tester, const HDWalletTab());
    expect(find.byKey(const ValueKey('modern_panel_menu')), findsNothing);
    await tapTool(tester, find.text('Random'));
    await tapTool(tester, find.byKey(const ValueKey('modern_panel_menu')));
    await tapTool(tester, find.text('Copy'));
    expect(copied, ['twelve random words']);
    await tester.pump(const Duration(seconds: 61));
    await settleTool(tester);
    await tapTool(tester, find.byKey(const ValueKey('modern_panel_menu')));
    await tapTool(tester, find.text('Clear'));
    expect(tester.widget<TextField>(toolField('hd_mnemonic')).controller!.text, isEmpty);
  });

  for (final MapEntry(:key, value: (size, phone, dark)) in modernSizes.entries) {
    testWidgets('fits at $key', (tester) async {
      await pumpTool(tester, const HDWalletTab(), size: size, phone: phone, dark: dark);
      await deriveWallet(tester);
      await tapTool(tester, find.byKey(const ValueKey('hd_private_keys')));
      expect(tester.takeException(), isNull);
      await modernShot('hd_$key');
      await tapTool(tester, find.byKey(const ValueKey("hd_m/84'/0'/0'/0/0")));
      expect(tester.takeException(), isNull);
      await modernShot('hd_address_$key');
    });
  }
}
