import 'package:bitnames/widgets/restore_wallet.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import '../../sail_ui/test/modern_harness.dart';
import 'test_utils.dart';

// The words, public key and address that the Key Tool shows for the text "abc".
const _words24 =
    'risk scheme quiz bulk brother vivid agree chimney tattoo uniform mass electric '
    'ability radio mixture seed kind toss aerobic yard busy abandon find prepare';
const _words12 = 'risk scheme quiz bulk brother vivid agree chimney tattoo uniform mass elbow';
const _key24 = 'bn-cpk1rqesksyppdnufklg6kuefyqmlx0nuy829wmzww9yaczxcwjrl9dq4u47nh';
const _address24 = '3THo17HAqkQy7BMqVbh9BUmfK6WR';

class _Wallet implements OrchestratorWalletRPC {
  final calls = <String>[];
  bool restored = false;
  Object? failure;

  @override
  Future<wmpb.GetSidechainWalletResponse> getSidechainWallet(int slot) async =>
      wmpb.GetSidechainWalletResponse(walletName: 'My Wallet', restored: restored);

  @override
  Future<wmpb.MnemonicKind> validateMnemonic(String mnemonic) async => [_words12, _words24].contains(mnemonic)
      ? wmpb.MnemonicKind.MNEMONIC_KIND_BIP39
      : wmpb.MnemonicKind.MNEMONIC_KIND_INVALID;

  @override
  Future<wmpb.ExploreSeedResponse> exploreSeed({
    String mnemonic = '',
    String passphrase = '',
    String walletId = '',
    required String basePath,
    required int startIndex,
    required int count,
  }) async => wmpb.ExploreSeedResponse(seedHex: hexEncode(bip39Seed(mnemonic)));

  @override
  Future<void> restoreSidechainWallet(int slot, String mnemonic) async {
    calls.add('$slot $mnemonic');
    if (failure case final failure?) {
      throw failure;
    }
    restored = true;
  }

  @override
  Future<void> resetSidechainWallet(int slot) async {
    calls.add('reset $slot');
    restored = false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final _Wallet wallet = _Wallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Wallet wallet;

  setUp(() {
    final orchestrator = _Orchestrator();
    wallet = orchestrator.wallet;
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
  });
  tearDown(GetIt.I.reset);

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpSailPage(
      const SingleChildScrollView(child: RestoreWallet(slot: 3)),
      style: SailThemeStyle.classic,
    );
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(EditableText).first, text);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(ValueKey(key)));
    await tester.tap(find.byKey(ValueKey(key)));
    // The button spins while its dialog is open, so nothing settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('words from the Key Tool show its key and address, and restore only after a yes', (tester) async {
    await pump(tester);
    expect(find.textContaining('from "My Wallet"'), findsOneWidget);
    await type(tester, '  ${_words24.toUpperCase().replaceAll(' ', '\n')} ');
    expect(find.text(_key24), findsOneWidget);
    expect(find.text(_address24), findsOneWidget);

    await tap(tester, 'restore_wallet');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(SailAlertCard), findsNothing);
    expect(wallet.calls, isEmpty);

    await tap(tester, 'restore_wallet');
    await tester.tap(find.descendant(of: find.byType(SailAlertCard), matching: find.byType(SailDialogActionButton)));
    await tester.pumpAndSettle();
    expect(wallet.calls, ['3 $_words24']);
    expect(find.textContaining('uses a restored wallet now'), findsOneWidget);
    expect(find.text(_key24), findsNothing);
    expect(tester.widget<EditableText>(find.byType(EditableText).first).controller.text, isEmpty);
  });

  testWidgets('12 words work, and a wrong or missing word restores nothing', (tester) async {
    await pump(tester);
    bool enabled() => tester.widget<SailButton>(find.byKey(const ValueKey('restore_wallet'))).onPressed != null;
    await type(tester, _words12);
    expect(enabled(), isTrue);
    await type(tester, _words12.replaceFirst('risk', 'rice'));
    expect(enabled(), isFalse);
    expect(find.textContaining('not valid seed words'), findsOneWidget);
    await type(tester, 'risk scheme quiz');
    expect(enabled(), isFalse);
    expect(find.text('3 words typed. BitNames needs 12 or 24.'), findsOneWidget);
    expect(find.textContaining('not valid seed words'), findsNothing);
  });

  testWidgets('a failure keeps the words', (tester) async {
    wallet.failure = Exception('the disk is full');
    await pump(tester);
    await type(tester, _words12);
    await tap(tester, 'restore_wallet');
    await tester.tap(find.descendant(of: find.byType(SailAlertCard), matching: find.byType(SailDialogActionButton)));
    await tester.pumpAndSettle();
    expect(find.textContaining('the disk is full'), findsOneWidget);
    expect(tester.widget<EditableText>(find.byType(EditableText).first).controller.text, _words12);
  });

  testWidgets('goes back to the wallet of BitWindow', (tester) async {
    wallet.restored = true;
    await pump(tester);
    await tap(tester, 'reset_wallet');
    await tester.tap(find.descendant(of: find.byType(SailAlertCard), matching: find.byType(SailDialogActionButton)));
    await tester.pumpAndSettle();
    expect(wallet.calls, ['reset 3']);
    expect(find.byKey(const ValueKey('reset_wallet')), findsNothing);
  });

  for (final MapEntry(:key, value: (:size, :phone, :dark)) in modernWindows.entries) {
    testWidgets('fits the Modern look at $key', (tester) async {
      await loadModernFonts();
      wallet.restored = true;
      await pumpModern(tester, const RestoreWallet(slot: 3), size: size, phone: phone, dark: dark);
      await tester.pumpAndSettle();
      await type(tester, _words24);
      expect(find.text(_address24), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('restore_wallet_$key');
    });
  }
}
