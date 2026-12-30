import 'dart:async';

import 'package:bitwindow/pages/message_signer.dart';
import 'package:bitwindow/widgets/modern_message_signer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'modern_panel_host.dart';
import 'test_utils.dart';

const _address = 'bc1q7hrtdrmsx54zqmkl4hs8mpc4lqyw76v4k2';

class _Wallet extends MockWalletAPI {
  final signed = <(String, String, String)>[];
  final verified = <(String, String, String, String)>[];
  Completer<SignMessageResponse>? signing;
  bool valid = true;
  Object? error;

  @override
  Future<SignMessageResponse> signMessage(String walletId, String message, String address) async {
    signed.add((walletId, message, address));
    if (error case final error?) {
      throw error;
    }
    return signing?.future ?? SignMessageResponse(signature: 'H9x4Qk0=');
  }

  @override
  Future<bool> verifyMessage(
    String walletId,
    String message,
    String signature,
    String address, {
    String signerPublicKey = '',
  }) async {
    verified.add((walletId, message, signature, address));
    if (error case final error?) {
      throw error;
    }
    return valid;
  }
}

class _Bitwindow extends FakeBitwindow {
  @override
  final _Wallet wallet = _Wallet();
}

void main() {
  late _Wallet wallet;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    final bitwindow = _Bitwindow();
    wallet = bitwindow.wallet;
    GetIt.I
      ..unregister<BitwindowRPC>()
      ..registerSingleton<BitwindowRPC>(bitwindow);
  });

  String signature(WidgetTester tester) =>
      tester.widget<ModernField>(find.byKey(const ValueKey('sign_signature'))).controller.text;

  Future<void> sign(WidgetTester tester) async {
    await typeModern(tester, 'sign_address', _address);
    await typeModern(tester, 'sign_message', 'I own this address.');
    await tapModern(tester, modernButton('Sign Message'));
  }

  Future<void> verify(WidgetTester tester) async {
    await tapModern(tester, find.byKey(const ValueKey('pill_Verify')));
    await typeModern(tester, 'verify_address', _address);
    await typeModern(tester, 'verify_message', 'I own this address.');
    await typeModern(tester, 'verify_signature', 'H9x4Qk0=');
    await tapModern(tester, modernButton('Verify Message'));
  }

  for (final at in panelSizes.keys) {
    testWidgets('the panel signs, then verifies$at', (tester) async {
      await pumpModernPanel(tester, showMessageSigner, at: at);
      await sign(tester);
      expect(wallet.signed, [('w1', 'I own this address.', _address)]);
      expect(signature(tester), 'H9x4Qk0=');
      expect(find.text('Do not sign a message that is vague or random.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('message_sign$at');

      await verify(tester);
      expect(wallet.verified, [('w1', 'I own this address.', 'H9x4Qk0=', _address)]);
      expect(find.text('Message verified'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('message_verify$at');

      await tapModern(tester, find.byKey(const ValueKey('pill_Sign')));
      expect(signature(tester), 'H9x4Qk0=', reason: 'a tab change keeps the form');
    });
  }

  testWidgets('Copy copies the signature', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    await pumpModernPanel(tester, showMessageSigner);
    await sign(tester);
    await tapModern(tester, find.byWidgetPredicate((w) => w is ModernFieldButton && w.tooltip == 'Copy'));

    expect(copied, 'H9x4Qk0=');
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a changed message drops the signature, also one that is late', (tester) async {
    await pumpModernPanel(tester, showMessageSigner);
    await sign(tester);
    await typeModern(tester, 'sign_message', 'Another text');
    expect(signature(tester), isEmpty);

    wallet.signing = Completer();
    await tapModern(tester, modernButton('Sign Message'));
    await typeModern(tester, 'sign_message', 'A third text');
    wallet.signing!.complete(SignMessageResponse(signature: 'late'));
    await settleModern(tester);
    expect(signature(tester), isEmpty);
    expect(modernButtonOn(tester, 'Sign Message'), isTrue);
  });

  testWidgets('a failure shows its error and no result', (tester) async {
    wallet.error = WalletException('address is not in the wallet');
    await pumpModernPanel(tester, showMessageSigner);
    await sign(tester);
    expect(find.text('Address is not in the wallet'), findsOneWidget);
    await verify(tester);
    expect(find.text('Address is not in the wallet'), findsOneWidget);
    expect(find.text('Message verified'), findsNothing);
  });

  testWidgets('an invalid signature says so, until the text changes', (tester) async {
    wallet.valid = false;
    await pumpModernPanel(tester, showMessageSigner);
    await verify(tester);
    expect(find.text('Invalid signature'), findsOneWidget);
    await modernShot('message_invalid');

    await typeModern(tester, 'verify_message', 'Another text');
    expect(find.text('Invalid signature'), findsNothing);
  });

  testWidgets('the window shows the same forms on a page', (tester) async {
    await pumpModern(tester, const MessageSigner(), size: const Size(800, 700));
    await sign(tester);
    expect(signature(tester), 'H9x4Qk0=');
    expect(tester.takeException(), isNull);
    await modernShot('message_window');
  });
}
