import 'dart:async';
import 'dart:io';

import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/widgets/draft_panel.dart';
import 'package:bitwindow/widgets/grouped_address.dart';
import 'package:bitwindow/widgets/tx_flow_diagram.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as walletpb;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

class _FakeWalletRPC implements OrchestratorWalletRPC {
  String warningMessage = '';
  int locktime = 0;
  bool paysOwnAddress = false;
  String paymentAddress = 'tb1qpayment';
  String changeAddress = 'tb1qchange';

  /// The decode reports both inputs signed once a PSBT holds this mark.
  String signedMark = 'cHNidP8B';
  wmpb.MultisigPsbtStatusResponse status = wmpb.MultisigPsbtStatusResponse(
    threshold: 2,
    signatures: 1,
    finalizable: false,
    cosignerSigned: [true, false, false],
  );

  @override
  Future<wmpb.MultisigPsbtStatusResponse> multisigPsbtStatus({
    required String walletId,
    required String psbtBase64,
  }) async {
    return status;
  }

  @override
  Future<DecodedTransaction> decodeTransaction({
    required String input,
    String walletId = '',
    String blockHash = '',
    bool checkOwnership = false,
  }) async {
    return DecodedTransaction(
      form: wmpb.DecodedForm.DECODED_FORM_PSBT,
      isPsbt: true,
      signedInputs: input.contains(signedMark) ? 2 : 1,
      hasFee: true,
      hasTotalInput: true,
      changeOutputIndexes: {1},
      details: walletpb.GetTransactionDetailsResponse(
        warningMessage: warningMessage,
        locktime: locktime,
        inputs: [
          walletpb.TransactionInput(index: 0, prevTxid: 'aa' * 32, prevVout: 0, valueSats: Int64(30000000)),
          walletpb.TransactionInput(index: 1, prevTxid: 'bb' * 32, prevVout: 1, valueSats: Int64(10000000)),
        ],
        outputs: [
          walletpb.TransactionOutput(index: 0, valueSats: Int64(20000000), address: paymentAddress),
          walletpb.TransactionOutput(index: 1, valueSats: Int64(19997800), address: changeAddress),
        ],
        totalInputSats: Int64(40000000),
        totalOutputSats: Int64(39997800),
        feeSats: Int64(2200),
      ),
    );
  }

  @override
  Future<String> finalizePsbt({required String psbtBase64}) async => 'rawhex';

  @override
  Future<String> signPsbtWithDevice({required wmpb.HardwareDeviceSelector device, required String psbtBase64}) async =>
      '$psbtBase64+signed';

  @override
  Future<String> combinePsbt({required List<String> psbtsBase64}) async => psbtsBase64.last;

  @override
  Future<String> broadcastTransaction({required String walletId, required String txHex}) async {
    await holdBroadcast?.future;
    return 'cc' * 32;
  }

  /// Holds a broadcast until the test completes it.
  Completer<void>? holdBroadcast;

  @override
  Future<wmpb.ListReceiveAddressesResponse> listReceiveAddresses(String walletId) async {
    return wmpb.ListReceiveAddressesResponse(
      addresses: [
        wmpb.ReceiveAddress(address: changeAddress, isChange: true),
        if (paysOwnAddress) wmpb.ReceiveAddress(address: paymentAddress),
      ],
    );
  }

