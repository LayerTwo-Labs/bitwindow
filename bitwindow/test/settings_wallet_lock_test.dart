import 'package:bitwindow/pages/settings/settings_wallet.dart';
import 'package:connectrpc/connect.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  _WalletReader({required this.encrypted, this.lockError});

  @override
  bool encrypted;

  final Object? lockError;
  int lockCalls = 0;

  @override
  bool get walletStateKnown => true;

  @override
  String? activeWalletId = 'qa';

  @override
  List<WalletMetadata> get availableWallets => [
    WalletMetadata(
      id: 'qa',
      name: 'QA Wallet',
      gradient: WalletGradient.fromWalletId('qa'),
      createdAt: DateTime(2026),
      lastUsed: DateTime(2026),
    ),
  ];

  @override
  Future<void> lockWallet() async {
    lockCalls++;
    final error = lockError;
    if (error != null) {
      throw error;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _WalletReader reader;

  Future<void> pump(WidgetTester tester, _WalletReader r) async {
    await GetIt.I.reset();
    reader = r;
    GetIt.I.registerSingleton<WalletReaderProvider>(reader);
    await tester.pumpSailPage(const SettingsWallet());
  }

  tearDown(() async => GetIt.I.reset());

  testWidgets('an encrypted wallet has a Lock button that locks it', (tester) async {
    await pump(tester, _WalletReader(encrypted: true));

    expect(find.text('Lock wallet'), findsOneWidget);
    await tester.tap(find.widgetWithText(SailButton, 'Lock'));
    await tester.pumpAndSettle();

    expect(reader.lockCalls, 1);
  });

  testWidgets('a wallet with no password has no Lock button', (tester) async {
    await pump(tester, _WalletReader(encrypted: false));

    expect(find.text('Lock wallet'), findsNothing);
    expect(find.widgetWithText(SailButton, 'Lock'), findsNothing);
  });

  testWidgets('a failed lock shows the error', (tester) async {
    await pump(
      tester,
      _WalletReader(encrypted: true, lockError: ConnectException(Code.failedPrecondition, 'wallet is not encrypted')),
    );

    await tester.tap(find.widgetWithText(SailButton, 'Lock'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('Could not lock the wallet: wallet is not encrypted'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });
}
