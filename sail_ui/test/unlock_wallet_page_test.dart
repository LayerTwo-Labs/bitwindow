import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/router.gr.dart' show UnlockWalletRoute;
import 'package:sail_ui/pages/unlock_wallet_page.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

final _unlocked = wmpb.WatchWalletDataResponse(
  state: wmpb.WalletState.WALLET_STATE_UNLOCKED,
  encrypted: true,
  activeWalletId: 'core-1',
  wallets: [wmpb.WalletMetadata(id: 'core-1', name: 'Core', walletType: wmpb.WalletType.WALLET_TYPE_BITCOIN_CORE)],
);

final _locked = wmpb.WatchWalletDataResponse(
  state: wmpb.WalletState.WALLET_STATE_LOCKED,
  encrypted: true,
);

/// Unlocks for [password] the way the backend does: the stream reports the wallets, then the call returns.
class _FakeWalletReader extends WalletReaderProvider {
  _FakeWalletReader(this.password) : super(Directory.systemTemp) {
    applyWatchFrame(_locked);
  }

  final String password;
  int unlockCalls = 0;

  @override
  Future<bool> unlockWallet(String password) async {
    unlockCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (password != this.password) {
      return false;
    }
    applyWatchFrame(_unlocked);
    return true;
  }
}

Future<RootStackRouter> _pumpApp(WidgetTester tester) async {
  final router = RootStackRouter.build(
    routes: [
      NamedRouteDef(name: 'HomeRoute', initial: true, builder: (_, _) => const Text('home')),
      NamedRouteDef(name: 'WalletRoute', builder: (_, _) => const Text('wallet page')),
      NamedRouteDef(name: UnlockWalletRoute.name, builder: (_, _) => const UnlockWalletPage()),
    ],
  );
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router.config(),
      builder: (context, child) => SailTheme(
        data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
        child: child!,
      ),
    ),
  );
  await tester.pumpAndSettle();
  unawaited(router.pushPath('/wallet-route'));
  await tester.pumpAndSettle();
  unawaited(router.push(const UnlockWalletRoute()));
  await tester.pumpAndSettle();
  return router;
}

_FakeWalletReader _useReader() {
  final reader = _FakeWalletReader('hunter2');
  GetIt.I.registerSingleton<WalletReaderProvider>(reader);
  addTearDown(() => GetIt.I.unregister<WalletReaderProvider>());
  return reader;
}

List<String?> _stack(StackRouter router) => router.stack.map((r) => r.name).toList();

Future<void> _press(WidgetTester tester) async {
  final button = tester.widget<SailButton>(find.widgetWithText(SailButton, 'Decrypt Wallet').first);
  await tester.runAsync(() async => button.onPressed!());
  await tester.pump(const Duration(milliseconds: 100));
}

EditableText _field(WidgetTester tester) => tester.widget<EditableText>(find.byType(EditableText));

void main() {
  setUpAll(() {
    if (!GetIt.I.isRegistered<Logger>()) {
      GetIt.I.registerSingleton<Logger>(Logger(level: Level.warning));
    }
  });

  testWidgets('the page closes when another frontend unlocks the wallet', (tester) async {
    final reader = _useReader();
    final router = await _pumpApp(tester);
    expect(_stack(router), ['HomeRoute', 'WalletRoute', UnlockWalletRoute.name]);

    reader.applyWatchFrame(_unlocked);
    await tester.pumpAndSettle();

    expect(_stack(router), ['HomeRoute', 'WalletRoute']);
    expect(find.text('wallet page'), findsOneWidget);
  });

  testWidgets('a typed password and the button that both unlock close only the unlock page', (tester) async {
    final reader = _useReader();
    final router = await _pumpApp(tester);

    await tester.enterText(find.byType(TextField), 'hunter2');
    await _press(tester);
    await tester.pumpAndSettle();

    expect(reader.unlockCalls, 2, reason: 'the key press and the button each try the password');
    expect(_stack(router), ['HomeRoute', 'WalletRoute']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('after a wrong password and Enter the field keeps the focus for the next try', (tester) async {
    _useReader();
    await _pumpApp(tester);

    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    expect(find.text('Incorrect password. Please try again.'), findsOneWidget);
    expect(_field(tester).controller.text, isEmpty);
    expect(_field(tester).focusNode.hasFocus, isTrue);
  });
}