  @override
  Future<wmpb.ListTransactionsResponse> listTransactions({required String walletId, int count = 100}) async {
    return wmpb.ListTransactionsResponse();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  @override
  final _FakeWalletRPC wallet = _FakeWalletRPC();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConf implements BitcoinConfProvider {
  @override
  BitcoinNetwork get network => BitcoinNetwork.BITCOIN_NETWORK_ECASH;

  @override
  String get ecashExplorerHost => 'explorer.example';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNotifications implements NotificationProvider {
  final titles = <String>[];

  @override
  void add({
    required String title,
    required String content,
    required DialogType dialogType,
    List<NotificationLink> links = const [],
    Future<void> Function()? onPressed,
    NotificationStyle style = NotificationStyle.toast,
    String action = '',
    Map<String, String> data = const {},
    String? id,
  }) => titles.add(title);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestWalletReader extends WalletReaderProvider {
  _TestWalletReader() : super(Directory.systemTemp);

  void setMultisigWallet() {
    final multisig = wmpb.MultisigInfo(
      m: 2,
      n: 3,
      scriptType: 'wsh',
      cosigners: [
        wmpb.MultisigCosignerInfo(xpub: 'xpub1', fingerprint: 'c3a91c21', held: true),
        wmpb.MultisigCosignerInfo(xpub: 'xpub2', fingerprint: '7f3a91c2', hardwareDeviceType: 'trezor'),
        wmpb.MultisigCosignerInfo(xpub: 'xpub3', fingerprint: '9e2b11aa'),
      ],
    );
    wallets = [
      WalletData(
        version: 1,
        master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
        l1: L1Wallet(mnemonic: ''),
        sidechains: [],
        id: 'wallet-1',
        name: 'Cold storage',
        gradient: WalletGradient.fromWalletId('wallet-1'),
        createdAt: DateTime(2026, 8, 1),
        walletType: BinaryType.BINARY_TYPE_BITCOIND,
        multisig: multisig,
      ),
    ];
    activeWalletId = 'wallet-1';
    notifyListeners();
  }

  void setOneKeyWallet({String hardwareDeviceType = ''}) {
    wallets = [
      WalletData(
        version: 1,
        master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
        l1: L1Wallet(mnemonic: ''),
        sidechains: [],
        id: 'wallet-1',
        name: 'Spending',
        gradient: WalletGradient.fromWalletId('wallet-1'),
        createdAt: DateTime(2026, 8, 1),
        walletType: BinaryType.BINARY_TYPE_BITCOIND,
        hardwareDeviceType: hardwareDeviceType,
      ),
    ];
    activeWalletId = 'wallet-1';
    notifyListeners();
  }
}

class _Drafts extends PsbtDraftProvider {
  String? labelFailure;
  int labelSaves = 0;

  @override
  Future<void> saveLabel(String id, String label) async {
    labelSaves++;
    if (labelFailure case final failure?) {
      throw Exception(failure);
    }
    await super.saveLabel(id, label);
  }
}

void main() {
  late _FakeOrchestrator orchestrator;
  late _Drafts draftProvider;

  Future<String> setUpPanelDeps({bool oneKey = false, String hardwareDeviceType = ''}) async {
    await GetIt.I.reset();
    await registerTestDependencies();

    orchestrator = _FakeOrchestrator();
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);

    final walletReader = _TestWalletReader();
    GetIt.I.registerSingleton<WalletReaderProvider>(walletReader);
    if (oneKey) {
      walletReader.setOneKeyWallet(hardwareDeviceType: hardwareDeviceType);
    } else {
      walletReader.setMultisigWallet();
    }

    GetIt.I.registerSingleton<AddressBookProvider>(AddressBookProvider());
    GetIt.I.registerSingleton<TransactionProvider>(TransactionProvider());

    draftProvider = _Drafts();
    GetIt.I.registerSingleton<PsbtDraftProvider>(draftProvider);
    await draftProvider.fetch();
    final draft = await draftProvider.create('cHNidP8B', walletId: 'wallet-1');
    return draft.id;
  }

  SailButton broadcastButton(WidgetTester tester) {
    return tester.widget<SailButton>(
      find.byWidgetPredicate((w) => w is SailButton && w.label == 'Broadcast'),
    );
  }

  const warning = 'This transaction spends a coin of another network.';
  final messages = {'backend text': warning, 'no warning': '', 'long warning': List.filled(4, warning).join(' ')};
  for (final message in messages.entries) {
    testWidgets('the signature panel shows the RPC warning: ${message.key}', (tester) async {
      final draftId = await setUpPanelDeps();
      orchestrator.wallet.warningMessage = message.value;

      await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
      await tester.pumpAndSettle();

      final alerts = tester.widgetList<SailAlert>(find.byType(SailAlert));
      if (message.value.isEmpty) {
        expect(alerts.where((alert) => alert.variant == SailAlertVariant.warning), isEmpty);
      } else {
        final alert = alerts.singleWhere((alert) => alert.variant == SailAlertVariant.warning);
        expect(alert.description, message.value);
        expect(find.text(message.value), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  Future<void> openPanelMenu(WidgetTester tester) async {
    await tester.tap(find.descendant(of: find.byType(SailSidePanel), matching: find.byType(SailRowMenuButton)));
    await tester.pumpAndSettle();
  }

  testWidgets('the flow diagram stays hidden until the user asks in "…"', (tester) async {
    final draftId = await setUpPanelDeps();

    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
    await tester.pumpAndSettle();

    expect(find.byType(TxFlowDiagram), findsNothing);
    await openPanelMenu(tester);
    await tester.tap(find.text('Show Diagram'));
    await tester.pumpAndSettle();

    expect(find.byType(TxFlowDiagram), findsOneWidget);
    await openPanelMenu(tester);
    expect(find.text('Hide Diagram'), findsOneWidget);
  });

  testWidgets('the Flow card shows each amount in the selected unit', (tester) async {
    final draftId = await setUpPanelDeps();
    await GetIt.I.get<SettingsProvider>().updateBitcoinUnit(BitcoinUnit.sats);

    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
    await tester.pumpAndSettle();

    expect(find.textContaining('Spends · 2 coins · ${formatSatoshis(40000000)}'), findsOneWidget);
    for (final sats in [30000000, 10000000, 19997800, 2200]) {
      expect(find.text(formatSatoshis(sats)), findsWidgets);
    }
    expect(find.text(formatBitcoin(satoshiToBTC(30000000))), findsNothing);
  });

  testWidgets('the keys table renders one row per cosigner', (tester) async {
    final draftId = await setUpPanelDeps();

    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
    await tester.pumpAndSettle();

    expect(find.text('Key 1'), findsOneWidget);
    expect(find.text('Key 2'), findsOneWidget);
    expect(find.text('Key 3'), findsOneWidget);
    expect(find.text('This computer'), findsOneWidget);
    expect(find.text('Trezor'), findsOneWidget);
    expect(find.text('Somewhere else'), findsOneWidget);

    // The PSBT derivation records mark output 1 as change.
    expect(find.textContaining('change · back to'), findsOneWidget);
    expect(find.text('payment'), findsOneWidget);
  });

  testWidgets('a payment to a receive address stays in the draft summary', (tester) async {
    final draftId = await setUpPanelDeps(oneKey: true);
    orchestrator.wallet.paysOwnAddress = true;

    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
    await tester.pumpAndSettle();

    expect(find.text('payment'), findsOneWidget);
    expect(find.textContaining('change · back to'), findsOneWidget);
    final summary = find.byType(DraftSummaryCard);
    expect(find.descendant(of: summary, matching: find.text('1')), findsOneWidget);
    expect(find.descendant(of: summary, matching: find.text('0.2000,0000 BTC')), findsOneWidget);
  });

  testWidgets('only an eligible cosigner offers Sign in its row "…"', (tester) async {
    final draftId = await setUpPanelDeps();

    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
    await tester.pumpAndSettle();

    // Cosigner 1 signed, cosigner 2 is a device that has not signed, and
    // cosigner 3 is watch-only. Only cosigner 2 may sign.
    expect(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Sign'), findsNothing);
    expect(find.text('Awaiting Signature'), findsNWidgets(2));

    for (final key in [0, 2]) {
      await tester.tap(find.byKey(Key('key_menu_$key')));
      await tester.pumpAndSettle();
      expect(find.text('Sign'), findsNothing, reason: 'key $key');
    }
    await tester.tap(find.byKey(const Key('key_menu_1')));
    await tester.pumpAndSettle();
    expect(find.text('Sign'), findsOneWidget);
  });

  testWidgets('the panel asks for a signature until finalizable, then broadcasts', (tester) async {
    final draftId = await setUpPanelDeps();

    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
    await tester.pumpAndSettle();

    final primary = find.descendant(of: find.byType(SailSidePanel), matching: find.byType(SailButton));
    expect(primary, findsOneWidget);
    expect(tester.widget<SailButton>(primary).label, 'Import a Signature');

    orchestrator.wallet.status = wmpb.MultisigPsbtStatusResponse(
      threshold: 2,
      signatures: 2,
      finalizable: true,
      cosignerSigned: [true, true, false],
    );
    await draftProvider.fetch();
    await tester.pumpAndSettle();

    expect(primary, findsOneWidget);
    expect(broadcastButton(tester).disabled, isFalse);
    expect(find.text('2 of 2 collected'), findsNWidgets(2));
    await openPanelMenu(tester);
    expect(find.text('Import a Signature'), findsOneWidget);
    expect(find.text('Copy PSBT'), findsOneWidget);
    expect(find.text('Discard'), findsOneWidget);
  });

  testWidgets('a broadcast saves the name that the field still holds', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    final draftId = await setUpPanelDeps();
    GetIt.I.registerSingleton<ForkProvider>(ForkProvider());
    GetIt.I.registerSingleton<BitcoinConfProvider>(_FakeConf());
    GetIt.I.registerSingleton<NotificationProvider>(_FakeNotifications());
    orchestrator.wallet.status = wmpb.MultisigPsbtStatusResponse(
      threshold: 2,
      signatures: 2,
      finalizable: true,
      cosignerSigned: [true, true, false],
    );
    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId, close: () async {}));
    await draftProvider.fetch();
    await tester.pumpAndSettle();
    final name = find.byKey(const ValueKey('draft_name'));
    await tester.enterText(find.descendant(of: name, matching: find.byType(EditableText)), 'Tax');
    final broadcast = find.byWidgetPredicate((w) => w is ModernButton && w.label == 'Broadcast');
    tester.widget<ModernButton>(broadcast).onPressed!().ignore();
    await tester.pumpAndSettle();
    expect(draftProvider.drafts.single.label, 'Tax');
    expect(draftProvider.drafts.single.txid, 'cc' * 32);
  });

  testWidgets('Enter in the name field saves the name one time', (tester) async {
    final draftId = await setUpPanelDeps();
    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId, close: () async {}));
    await tester.pumpAndSettle();
    final field = find.descendant(of: find.byKey(const ValueKey('draft_name')), matching: find.byType(EditableText));
    await tester.enterText(field, 'Tax');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(draftProvider.labelSaves, 1);
    expect(draftProvider.drafts.single.label, 'Tax');
  });

  testWidgets('the name field takes a name that lands late, and keeps an edit', (tester) async {
    final draftId = await setUpPanelDeps();
    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId, close: () async {}));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byKey(const ValueKey('draft_name')),
      matching: find.byType(EditableText),
    );
    String shown() => tester.widget<EditableText>(field).controller.text;
    await draftProvider.rename(draftId, 'B');
    await tester.pumpAndSettle();
    expect(shown(), 'B');
    await tester.enterText(field, 'Mine');
    await draftProvider.rename(draftId, 'C');
    await tester.pumpAndSettle();
    expect(shown(), 'Mine');
  });

  testWidgets('a broadcast that fails after the panel closed says so in a notification', (tester) async {
    final draftId = await setUpPanelDeps();
    final notifications = _FakeNotifications();
    GetIt.I.registerSingleton<ForkProvider>(ForkProvider());
    GetIt.I.registerSingleton<BitcoinConfProvider>(_FakeConf());
    GetIt.I.registerSingleton<NotificationProvider>(notifications);
    orchestrator.wallet
      ..holdBroadcast = Completer<void>()
      ..status = wmpb.MultisigPsbtStatusResponse(threshold: 2, signatures: 2, finalizable: true);
    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId, close: () async {}));
    await draftProvider.fetch();
    await tester.pumpAndSettle();
    final broadcast = find.byWidgetPredicate((w) => w is ModernButton && w.label == 'Broadcast');
    tester.widget<ModernButton>(broadcast).onPressed!().ignore();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    orchestrator.wallet.holdBroadcast!.completeError('offline');
    await tester.pump();
    expect(notifications.titles, ['Could not broadcast the transaction']);
  });

  testWidgets('Back on a phone saves the name that the field still holds', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    final draftId = await setUpPanelDeps();
    await tester.pumpSailPage(
      ModernPanelStack(
        home: (context) => ModernButton(
          'Open',
          onPressed: () async => ModernPanelStack.of(context).push(
            (context) => DraftPanel(walletId: 'wallet-1', draftId: draftId, close: () async {}),
          ),
        ),
      ),
      style: SailThemeStyle.bitwindowV2,
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('draft_name')), matching: find.byType(EditableText)),
      'Tax',
    );
    await tester.tap(find.byKey(const ValueKey('modern_panel_back')));
    await tester.pumpAndSettle();
    expect(draftProvider.drafts.single.label, 'Tax');
  });

  testWidgets('a name that did not save after Back says so in a notification', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    final draftId = await setUpPanelDeps();
    final notifications = _FakeNotifications();
    GetIt.I.registerSingleton<NotificationProvider>(notifications);
    draftProvider.labelFailure = 'disk full';
    await tester.pumpSailPage(
      ModernPanelStack(
        home: (_) => const SizedBox(),
        first: (_) => DraftPanel(walletId: 'wallet-1', draftId: draftId, close: () async {}),
      ),
      style: SailThemeStyle.bitwindowV2,
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('draft_name')), matching: find.byType(EditableText)),
      'Tax',
    );
    await tester.tap(find.byKey(const ValueKey('modern_panel_back')));
    await tester.pumpAndSettle();
    expect(notifications.titles, ['Could not save the name']);
  });

  testWidgets('Modern imports a signature in a panel over the saved transaction', (tester) async {
    final draftId = await setUpPanelDeps();
    await tester.pumpSailPage(
      ModernPanelStack(
        home: (context) => DraftPanel(walletId: 'wallet-1', draftId: draftId, close: () async {}),
      ),
      style: SailThemeStyle.bitwindowV2,
    );
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('import_signature_panel'));
    final before = draftProvider.drafts.single.psbtBase64;
    Future<void> open() async {
      await tester.tap(find.byWidgetPredicate((w) => w is ModernButton && w.label == 'Import a Signature'));
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(find.text('Paste the base64 PSBT a cosigner signed elsewhere'), findsOneWidget);
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('import_signature_text')), matching: find.byType(EditableText)),
        ' cHNidP8Bsigned ',
      );
    }

    await open();
    await tester.tap(find.byKey(const ValueKey('modern_panel_back')).hitTestable());
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(draftProvider.drafts.single.psbtBase64, before);

    await open();
    await tester.tap(find.byWidgetPredicate((w) => w is ModernButton && w.label == 'Import'));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(draftProvider.drafts.single.psbtBase64, 'cHNidP8Bsigned');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a broadcast in Classic keeps the name that the tab gave', (tester) async {
    final draftId = await setUpPanelDeps();
    GetIt.I.registerSingleton<ForkProvider>(ForkProvider());
    GetIt.I.registerSingleton<BitcoinConfProvider>(_FakeConf());
    GetIt.I.registerSingleton<NotificationProvider>(_FakeNotifications());
    orchestrator.wallet.status = wmpb.MultisigPsbtStatusResponse(threshold: 2, signatures: 2, finalizable: true);
    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
    await draftProvider.rename(draftId, 'Tax');
    await draftProvider.fetch();
    await tester.pumpAndSettle();
    broadcastButton(tester).onPressed!().ignore();
    await tester.pumpAndSettle();
    expect(draftProvider.drafts.single.txid, 'cc' * 32);
    expect(draftProvider.drafts.single.label, 'Tax');
  });

  final locktimes = {
    'the fork locktime protects the broadcast': (fork: 499999998, locktime: 499999998, unprotected: false),
    'another eCash locktime leaves the broadcast unprotected': (
      fork: 499999998,
      locktime: 499999999,
      unprotected: true,
    ),
    'an unknown fork locktime protects nothing': (fork: 0, locktime: 0, unprotected: true),
  };
  for (final entry in locktimes.entries) {
    testWidgets('a broadcast on a ${entry.value.fork} fork: ${entry.key}', (tester) async {
      final draftId = await setUpPanelDeps();
      final fork = ForkProvider()
        ..replayLockTime = entry.value.fork
        ..claims = [
          WalletClaim(
            walletId: 'wallet-1',
            walletName: 'Cold storage',
            claimableSats: 30000000,
            utxos: [walletpb.UnspentOutput(output: '${'aa' * 32}:0', valueSats: Int64(30000000))],
          ),
        ];
      GetIt.I.registerSingleton<ForkProvider>(fork);
      GetIt.I.registerSingleton<BitcoinConfProvider>(_FakeConf());
      GetIt.I.registerSingleton<NotificationProvider>(_FakeNotifications());
      orchestrator.wallet.locktime = entry.value.locktime;
      orchestrator.wallet.status = wmpb.MultisigPsbtStatusResponse(
        threshold: 2,
        signatures: 2,
        finalizable: true,
        cosignerSigned: [true, true, false],
      );
      await draftProvider.fetch();

      await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
      await tester.pumpAndSettle();
      final broadcast = find.byWidgetPredicate((w) => w is SailButton && w.label == 'Broadcast');
      await tester.ensureVisible(broadcast);
      await tester.pumpAndSettle();
      expect(broadcastButton(tester).disabled, isFalse);
      await tester.tap(broadcast);
      await tester.pumpAndSettle();

      expect(fork.replayedTxids.contains('cc' * 32), entry.value.unprotected);
    });
  }

  group('a one-key wallet', () {
    Finder button(String label) => find.byWidgetPredicate((w) => w is SailButton && w.label == label);

    Future<String> pumpOneKeyPanel(
      WidgetTester tester, {
      String hardwareDeviceType = '',
      void Function(_FakeWalletRPC wallet)? setUp,
    }) async {
      final draftId = await setUpPanelDeps(oneKey: true, hardwareDeviceType: hardwareDeviceType);
      setUp?.call(orchestrator.wallet);
      if (hardwareDeviceType.isNotEmpty) {
        orchestrator.wallet.signedMark = '+signed';
      }
      GetIt.I.registerSingleton<ForkProvider>(ForkProvider());
      GetIt.I.registerSingleton<BitcoinConfProvider>(_FakeConf());
      GetIt.I.registerSingleton<NotificationProvider>(_FakeNotifications());
      await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
      await tester.pumpAndSettle();
      return draftId;
    }

    testWidgets('shows no keys table, and locks the coins until the broadcast', (tester) async {
      await pumpOneKeyPanel(tester);

      expect(find.text('Key 1'), findsNothing);
      expect(find.textContaining('of 3 keys'), findsNothing);
      expect(find.textContaining('· locked'), findsOneWidget);
      expect(find.text('Summary'), findsOneWidget);
      expect(find.byType(GroupedAddress), findsOneWidget);
      expect(find.descendant(of: find.byType(SailSidePanel), matching: find.byType(SailButton)), findsOneWidget);
      expect(tester.widget<SailButton>(button('Broadcast')).disabled, isFalse);
      await openPanelMenu(tester);
      expect(find.text('Copy PSBT'), findsOneWidget);
      expect(find.text('Show Diagram'), findsOneWidget);
      expect(find.text('Discard'), findsOneWidget);
      expect(find.text('Import a Signature'), findsNothing);
    });

    testWidgets('the payment and the change show the address form of the Send fields', (tester) async {
      await pumpOneKeyPanel(
        tester,
        setUp: (wallet) => wallet
          ..paymentAddress = 'bcrt1qm8kvsshl756yx06hcq3njcmyns2eke2c9606kz'
          ..changeAddress = 'mnoF2LocwSRnACKHjcBkQQJadSSW3xuXfB',
      );

      expect(find.text('bc1qm8kv sshl7 56yx0 6hcq3 njcmy ns2ek e2cd4 dy6c'), findsOneWidget);
      expect(find.textContaining('18HHjH…FCkB'), findsOneWidget);
      expect(find.textContaining('bcrt1'), findsNothing);
      expect(find.textContaining('mnoF2L'), findsNothing);
    });

    testWidgets('a broadcast puts the txid where the buttons were', (tester) async {
      final draftId = await pumpOneKeyPanel(tester);

      await tester.ensureVisible(button('Broadcast'));
      await tester.pumpAndSettle();
      await tester.tap(button('Broadcast'));
      await tester.pumpAndSettle();

      expect(draftProvider.drafts.single.txid, 'cc' * 32);
      expect(draftProvider.lockedOutpoints, isEmpty, reason: draftId);
      expect(find.text('cc' * 32), findsOneWidget);
      expect(button('View Transaction'), findsOneWidget);
      expect(button('Broadcast'), findsNothing);
      expect(button('Discard'), findsNothing);
      expect(find.textContaining('· locked'), findsNothing);
    });

    testWidgets('Discard in "…" deletes the draft', (tester) async {
      await pumpOneKeyPanel(tester);

      await openPanelMenu(tester);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(SailButton).hitTestable(), findsOneWidget);
      await tester.tap(button('Delete Transaction'));
      await tester.pumpAndSettle();

      expect(draftProvider.drafts, isEmpty);
    });

    testWidgets('a hardware wallet signs its draft on the device, then broadcasts', (tester) async {
      await pumpOneKeyPanel(tester, hardwareDeviceType: 'trezor');

      expect(button('Broadcast'), findsNothing);
      await openPanelMenu(tester);
      expect(find.text('Import a Signature'), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      await tester.tap(button('Sign with trezor'));
      await tester.pumpAndSettle();

      expect(draftProvider.drafts.single.psbtBase64, endsWith('+signed'));
      expect(tester.widget<SailButton>(button('Broadcast')).disabled, isFalse);
      expect(button('Sign with trezor'), findsNothing);
      await openPanelMenu(tester);
      expect(find.text('Import a Signature'), findsNothing);
    });

    testWidgets('on a phone the panel sits under the flow card at full width', (tester) async {
      SailStyleValues.phoneLayoutOverride = true;
      addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
      await pumpOneKeyPanel(tester);
      await tester.usePhoneSize();
      await tester.pumpAndSettle();

      final flow = tester.getRect(find.ancestor(of: find.text('Flow'), matching: find.byType(SailCard)).first);
      final panel = tester.getRect(find.byType(SailSidePanel));
      expect(panel.top, greaterThan(flow.bottom - 1));
      expect(panel.width, closeTo(flow.width, 1));
      expect(tester.takeException(), isNull);
    });
  });

  group('the phone layout', () {
    Finder button(String label) => find.byWidgetPredicate((w) => w is SailButton && w.label == label);

    setUp(() => SailStyleValues.phoneLayoutOverride = true);
    tearDown(() => SailStyleValues.phoneLayoutOverride = null);

    testWidgets('the keys table has 40 px rows and no ACTION column', (tester) async {
      final draftId = await setUpPanelDeps();

      await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
      await tester.usePhoneSize();
      await tester.pumpAndSettle();

      expect(find.text('ACTION'), findsNothing);
      expect(tester.getTopLeft(find.text('STATUS')).dx, greaterThan(tester.getCenter(find.byType(DraftPanel)).dx));
      expect(find.text('KEY'), findsOneWidget);
      expect(find.text('STATUS'), findsOneWidget);
      final first = tester.getCenter(find.text('Key 1')).dy;
      final second = tester.getCenter(find.text('Key 2')).dy;
      expect(second - first, closeTo(40, 1));
      expect(button('Sign'), findsOneWidget);
    });

    testWidgets('statuses and flow labels are plain colored text', (tester) async {
      final draftId = await setUpPanelDeps();

      await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
      await tester.usePhoneSize();
      await tester.pumpAndSettle();

      expect(find.byType(FlowChip), findsNothing);
      final theme = SailTheme.of(tester.element(find.text('Signed')));
      expect(tester.widget<Text>(find.text('Signed')).style?.color, theme.colors.success);
      expect(find.text('Awaiting Signature'), findsNWidgets(2));
      expect(find.text('payment'), findsOneWidget);
      expect(find.text('1 of 2 collected'), findsNWidgets(2));
    });

    testWidgets('the panel stacks under the keys card with one button', (tester) async {
      final draftId = await setUpPanelDeps();

      await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
      await tester.usePhoneSize();
      await tester.pumpAndSettle();

      final keys = tester.getRect(find.text('Key 3'));
      final primary = find.descendant(of: find.byType(SailSidePanel), matching: find.byType(SailButton));
      expect(primary, findsOneWidget);
      expect(tester.widget<SailButton>(primary).label, 'Import a Signature');
      expect(tester.getRect(primary).top, greaterThan(keys.bottom));
    });
  });

  testWidgets('the desktop keys table has a dot status, held by under the key, and no ACTION column', (tester) async {
    SailStyleValues.phoneLayoutOverride = false;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    final draftId = await setUpPanelDeps();

    await tester.pumpSailPage(DraftPanel(walletId: 'wallet-1', draftId: draftId));
    await tester.pumpAndSettle();

    expect(find.text('ACTION'), findsNothing);
    expect(find.text('HELD BY'), findsNothing);
    for (final head in ['Key', 'Type', 'Fingerprint', 'Status']) {
      expect(find.text(head), findsOneWidget, reason: head);
    }
    expect(find.text('Signed'), findsNWidgets(2));
    expect(find.byType(SailStatusDot), findsNWidgets(4));
    expect(
      tester.getTopLeft(find.text('This computer')).dy,
      greaterThan(tester.getBottomLeft(find.text('Key 1')).dy - 1),
    );
    expect(find.byType(FlowChip), findsWidgets);
  });
}
