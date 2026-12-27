import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/pages/wallet/wallet_send.dart';
import 'package:bitwindow/pages/wallet/widgets/transaction_graph_card.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/utils/bitcoin_uri.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_addresses.dart';
import 'package:bitwindow/widgets/modern_wallet_panels.dart';
import 'package:bitwindow/widgets/tx_flow_diagram.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/gen/walletpsbt/v1/walletpsbt.pb.dart';

import 'fake_drafts.dart';
import 'modern_harness.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

const _desktop = Size(1160, 900);
const _phone = Size(390, 844);

class _Router implements AppRouter {
  @override
  Future<void> navigate(PageRouteInfo route, {OnNavigationFailure? onFailure}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late WalletFakes fakes;
  final copied = <String>[];

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    fakes = registerWalletFakes();
    copied.clear();
    walletPanelRequest.value = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(
    WidgetTester tester,
    WalletPanel panel, {
    Size size = _desktop,
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModern(
      tester,
      Padding(
        padding: phone ? EdgeInsets.zero : modernDesktopInsets,
        child: const ModernColumns(
          child: WalletPanelRequests(
            child: ModernCard(child: SizedBox(width: double.infinity, height: 200)),
          ),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    walletPanelRequest.value = panel;
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(ValueKey(key)));
    await tester.pump();
    await tester.tap(find.byKey(ValueKey(key)));
    await settle(tester);
  }

  Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));

  Future<void> fill(WidgetTester tester, {String amount = '0.25', String address = rentAddress}) async {
    await tester.enterText(field('send_address'), address);
    await tester.enterText(find.byKey(const ValueKey('amount_field')), amount);
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester);
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  group('Send', () {
    for (final (name, size, phone) in [
      ('320', const Size(320, 568), true),
      ('768', const Size(768, 900), false),
      ('1688', const Size(1688, 1000), false),
      ('2328', const Size(2328, 1300), false),
    ]) {
      testWidgets('Send fits a window of $name px', (tester) async {
        await show(tester, WalletPanel.send, size: size, phone: phone);
        await fill(tester);
        await modernShot('send_$name');
        expect(tester.takeException(), isNull);
        await drain(tester);
      });
    }

    testWidgets('a wallet with its key here sends at once and shows what went out', (tester) async {
      await show(tester, WalletPanel.send);
      await modernShot('send_empty');
      await fill(tester);

      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Any UTXO'), findsOneWidget);
      await modernShot('send_filled');
      await tap(tester, 'send_main');

      expect(fakes.rpc.sends, [
        {rentAddress: 25000000},
      ]);
      expect(find.textContaining('Sent 0.2500,0000'), findsOneWidget);
      await modernShot('send_done');
      await drain(tester);
    });

    testWidgets('a failed send keeps the form and says why', (tester) async {
      fakes.rpc.sendError = 'peer refused';
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tap(tester, 'send_main');

      expect(find.textContaining('peer refused'), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      await modernShot('send_failed');
      await drain(tester);
    });

    testWidgets('a wrong address shows its error at the field', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester, address: 'hello');

      expect(find.text('Invalid address'), findsOneWidget);
      await modernShot('send_bad_address');
      await drain(tester);
    });

    testWidgets('the selected coins pay', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tap(tester, 'send_pay_from');
      await modernShot('send_pay_from');
      expect(find.text('Largest first'), findsOneWidget);
      final coin = fakes.transactions.utxos[1].output;
      await tap(tester, 'coin_$coin');
      await tap(tester, 'modern_panel_back');
      expect(find.text('Any UTXO'), findsNothing);
      await tap(tester, 'send_main');

      expect(fakes.rpc.requiredInputs.single, [coin]);
      await drain(tester);
    });

    testWidgets('coins with no amount to pay say nothing of more', (tester) async {
      await show(tester, WalletPanel.send);
      WalletPage.selectSendCoins([fakes.transactions.utxos.last.output]);
      await settle(tester);
      expect(find.textContaining('and more UTXOs'), findsNothing);
      await drain(tester);
    });

    testWidgets('coins that do not pay the whole send say that more go with them', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      WalletPage.selectSendCoins([fakes.transactions.utxos.last.output]);
      await settle(tester);
      expect(find.textContaining('and more UTXOs'), findsOneWidget);
      WalletPage.selectSendCoins([fakes.transactions.utxos.first.output]);
      await settle(tester);
      expect(find.textContaining('and more UTXOs'), findsNothing);
      await drain(tester);
    });

    testWidgets('a payment request after Max pays its whole amount', (tester) async {
      GetIt.I.get<SettingsProvider>().bitwindowSettings = BitwindowSettings(
        themeStyle: SailThemeStyle.bitwindowV2.id,
      );
      await show(tester, WalletPanel.send);
      await tap(tester, 'amount_max');
      await tester.enterText(field('send_address'), 'bitcoin:$rentAddress?amount=0.1');
      await settle(tester);
      await tap(tester, 'send_main');
      expect(fakes.rpc.sends.single, {rentAddress: 10000000});
      expect(fakes.rpc.subtractFee, isFalse);
      await drain(tester);
    });

    testWidgets('a payment request for the amount of Max does not go out without the fee', (tester) async {
      GetIt.I.get<SettingsProvider>().bitwindowSettings = BitwindowSettings(
        themeStyle: SailThemeStyle.bitwindowV2.id,
      );
      await show(tester, WalletPanel.send);
      await tap(tester, 'amount_max');
      final amount = tester.widget<TextField>(find.byKey(const ValueKey('amount_field'))).controller!.text;
      await tester.enterText(field('send_address'), 'bitcoin:$rentAddress?amount=$amount');
      await settle(tester);
      await tap(tester, 'send_main');
      expect(fakes.rpc.sends, isEmpty);
      expect(find.byType(ModernFormError), findsOneWidget);
      await drain(tester);
    });

    testWidgets('a payment request after Max and a coin selection pays its whole amount', (tester) async {
      GetIt.I.get<SettingsProvider>().bitwindowSettings = BitwindowSettings(
        themeStyle: SailThemeStyle.bitwindowV2.id,
      );
      await show(tester, WalletPanel.send);
      await tap(tester, 'amount_max');
      WalletPage.selectSendCoins([fakes.transactions.utxos.first.output]);
      await settle(tester);
      await tester.enterText(field('send_address'), 'bitcoin:$rentAddress?amount=0.1');
      await settle(tester);
      await tap(tester, 'send_main');
      expect(fakes.rpc.sends.single, {rentAddress: 10000000});
      expect(fakes.rpc.subtractFee, isFalse);
      await drain(tester);
    });

    testWidgets('a wallet that the user selects during the fee estimate does not pay', (tester) async {
      fakes.wallets.add('w2', 'Savings');
      await show(tester, WalletPanel.send);
      await fill(tester);
      final hold = fakes.rpc.holdFee = Completer<void>();
      await tap(tester, 'send_fee');
      await tap(tester, 'fee_6');
      await tap(tester, 'modern_panel_back');
      await tap(tester, 'send_main');
      fakes.wallets
        ..activeWalletId = 'w2'
        ..notifyListeners();
      hold.complete();
      await settle(tester);
      expect(fakes.rpc.sends, isEmpty);
      expect(find.textContaining('You selected another wallet'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('a new block during the fee estimate holds the send until its own estimate ends', (tester) async {
      final chain = (GetIt.I.get<BlockchainProvider>() as FakeBlockchain)..blocks = [Block(hash: 'a')];
      await show(tester, WalletPanel.send);
      await fill(tester);
      chain.notifyListeners();
      await tap(tester, 'send_fee');
      await tap(tester, 'fee_custom');
      final first = fakes.rpc.holdFee = Completer<void>();
      await tap(tester, 'fee_6');
      await tap(tester, 'modern_panel_back');
      await tap(tester, 'send_main');
      final second = fakes.rpc.holdFee = Completer<void>();
      chain
        ..blocks = [Block(hash: 'b')]
        ..notifyListeners();
      first.complete();
      await settle(tester);
      expect(fakes.rpc.sends, isEmpty, reason: 'the custom fee is not the fee of the target');
      second.complete();
      await settle(tester);
      expect(fakes.rpc.sends, isEmpty);
      expect(find.textContaining('The fee changed'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('a payment link during the fee estimate does not go out on the old press', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      final hold = fakes.rpc.holdFee = Completer<void>();
      await tap(tester, 'send_fee');
      await tap(tester, 'fee_6');
      await tap(tester, 'modern_panel_back');
      await tap(tester, 'send_main');
      WalletPage.handleBitcoinURI(BitcoinURI.parse('bitcoin:$ownAddress?amount=0.25'));
      hold.complete();
      await settle(tester);
      expect(fakes.rpc.sends, isEmpty);
      expect(find.textContaining('The payment changed'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('coins that the user selects during the fee estimate do not go out on the old press', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      final hold = fakes.rpc.holdFee = Completer<void>();
      await tap(tester, 'send_fee');
      await tap(tester, 'fee_6');
      await tap(tester, 'modern_panel_back');
      await tap(tester, 'send_main');
      WalletPage.selectSendCoins([fakes.transactions.utxos.first.output]);
      hold.complete();
      await settle(tester);
      expect(fakes.rpc.sends, isEmpty);
      expect(find.textContaining('The payment changed'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('the graph of a panel shows each amount and address in full', (tester) async {
      const address = 'bcrt1qm8kvsshl756yx06hcq3njcmyns2eke2c9606kz';
      await pumpModern(
        tester,
        SizedBox(
          width: 384,
          child: ModernPanel(
            title: 'Transaction Graph',
            close: () async {},
            children: const [
              TransactionGraph(
                walletName: 'Savings',
                hasSend: true,
                unit: BitcoinUnit.btc,
                narrow: true,
                spends: [
                  GraphLine(sats: 1230000000, address: address, kind: FlowKind.input),
                  GraphLine(sats: 20000000, address: address, kind: FlowKind.input),
                ],
                creates: [
                  GraphLine(sats: 1000000000, address: address, kind: FlowKind.payment),
                  GraphLine(sats: 249999000, address: '', kind: FlowKind.change),
                  GraphLine(sats: 1000, address: '', kind: FlowKind.fee),
                ],
              ),
            ],
          ),
        ),
        size: const Size(400, 500),
      );
      expect(tester.takeException(), isNull);
      expect(find.text(shortGraphAddress(address)), findsNWidgets(3));
      for (final text in find.byType(RichText).evaluate()) {
        expect((text.renderObject! as RenderParagraph).didExceedMaxLines, isFalse);
      }
      await modernShot('send_graph');

      final plot = find.byType(TxFlowPlot);
      final widget = tester.widget<TxFlowPlot>(plot);
      final caps = SankeyPainter.outputCaps(
        widget.outputs,
        tester.getSize(plot).height,
        centers: widget.outputCenters,
        maxCap: widget.maxCap,
      );
      final changeCap = tester.getTopLeft(plot).dy + caps[1].top + caps[1].height / 2;
      final changeRow = tester.getRect(find.text('back to Savings'));
      expect(changeCap, inInclusiveRange(changeRow.top - 24, changeRow.bottom));
    });

    testWidgets('another fee target clears the error of the last send', (tester) async {
      final model = SendPageViewModel();
      await model.init();
      model.setSendError('Please enter a valid fee');
      await model.selectFeeTarget(6);
      expect(model.sendError, isNull);
      model.dispose();
      await drain(tester);
    });

    testWidgets('Pay from finds a coin by its own label, its amount and its day', (tester) async {
      final coin = fakes.transactions.utxos.last.output;
      (GetIt.I.get<CoinSelectionProvider>() as FakeCoinSelection).labels[coin] = 'Cold storage';
      fakes.transactions.utxos = [
        ...fakes.transactions.utxos,
        for (var i = 0; i < 5; i++)
          fakes.transactions.utxos.first.deepCopy()
            ..output = '${'f$i' * 32}:0'
            ..valueSats += i + 1,
      ];
      await show(tester, WalletPanel.send);
      await tap(tester, 'send_pay_from');
      expect(find.textContaining('Cold storage'), findsOneWidget);
      final received = fakes.transactions.utxos.firstWhere((u) => u.output == coin).receivedAt.toDateTime().toLocal();
      for (final query in ['cold', '0.1000', formatDay(received), formatClock(received)]) {
        await tester.enterText(field('coins_search'), query);
        await settle(tester);
        expect(find.byKey(ValueKey('coin_$coin')), findsOneWidget, reason: query);
      }
      await tester.enterText(field('coins_search'), '0.1000');
      await settle(tester);
      expect(find.byWidgetPredicate((w) => w is ModernChoiceRow && '${w.key}'.contains('coin_')), findsOneWidget);
      await drain(tester);
    });

    testWidgets('Max pays the fee from the amount', (tester) async {
      GetIt.I.get<SettingsProvider>().bitwindowSettings = BitwindowSettings(
        themeStyle: SailThemeStyle.bitwindowV2.id,
      );
      await show(tester, WalletPanel.send);
      await tester.enterText(field('send_address'), rentAddress);
      await settle(tester);
      await tap(tester, 'amount_max');
      await tap(tester, 'send_main');
      expect(fakes.rpc.sends.single, {rentAddress: 150000000});
      expect(fakes.rpc.subtractFee, isTrue);
      await drain(tester);
    });

    testWidgets('the fee panel selects the target and who pays', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tap(tester, 'send_fee');
      await tap(tester, 'fee_6');
      await tap(tester, 'fee_from_amount');
      await modernShot('send_fee');
      await tap(tester, 'fee_custom');
      await modernShot('send_fee_custom');
      await tap(tester, 'fee_6');
      await tap(tester, 'modern_panel_back');
      await tap(tester, 'send_main');

      expect(fakes.rpc.subtractFee, isTrue);
      expect(
        find.text('Sent 0.2499,9624 ECX to'),
        findsOneWidget,
        reason: 'the recipient gets the amount less the fee',
      );
      await drain(tester);
    });

    testWidgets('two recipients share one payment, and one can go again', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tap(tester, 'send_add_recipient');
      await tester.enterText(field('send_address'), ownAddress);
      await tester.enterText(find.byKey(const ValueKey('amount_field')), '0.1');
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester);
      await modernShot('send_recipient');
      await tap(tester, 'modern_panel_back');
      await modernShot('send_two');

      expect(find.byKey(const ValueKey('send_recipient_1')), findsOneWidget);
      await tap(tester, 'send_main');
      expect(fakes.rpc.sends.single, {rentAddress: 25000000, ownAddress: 10000000});
      await drain(tester);
    });

    testWidgets('the recipient that pays the fee shows what it gets', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tap(tester, 'send_add_recipient');
      await tester.enterText(field('send_address'), ownAddress);
      await settle(tester);
      await tap(tester, 'amount_max');
      await tap(tester, 'modern_panel_back');
      final row = find.byKey(const ValueKey('send_recipient_1'));
      final amounts = find.descendant(of: row, matching: find.byType(ModernText)).evaluate().map((e) {
        return (e.widget as ModernText).text;
      }).toList();
      final total = find.byKey(const ValueKey('send_total'));
      final headline = tester.widget<ModernText>(total).text;
      await tap(tester, 'send_main');
      final entered = fakes.rpc.sends.single[ownAddress]!.toInt();
      expect(headline, GetIt.I.get<FormatterProvider>().formatSats(25000000 + entered - 16 * 141));
      expect(amounts, contains(GetIt.I.get<FormatterProvider>().formatSats(entered - 16 * 141)));
      await drain(tester);
    });

    testWidgets('a failed read of the coins or the saved transactions shows its error', (tester) async {
      fakes.transactions
        ..utxos = []
        ..coinsError = 'no coins read';
      GetIt.I.get<PsbtDraftProvider>().modelError = 'no drafts read';
      await show(tester, WalletPanel.send);
      expect(find.text('No drafts read'), findsOneWidget);
      await tap(tester, 'send_pay_from');
      expect(find.text('No coins read'), findsOneWidget);
      expect(find.text('No free UTXOs'), findsNothing);
      await drain(tester);
    });

    testWidgets('Back on a phone reads the request that the field still holds', (tester) async {
      await show(tester, WalletPanel.send, size: const Size(390, 844), phone: true);
      await fill(tester);
      await tap(tester, 'send_add_recipient');
      await tester.enterText(field('send_address'), 'bitcoin:$ownAddress?amount=0.01x');
      await settle(tester);
      await tester.enterText(field('send_address'), 'bitcoin:$ownAddress?amount=0.01');
      await tap(tester, 'modern_panel_back');
      await tap(tester, 'send_main');
      expect(fakes.rpc.sends.single, {rentAddress: 25000000, ownAddress: 1000000});
      await drain(tester);
    });

    testWidgets('a send that fails after the panel closed says so in a notification', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      fakes.rpc.sendError = 'offline';
      fakes.rpc.holdSend = Completer<void>();
      await tap(tester, 'send_main');
      await tap(tester, 'modern_panel_close');
      fakes.rpc.holdSend!.complete();
      await settle(tester);
      expect(GetIt.I.get<NotificationProvider>().history.first.title, 'Could not send transaction');
      await drain(tester);
    });

    testWidgets('a send does not go out when the user closes the panel before the fee is ready', (tester) async {
      await show(tester, WalletPanel.send);
      fakes.rpc.holdPreview = Completer<void>();
      await fill(tester);
      await tap(tester, 'send_main');
      await tap(tester, 'modern_panel_close');
      fakes.rpc.holdPreview!.complete();
      await settle(tester);
      expect(fakes.rpc.sends, isEmpty);
      expect(GetIt.I.get<NotificationProvider>().history.first.title, 'Payment Not Sent');
      await drain(tester);
    });

    testWidgets('Max with no address says why in the panel of the recipient', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tap(tester, 'send_add_recipient');
      await tap(tester, 'amount_max');
      expect(find.textContaining('before you use Max'), findsOneWidget);
      await modernShot('send_recipient_max');
      await drain(tester);
    });

    testWidgets('the address field of the recipient takes the focus again', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tester.tap(find.byWidgetPredicate((w) => w is ModernRow && (w.subtitle ?? '').startsWith('bc1q')));
      await settle(tester);
      for (var i = 0; i < 2; i++) {
        await tester.tap(field('send_address'));
        await settle(tester);
        final editable = tester.widget<EditableText>(
          find.descendant(of: field('send_address'), matching: find.byType(EditableText)),
        );
        expect(editable.focusNode.hasFocus, isTrue, reason: 'tap ${i + 1}');
        FocusManager.instance.primaryFocus?.unfocus();
        await settle(tester);
      }
      await drain(tester);
    });

    testWidgets('the address book fills the recipient', (tester) async {
      await show(tester, WalletPanel.send);
      await tap(tester, 'send_book');
      await modernShot('send_book');
      await tap(tester, 'book_$rentAddress');

      expect(find.text('Rent'), findsOneWidget);
      await drain(tester);
    });

    for (final (name, label, open) in [
      ('a hardware wallet', 'Sign with trezor', () => fakes.wallets.open(device: 'trezor')),
      (
        'a shared wallet',
        'Create Transaction',
        () => fakes.wallets.open(
          multisig: wmpb.MultisigInfo(m: 2, n: 3, cosigners: [wmpb.MultisigCosignerInfo(held: true)]),
        ),
      ),
    ]) {
      testWidgets('$name has its own main button', (tester) async {
        open();
        await show(tester, WalletPanel.send);
        expect(
          find.descendant(of: find.byKey(const ValueKey('send_main')), matching: find.text(label)),
          findsOneWidget,
        );
        await drain(tester);
      });
    }

    testWidgets('the menu has the other ways to sign, the graph and Clear All', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tap(tester, 'modern_panel_menu');
      for (final item in ['Create Transaction', 'External Signer (Airgap)', 'Show Graph']) {
        expect(find.text(item), findsOneWidget, reason: item);
      }
      await tester.tap(find.text('Clear All'));
      await settle(tester);
      expect(field('send_address'), findsOneWidget);
      expect(find.text(rentAddress), findsNothing);
      await drain(tester);
    });

    testWidgets('an external signer signs in the panel of the form', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      Future<void> signOutside() async {
        await tap(tester, 'modern_panel_menu');
        await tester.tap(find.text('External Signer (Airgap)'));
        await settle(tester);
        expect(find.text('Show this unsigned PSBT to your signer'), findsOneWidget);
      }

      await signOutside();
      await tap(tester, 'modern_panel_back');
      expect(find.byKey(const ValueKey('send_main')).hitTestable(), findsOneWidget);
      expect(find.text('Show this unsigned PSBT to your signer'), findsNothing);
      expect(fakes.rpc.broadcasts, isEmpty);

      await signOutside();
      await tester.tap(find.text('Next: Import Signed'));
      await settle(tester);
      await tester.enterText(field('psbt_signed_text'), unsignedPsbt);
      await tester.tap(find.text('Confirm Signed'));
      await settle(tester);
      expect(fakes.rpc.psbts.last, {rentAddress: 25000000});
      expect(fakes.rpc.broadcasts, ['raw $unsignedPsbt+$unsignedPsbt']);
      expect(find.textContaining('Sent'), findsWidgets);
      await drain(tester);
    });

    testWidgets('the address of a recipient goes in the address book', (tester) async {
      fakes.book.sendEntries = [];
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tap(tester, 'send_recipient_0');
      await tap(tester, 'recipient_save');
      expect(find.text('Save to Address Book'), findsOneWidget);
      Finder save() => find.byWidgetPredicate((w) => w is ModernButton && w.label == 'Save');
      expect(tester.widget<ModernButton>(save()).onPressed, isNull);
      await tester.enterText(field('save_address_label'), 'Rent');
      await tester.pump();
      fakes.book.saveError = 'the disk is full';
      await tester.tap(save());
      await settle(tester);
      expect(find.textContaining('Failed to save address: '), findsOneWidget);
      fakes.book.saveError = null;
      await tester.tap(save());
      await settle(tester);
      expect(fakes.book.saved, [('Rent', rentAddress)]);
      expect(save(), findsNothing);
      await drain(tester);
    });

    testWidgets('a payment link replaces the form also from the address book', (tester) async {
      await show(tester, WalletPanel.send);
      await tap(tester, 'send_book');
      WalletPage.handleBitcoinURI(BitcoinURI.parse('bitcoin:$ownAddress?amount=0.1'));
      await settle(tester);

      expect(tester.takeException(), isNull);
      await tap(tester, 'send_main');
      expect(fakes.rpc.sends, [
        {ownAddress: 10000000},
      ]);
      await drain(tester);
    });

    for (final (name, size, phone) in [('phone', _phone, true), ('desktop', _desktop, false)]) {
      testWidgets('a sidechain address makes the form a deposit, $name', (tester) async {
        GetIt.I.get<SettingsProvider>().bitwindowSettings = BitwindowSettings(
          themeStyle: SailThemeStyle.bitwindowV2.id,
        );
        await show(tester, WalletPanel.send, size: size, phone: phone);
        await fill(tester, address: formatDepositAddress('4Ty7mJq3Ldw8XWZ1nVuFgxe5KpRcH2aB', 9));
        await modernShot('send_deposit_$name');

        expect(tester.takeException(), isNull);
        expect(find.text('Deposit'), findsOneWidget);
        await drain(tester);
      });
    }

    testWidgets('a payment link takes the place of an open saved transaction', (tester) async {
      await show(tester, WalletPanel.send);
      final model = SendPageViewModel()..openDraftId = 'd1';
      model.handleBitcoinURI(BitcoinURI.parse('bitcoin:$ownAddress?amount=0.1'));
      await settle(tester);
      expect(model.openDraftId, isNull);
      expect(model.recipients.first.address, ownAddress);
      model.dispose();
      await drain(tester);
    });

    testWidgets('a payment link replaces the receipt of the last payment', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tap(tester, 'send_main');
      expect(field('send_address'), findsNothing);
      WalletPage.handleBitcoinURI(BitcoinURI.parse('bitcoin:$ownAddress?amount=0.1'));
      await settle(tester);

      await tap(tester, 'send_main');
      expect(fakes.rpc.sends.last, {ownAddress: 10000000});
      await drain(tester);
    });

    testWidgets('coins from another page do not wait for the address book', (tester) async {
      await show(tester, WalletPanel.receive);
      GetIt.I
        ..registerSingleton<ChainRail>(ChainRail())
        ..registerSingleton<AppRouter>(_Router());
      final hold = fakes.book.holdRead = Completer<void>();
      WalletPage.openSendPanel(outpoints: [fakes.transactions.utxos.last.output]);
      await settle(tester);
      expect(find.byKey(const ValueKey('send_panel')), findsOneWidget);
      expect(find.text('Any UTXO'), findsNothing);
      hold.complete();
      await settle(tester);
      expect(find.text('Any UTXO'), findsNothing);
      await drain(tester);
    });

    testWidgets('a wallet that the user makes opens the form', (tester) async {
      fakes.wallets
        ..walletStateKnown = true
        ..hasWalletOnDisk = false;
      await show(tester, WalletPanel.send);
      expect(find.text('Generate Wallet'), findsOneWidget);
      fakes.wallets
        ..hasWalletOnDisk = true
        ..notifyListeners();
      await settle(tester);
      expect(find.text('Generate Wallet'), findsNothing);
      expect(find.byKey(const ValueKey('send_panel')), findsOneWidget);
      await drain(tester);
    });

    testWidgets('a request that found no wallet goes with its panel', (tester) async {
      fakes.wallets
        ..walletStateKnown = true
        ..hasWalletOnDisk = false;
      await show(tester, WalletPanel.send);
      WalletPage.handleBitcoinURI(BitcoinURI.parse('bitcoin:$ownAddress?amount=0.001'));
      expect(WalletPage.pendingBitcoinURI, isNotNull);
      await tap(tester, 'modern_panel_close');
      expect(WalletPage.pendingBitcoinURI, isNull);
      await drain(tester);
    });

    testWidgets('a failed read of the address book shows its error', (tester) async {
      fakes.book
        ..sendEntries = []
        ..error = 'no database';
      await show(tester, WalletPanel.send);
      await tap(tester, 'send_book');
      expect(find.text('No database'), findsOneWidget);
      expect(find.text('No addresses saved'), findsNothing);
      await drain(tester);
    });

    testWidgets('coins from another page replace the receipt of the last payment', (tester) async {
      await show(tester, WalletPanel.send);
      await fill(tester);
      await tap(tester, 'send_main');
      expect(field('send_address'), findsNothing);
      WalletPage.selectSendCoins([fakes.transactions.utxos.first.output]);
      WalletPage.leaveReceipt();
      await settle(tester);
      expect(field('send_address'), findsOneWidget);
      expect(find.text('Any UTXO'), findsNothing);
      await drain(tester);
    });

    testWidgets('coins from another page fill Pay from', (tester) async {
      await show(tester, WalletPanel.send);
      expect(WalletPage.selectSendCoins([fakes.transactions.utxos.first.output]), 1);
      await settle(tester);

      expect(find.text('Any UTXO'), findsNothing);
      await drain(tester);
      expect(WalletPage.hasSendForm, isFalse);
    });

    testWidgets('coins from another page replace an open saved transaction', (tester) async {
      final model = SendPageViewModel();
      await model.init();
      model
        ..openDraftId = 'd1'
        ..selectOutpoints([fakes.transactions.utxos.first.output]);
      expect(model.openDraftId, isNull);
      model.dispose();
      await drain(tester);
    });

    testWidgets('coins from another page take the place of a saved transaction from the list', (tester) async {
      (GetIt.I.get<PsbtDraftProvider>() as FakeDrafts).drafts = [
        PsbtDraft(id: 'd1', label: 'Rent for May', txid: 'a' * 64),
      ];
      await show(tester, WalletPanel.send);
      await tap(tester, 'send_drafts');
      await tester.tap(find.text('Rent for May'));
      await settle(tester);
      expect(find.byKey(const ValueKey('send_main')), findsNothing);
      WalletPage.selectSendCoins([fakes.transactions.utxos.first.output]);
      await settle(tester);
      expect(find.byKey(const ValueKey('send_main')), findsOneWidget);
      await drain(tester);
    });

    testWidgets('saved transactions have a row', (tester) async {
      (GetIt.I.get<PsbtDraftProvider>() as FakeDrafts).drafts = [
        PsbtDraft(id: 'd1', label: 'Rent for May', txid: 'a' * 64),
      ];
      GetIt.I.get<PsbtDraftProvider>().modelError = 'no status read';
      await show(tester, WalletPanel.send);
      await tap(tester, 'send_drafts');

      expect(find.text('No status read'), findsOneWidget);
      expect(find.text('Rent for May'), findsOneWidget);
      await modernShot('send_drafts');
      await drain(tester);
    });

    for (final dark in [false, true]) {
      testWidgets('a phone shows the form over the whole screen, dark: $dark', (tester) async {
        await show(tester, WalletPanel.send, size: _phone, phone: true, dark: dark);
        await fill(tester);
        await modernShot('send_phone${dark ? '_dark' : ''}');

        expect(tester.getSize(find.byKey(const ValueKey('send_panel'))), _phone);
        await tap(tester, 'modern_panel_close');
        expect(find.byKey(const ValueKey('send_panel')), findsNothing);
        await drain(tester);
      });
    }
  });

  group('Receive', () {
    testWidgets('Copy takes the address, and New address asks for one', (tester) async {
      await show(tester, WalletPanel.receive);
      await modernShot('receive');
      await tester.tap(find.text('Copy'));
      await tester.tap(find.text('New Address'));
      await settle(tester);

      expect(copied, [ownAddress]);
      expect(fakes.transactions.issued, 1);
      await drain(tester);
    });

    testWidgets('the public regtest wallet warns on a real network', (tester) async {
      fakes.wallets.openRegtest();
      await show(tester, WalletPanel.receive);
      await modernShot('receive_regtest_wallet');

      expect(find.textContaining('Do not send real money'), findsOneWidget);
      expect(find.byType(SailInfoBox), findsNothing);
      await drain(tester);
    });

    testWidgets('the address type changes in its panel', (tester) async {
      await show(tester, WalletPanel.receive);
      await tap(tester, 'receive_type');
      await modernShot('receive_type');
      await tap(tester, 'type_ADDRESS_TYPE_TAPROOT');
      await tap(tester, 'modern_panel_back');

      expect(find.text('Taproot'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('a script address does not show as Native SegWit', (tester) async {
      fakes.transactions
        ..addressType = wmpb.AddressType.ADDRESS_TYPE_UNSPECIFIED
        ..addressTypes = []
        ..address = '3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy';
      await show(tester, WalletPanel.receive);
      expect(find.text('Pay to Script Hash'), findsOneWidget);
      expect(find.text('Native SegWit'), findsNothing);
      await drain(tester);
    });

    testWidgets('a Taproot address of a wallet that names no type shows as Taproot', (tester) async {
      fakes.transactions
        ..addressType = wmpb.AddressType.ADDRESS_TYPE_UNSPECIFIED
        ..addressTypes = []
        ..address = 'bc1p5cyxnuxmeuwuvkwfem96lqzszd02n6xdcjrs20cac6yqjjwudpxqkedrcr';
      await show(tester, WalletPanel.receive);
      expect(find.text('Taproot'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('a payment request has an amount, a label and a message', (tester) async {
      await show(tester, WalletPanel.receive);
      await tap(tester, 'receive_request');
      await tester.enterText(field('request_amount'), '0.1');
      await tester.enterText(field('request_label'), 'Rent');
      await settle(tester);
      await modernShot('receive_request');
      await tester.ensureVisible(find.text('Copy'));
      await tester.tap(find.text('Copy'));
      await settle(tester);

      expect(copied.single, contains('amount=0.1&label=Rent'));
      copied.clear();
      await tap(tester, 'qr_address');
      expect(copied, [ownAddress]);
      expect(fakes.book.saved, [('Rent', ownAddress)]);
      await drain(tester);
    });

    testWidgets('Copy on the first panel saves a label that never had the focus', (tester) async {
      await show(tester, WalletPanel.receive);
      await tap(tester, 'receive_request');
      tester.widget<TextField>(field('request_label')).controller!.text = 'Rent';
      await settle(tester);
      await tap(tester, 'modern_panel_back');
      await tester.tap(find.text('Copy'));
      await settle(tester);
      expect(copied.single, contains('label=Rent'));
      expect(fakes.book.saved, [('Rent', ownAddress)]);
      await drain(tester);
    });

    testWidgets('each QR code of the public regtest wallet has the warning', (tester) async {
      await show(tester, WalletPanel.receive);
      await tap(tester, 'receive_request');
      expect(find.byType(SailInfoBox), findsNothing);
      await tap(tester, 'modern_panel_back');
      fakes.wallets.openRegtest();
      await settle(tester);
      for (final row in ['receive_request', 'receive_bip47']) {
        await tap(tester, row);
        expect(find.textContaining('Do not send real money'), findsOneWidget, reason: row);
        await tap(tester, 'modern_panel_back');
      }
      await drain(tester);
    });

    testWidgets('the cross of a label field also clears the saved label', (tester) async {
      await show(tester, WalletPanel.receive);
      await tap(tester, 'receive_request');
      await tester.enterText(field('request_label'), 'Rent');
      await tap(tester, 'modern_panel_back');
      await tap(tester, 'receive_request');
      final row = find.byKey(const ValueKey('request_label'));
      await tester.tap(find.descendant(of: row, matching: find.byType(SailTappable)).last);
      await settle(tester);
      await tap(tester, 'modern_panel_back');
      await settle(tester);
      expect(fakes.book.saved, [('Rent', ownAddress), ('', ownAddress)]);
      await drain(tester);
    });

    testWidgets('a label that does not save shows its error after the user goes back', (tester) async {
      fakes.book.saveError = 'disk full';
      await show(tester, WalletPanel.receive);
      await tap(tester, 'receive_request');
      await tester.enterText(field('request_label'), 'Rent');
      await tap(tester, 'modern_panel_back');
      await settle(tester);
      expect(find.byKey(const ValueKey('receive_request')), findsOneWidget);
      expect(find.textContaining('Could not save the label'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('a second request keeps the open panel', (tester) async {
      await show(tester, WalletPanel.receive);
      walletPanelRequest.value = WalletPanel.receive;
      await settle(tester);
      expect(find.text('Receive'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('the payment code has a QR code', (tester) async {
      await show(tester, WalletPanel.receive);
      await tap(tester, 'receive_bip47');
      await modernShot('receive_bip47');
      await tester.tap(find.text('Copy'));
      await settle(tester);

      expect(copied, [paymentCode]);
      await drain(tester);
    });

    testWidgets('a wallet with no payment code says so', (tester) async {
      await show(tester, WalletPanel.receive);
      await tap(tester, 'receive_bip47');
      fakes.wallets
        ..wallets = [testWalletData('w9', 'Watch')]
        ..activeWalletId = 'w9'
        ..notifyListeners();
      await settle(tester);
      expect(find.text('This wallet has no payment code'), findsOneWidget);
      await drain(tester);
    });

    testWidgets('an address error shows in place of the code', (tester) async {
      fakes.transactions
        ..address = ''
        ..addressError = 'enforcer is off';
      await show(tester, WalletPanel.receive);

      expect(find.textContaining('enforcer is off'), findsOneWidget);
      expect(find.text('Generate New Address'), findsOneWidget);
      await modernShot('receive_error');
      await drain(tester);
    });

    testWidgets('a phone shows Receive over the whole screen', (tester) async {
      await show(tester, WalletPanel.receive, size: _phone, phone: true, dark: true);
      final qr = tester.widget<QrImageView>(find.byType(QrImageView));
      expect(qr.dataModuleStyle.color, SailColorScheme.black, reason: 'a QR code stays dark on white in dark mode');
      await modernShot('receive_phone_dark');
      expect(tester.getSize(find.byKey(const ValueKey('receive_panel'))), _phone);
      await drain(tester);
    });
  });

  group('Addresses', () {
    Future<void> pumpAddresses(
      WidgetTester tester, {
      Size size = _desktop,
      bool phone = false,
      bool dark = false,
    }) async {
      await pumpModern(
        tester,
        Padding(padding: phone ? modernPhoneInsets : modernDesktopInsets, child: const AddressesView()),
        size: size,
        phone: phone,
        dark: dark,
      );
      await settle(tester);
    }

    testWidgets('each address has its label, use and balance', (tester) async {
      await pumpAddresses(tester);
      await modernShot('addresses');

      expect(find.text('Rent refund'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
      expect(find.text('No label'), findsOneWidget);
      expect(find.textContaining('Never used'), findsOneWidget);
      expect(tester.getTopLeft(find.text('No label')).dy, greaterThan(tester.getTopLeft(find.text('Change')).dy));
      await drain(tester);
    });

    testWidgets('the search and the filter narrow the list', (tester) async {
      await pumpAddresses(tester);
      await tap(tester, 'list_filter');
      await modernShot('addresses_menu');
      await tester.tap(find.text('Change').last);
      await settle(tester);
      expect(find.text('Rent refund'), findsNothing);

      await tap(tester, 'filter_Change');
      await tap(tester, 'list_search');
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('list_query')), matching: find.byType(TextField)),
        'rent',
      );
      await settle(tester);
      expect(find.text('Rent refund'), findsOneWidget);
      expect(find.text('No label'), findsNothing);
      await drain(tester);
    });

    testWidgets('an open address takes the label that another page saves, and keeps an edit', (tester) async {
      await pumpAddresses(tester);
      await tap(tester, 'address_$ownAddress');
      final own = fakes.transactions.receiveAddresses.firstWhere((a) => a.address == ownAddress);
      Future<void> save(String label) async {
        own.label = label;
        fakes.transactions.notifyListeners();
        await settle(tester);
      }

      String shown() => tester.widget<TextField>(field('address_label')).controller!.text;
      await save('Rent');
      expect(shown(), 'Rent');
      await tester.enterText(field('address_label'), 'My rent');
      await save('Home');
      expect(shown(), 'My rent');
      await drain(tester);
    });

    testWidgets('a label saves in the panel, and an error stays in it', (tester) async {
      await pumpAddresses(tester);
      await tap(tester, 'address_$ownAddress');
      fakes.book.saveError = 'disk full';
      await tester.enterText(field('address_label'), 'Exchange');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.textContaining('Disk full'), findsOneWidget);

      fakes.book.saveError = null;
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(fakes.book.saved, [('Exchange', ownAddress)]);
      expect(find.text('Save'), findsNothing);
      expect(find.byKey(const ValueKey('address_panel')), findsOneWidget);
      await modernShot('address_panel');
      await drain(tester);
    });

    for (final (name, size, phone, dark) in [
      ('phone', _phone, true, false),
      ('phone_dark', _phone, true, true),
      ('small', const Size(320, 640), true, false),
      ('full', const Size(2280, 1300), false, false),
    ]) {
      testWidgets('the list fits: $name', (tester) async {
        await pumpAddresses(tester, size: size, phone: phone, dark: dark);
        await modernShot('addresses_$name');
        expect(tester.takeException(), isNull);
        await drain(tester);
      });
    }
  });
}
