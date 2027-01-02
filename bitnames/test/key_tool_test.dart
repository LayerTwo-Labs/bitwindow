import 'package:bitnames/widgets/key_tool.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import '../../sail_ui/test/modern_harness.dart';
import 'test_utils.dart';

const _hash = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
const _words12 = 'risk scheme quiz bulk brother vivid agree chimney tattoo uniform mass elbow';
const _words24 =
    'risk scheme quiz bulk brother vivid agree chimney tattoo uniform mass electric '
    'ability radio mixture seed kind toss aerobic yard busy abandon find prepare';
const _key24 = 'bn-cpk1rqesksyppdnufklg6kuefyqmlx0nuy829wmzww9yaczxcwjrl9dq4u47nh';
const _address24 = '3THo17HAqkQy7BMqVbh9BUmfK6WR';

class _Wallet implements OrchestratorWalletRPC {
  final calls = <(String?, int)>[];
  Object? failure;

  @override
  Future<wmpb.PreviewWalletFromEntropyResponse> previewWalletFromEntropy({
    List<int>? entropy,
    String? sourceText,
    int wordCount = 12,
    String? passphrase,
    List<int>? extraEntropy,
  }) async {
    calls.add((entropy == null ? null : hexEncode(entropy), wordCount));
    if (failure case final failure?) {
      throw failure;
    }
    final mnemonic = wordCount == 24 ? _words24 : _words12;
    return wmpb.PreviewWalletFromEntropyResponse(mnemonic: mnemonic, seedHex: hexEncode(bip39Seed(mnemonic)));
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

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(EditableText).first, text);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
  }

  test('a short or repetitive text is easy to guess', () {
    const random = 'q8w!hf0s;ldkfj2093rjfm,xcvn bq23r9-0ipsdofj;lk23nr.,sdf09u12p3ok';
    expect(random.length, keyToolMinChars);
    expect(looksGuessable(random), isFalse);
    expect(looksGuessable(random.substring(1)), isTrue);
    expect(looksGuessable('ab' * 100), isTrue);
  });

  testWidgets('a text gives its hash, seed words, public key and address', (tester) async {
    await tester.pumpSailPage(const SingleChildScrollView(child: KeyTool(slot: 3)), style: SailThemeStyle.classic);
    await type(tester, 'abc');

    expect(wallet.calls, [(_hash, 24)]);
    for (final value in [_hash, _words24, _key24, _address24]) {
      expect(find.text(value), findsOneWidget);
    }
    expect(find.textContaining('too easy to guess'), findsOneWidget);

    await tester.tap(find.text('12 words'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(wallet.calls.last, (_hash.substring(0, 32), 12));
    expect(find.text(_words12), findsOneWidget);
    expect(find.text(_words24), findsNothing);
  });

  testWidgets('hex digits are hashed like any other text', (tester) async {
    await tester.pumpSailPage(const SingleChildScrollView(child: KeyTool(slot: 3)), style: SailThemeStyle.classic);
    await type(tester, '00' * 32);
    expect(wallet.calls.single.$1, isNot('00' * 32));
  });

  testWidgets('a new text hides the old keys at once, and Clear removes them', (tester) async {
    await tester.pumpSailPage(const SingleChildScrollView(child: KeyTool(slot: 3)), style: SailThemeStyle.classic);
    await type(tester, 'abc');
    await tester.enterText(find.byType(EditableText).first, 'abcd');
    await tester.pump();
    expect(find.text(_words24), findsNothing);
    await tester.tap(find.text('Clear'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(wallet.calls, hasLength(1));
    expect(find.text('0 characters'), findsOneWidget);
  });

  testWidgets('a failure shows, with no keys', (tester) async {
    wallet.failure = Exception('no daemon');
    await tester.pumpSailPage(const SingleChildScrollView(child: KeyTool(slot: 3)), style: SailThemeStyle.classic);
    await type(tester, 'abc');
    expect(find.textContaining('no daemon'), findsOneWidget);
    expect(find.text(_hash), findsNothing);
  });

  testWidgets('randomness from the computer makes the text hard to guess', (tester) async {
    await tester.pumpSailPage(const SingleChildScrollView(child: KeyTool(slot: 3)), style: SailThemeStyle.classic);
    await tester.tap(find.text('Add Randomness From This Computer'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('64 characters'), findsOneWidget);
    expect(find.textContaining('too easy to guess'), findsNothing);
  });

  for (final MapEntry(:key, value: (:size, :phone, :dark)) in modernWindows.entries) {
    testWidgets('fits the Modern look at $key', (tester) async {
      await loadModernFonts();
      await pumpModern(tester, const KeyTool(slot: 3), size: size, phone: phone, dark: dark);
      await type(tester, 'abc');
      await modernShot('key_tool_$key');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('copy_Address')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text(_address24), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('key_tool_${key}_keys');
    });
  }
}
