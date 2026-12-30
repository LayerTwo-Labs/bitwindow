import 'package:bitwindow/pages/settings/settings_node_mode.dart';
import 'package:bitwindow/providers/backend_swap_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/sidechains/chain_menu_bar.dart';
import 'package:bitwindow/signing/psbt_signer.dart';
import 'package:bitwindow/widgets/backend_swap.dart';
import 'package:bitwindow/widgets/coinnews_window.dart';
import 'package:bitwindow/widgets/draft_panel.dart';
import 'package:bitwindow/widgets/edit_wallet_flow.dart';
import 'package:bitwindow/widgets/replay_protection_dialog.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/gen/walletpsbt/v1/walletpsbt.pb.dart';

import 'fake_drafts.dart';
import 'modern_harness.dart';
import 'modern_panel_host.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

const _psbt = 'cHNidP8BAHECAAAAAfrxs4O1d0Fw5EbFFqHZ9aOjCXx5s2pPYl5wL9QcF2u6AAAAAAD9////AoCWmAAAAAAA';

class _Drafts extends FakeDrafts {
  final deleted = <String>[];
  bool pending = false;

  @override
  bool isBroadcastPending(String id) => pending;

  @override
  Future<void> delete(String id) async => deleted.add(id);
}

/// A panel with a field, and a button that asks something.
class _Form extends StatefulWidget {
  final Future<void> Function() close;
  final Future<void> Function(BuildContext context) ask;

  const _Form({required this.close, required this.ask});

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Form',
    close: widget.close,
    footer: ModernButton('Ask', onPressed: () => widget.ask(context)),
    children: [ModernField(key: const ValueKey('form_text'), controller: _text)],
  );
}

void main() {
  setUpAll(loadBundledFonts);

  late WalletFakes fakes;

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    fakes = registerWalletFakes();
  });

  Finder key(String name) => find.byKey(ValueKey(name));

  /// Asks from an open form that holds the text "keep me".
  Future<void> askOverForm(
    WidgetTester tester,
    Future<void> Function(BuildContext context) ask, {
    String at = '',
  }) async {
    await tester.pumpWidget(const SizedBox());
    await pumpModernPanel(
      tester,
      (context) => ModernColumns.show(
        context,
        (context, close) => ModernPanelStack(
          home: (context) => _Form(close: close, ask: ask),
        ),
      ),
      at: at,
    );
    await typeModern(tester, 'form_text', 'keep me');
    await tapModern(tester, modernButton('Ask'));
  }

  void expectForm() {
    expect(find.text('Form'), findsOneWidget);
    expect(find.text('keep me'), findsOneWidget);
  }

  /// Leaves the panel on top. It has the back arrow over another panel, and the cross on its own.
  Future<void> closePanel(WidgetTester tester) => tapModern(
    tester,
    find
        .byWidgetPredicate((w) => w is ModernRoundButton && (w.tooltip == 'Back' || w.tooltip == 'Close'))
        .hitTestable()
        .last,
  );

  List<UnspentOutput> coins(int count) => [
    for (var i = 0; i < count; i++)
      UnspentOutput(output: '$i:0', address: 'tb1qm4v00000000000000000$i', valueSats: Int64(30000000 + i)),
  ];

  Future<String> signOutside(BuildContext context) async {
    try {
      return await AirgapPsbtSigner().signPsbt(_psbt, context);
    } on PsbtSigningCancelled {
      return 'cancelled';
    }
  }

  final draft = PsbtDraft(id: 'abcdef', label: 'Rent for May', psbtBase64: _psbt);

  Future<void> shot(WidgetTester tester, String name) async {
    expect(tester.takeException(), isNull);
    await modernShot('dialog-$name');
  }

  for (final at in panelSizes.keys) {
    testWidgets('the questions fit a window $at', (tester) async {
      GetIt.I
        ..unregister<PsbtDraftProvider>()
        ..registerSingleton<PsbtDraftProvider>(_Drafts());
      await askOverForm(tester, (context) => askReplayProtection(context, coins: coins(12)), at: at);
      await shot(tester, 'replay$at');
      await closePanel(tester);
      expectForm();

      await askOverForm(tester, (context) => confirmDeleteDraft(context, draft, null), at: at);
      await shot(tester, 'delete-draft$at');

      await askOverForm(
        tester,
        (context) => openStoryLink(context, Uri.parse('https://example.com/${'a-long-path/' * 14}?q=1')),
        at: at,
      );
      await shot(tester, 'link$at');

      await askOverForm(
        tester,
        (context) => showDataDirDialog(context, BitcoinNetwork.BITCOIN_NETWORK_MAINNET),
        at: at,
      );
      await tapModern(tester, modernButton('Continue'));
      expect(find.text('Please select a directory'), findsOneWidget);
      await shot(tester, 'data-dir$at');

      await askOverForm(tester, (context) => signOutside(context), at: at);
      await shot(tester, 'airgap-export$at');
      await tapModern(tester, modernButton('Next: Import Signed'));
      await shot(tester, 'airgap-import$at');

      await tester.pumpWidget(const SizedBox());
      await pumpModernPanel(tester, (context) => showChainAbout(context, Thunder()), at: at);
      await shot(tester, 'about$at');

      final swap = BackendSwapProvider();
      GetIt.I.registerSingleton<BackendSwapProvider>(swap);
      addTearDown(swap.dispose);
      swap
        ..report(BackendSwapStep.stop)
        ..report(BackendSwapStep.start);
      await tester.pumpWidget(const SizedBox());
      await pumpModernPanel(tester, openBackendSwap, at: at);
      await shot(tester, 'swap$at');
      swap.finish();
      await settleModern(tester);
      expect(find.text(backendSwapDone), findsOneWidget);
    });
  }

  group('Replay protection', () {
    Future<ReplayChoice?> choose(WidgetTester tester, Future<void> Function() answer) async {
      ReplayChoice? choice;
      await askOverForm(tester, (context) async => choice = await askReplayProtection(context, coins: coins(2)));
      expect(find.text('These Coins Exist on Both Chains'), findsOneWidget);
      expect(find.text('2 coins'), findsOneWidget);
      expect(choice, isNull);
      await answer();
      expectForm();
      return choice;
    }

    testWidgets('the main button protects the send', (tester) async {
      expect(
        await choose(tester, () => tapModern(tester, modernButton('Enable Replay Protection'))),
        ReplayChoice.sendProtected,
      );
    });

    testWidgets('the menu sends without protection', (tester) async {
      expect(
        await choose(tester, () async {
          await tapModern(tester, key('modern_panel_menu').hitTestable());
          await tapModern(tester, find.text('Send Without Protection'));
        }),
        ReplayChoice.sendPlain,
      );
    });

    testWidgets('a closed question stops the send', (tester) async {
      expect(await choose(tester, () => closePanel(tester)), ReplayChoice.cancel);
    });

    testWidgets('it says when the wallet did not report its coins', (tester) async {
      await askOverForm(tester, (context) => askReplayProtection(context, coins: const [], coinsKnown: false));
      expect(find.textContaining('The wallet did not report its coins yet'), findsOneWidget);
      expect(find.textContaining('coins\n'), findsNothing);
      expect(find.text('0 coins'), findsNothing);
    });
  });

  group('Delete a saved transaction', () {
    late _Drafts drafts;

    setUp(() {
      GetIt.I.unregister<PsbtDraftProvider>();
      GetIt.I.registerSingleton<PsbtDraftProvider>(drafts = _Drafts());
    });

    testWidgets('only the red button deletes', (tester) async {
      final answers = <bool>[];
      Future<void> ask(BuildContext context) async => answers.add(await confirmDeleteDraft(context, draft, null));
      await askOverForm(tester, ask);
      expect(find.textContaining('Rent for May. Nothing was broadcast, so no coins move.'), findsOneWidget);
      await closePanel(tester);
      expect(answers, [false]);
      expect(drafts.deleted, isEmpty);
      expectForm();

      await tapModern(tester, modernButton('Ask'));
      await tapModern(tester, modernButton('Delete Transaction'));
      expect(answers, [false, true]);
      expect(drafts.deleted, ['abcdef']);
    });

    testWidgets('a broadcast in flight asks nothing', (tester) async {
      drafts.pending = true;
      await askOverForm(tester, (context) => confirmDeleteDraft(context, draft, null));
      expect(key('confirm_panel'), findsNothing);
      expect(find.textContaining('A broadcast is in flight'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('External signer', () {
    Future<List<String>> sign(WidgetTester tester) async {
      final answers = <String>[];
      await askOverForm(tester, (context) async => answers.add(await signOutside(context)));
      return answers;
    }

    testWidgets('it gives the signed PSBT back to the form', (tester) async {
      final answers = await sign(tester);
      expect(find.text('Show this unsigned PSBT to your signer'), findsOneWidget);
      await tapModern(tester, modernButton('Next: Import Signed'));
      await tapModern(tester, modernButton('Confirm Signed'));
      expect(find.text('Provide the signed PSBT first'), findsOneWidget);
      expect(answers, isEmpty);
      await typeModern(tester, 'psbt_signed_text', _psbt);
      await tapModern(tester, modernButton('Confirm Signed'));
      expect(answers, [_psbt]);
      expectForm();
    });

    testWidgets('Back shows the unsigned PSBT again, then stops the signing', (tester) async {
      final answers = await sign(tester);
      await tapModern(tester, modernButton('Next: Import Signed'));
      await closePanel(tester);
      expect(find.text('Show this unsigned PSBT to your signer'), findsOneWidget);
      expect(answers, isEmpty);
      await closePanel(tester);
      expect(answers, ['cancelled']);
      expectForm();
    });
  });

  group('A link of a story', () {
    Future<bool> warningOff() async => (await GetIt.I.get<ClientSettings>().getValue(LinkWarningOffSetting())).value;

    testWidgets('Cancel is the main button, and does not save the switch', (tester) async {
      await askOverForm(tester, (context) => openStoryLink(context, Uri.parse('https://example.com/x')));
      expect(find.text('https://example.com/x'), findsOneWidget);
      expect(tester.widget<ModernButton>(modernButton('Cancel')).secondary, isFalse);
      expect(tester.widget<ModernButton>(modernButton('Open Link')).secondary, isTrue);
      await tapModern(tester, find.text('Do Not Warn Me Again'));
      await tapModern(tester, modernButton('Cancel'));
      expect(await warningOff(), isFalse);
      expectForm();
    });

    testWidgets('Open link saves the switch', (tester) async {
      await askOverForm(tester, (context) => openStoryLink(context, Uri.parse('https://example.com/x')));
      await tapModern(tester, find.text('Do Not Warn Me Again'));
      await tapModern(tester, modernButton('Open Link'));
      expect(await warningOff(), isTrue);
    });
  });

  for (final (at, balance) in [('', true), ('_narrow_dark', false), ('_phone', true)]) {
    testWidgets('a delete of a wallet asks over the edit step$at, balance: $balance', (tester) async {
      if (balance) {
        fakes.rpc.balance = wmpb.GetBalanceResponse(confirmedSats: 100000000);
      }
      final wallet = WalletMetadata(
        id: 'beta',
        name: 'Beta',
        gradient: WalletGradient.fromWalletId('beta'),
        createdAt: DateTime(2026),
        lastUsed: DateTime(2026),
      );
      await pumpModernPanel(tester, (context) => editWallet(context, wallet), at: at);
      await tester.enterText(find.byType(EditableText), 'New name');
      await tapModern(tester, find.text('Delete Wallet'));
      expect(find.text('Delete Beta?'), findsOneWidget);
      expect(modernButtonOn(tester, 'Delete Wallet'), balance);
      if (!balance) {
        expect(find.textContaining('Beta: No answer.'), findsOneWidget);
      }
      if (at == '') {
        final panel = tester.getRect(find.byKey(const ValueKey('confirm_panel')));
        final card = find.ancestor(
          of: find.text('Edit Wallet'),
          matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == ModernStep.cardWidth),
        );
        expect(panel.overlaps(tester.getRect(card)), isFalse);
      }
      await shot(tester, 'delete-wallet$at');
      await closePanel(tester);
      expect(find.text('Delete Beta?'), findsNothing);
      expect(find.text('New name'), findsOneWidget);
      expect(fakes.rpc.deletes, isEmpty);
      if (balance) {
        await tapModern(tester, find.text('Delete Wallet'));
        expect(find.textContaining('Beta holds'), findsOneWidget);
        await tapModern(tester, modernButton('Delete Wallet'));
        expect(fakes.rpc.deletes, ['beta']);
      }
      await tester.pump(const Duration(seconds: 10));
    });
  }

  testWidgets('the steps of a backend restart close again', (tester) async {
    final swap = BackendSwapProvider();
    GetIt.I.registerSingleton<BackendSwapProvider>(swap);
    addTearDown(swap.dispose);
    swap.report(BackendSwapStep.stop);
    await pumpModernPanel(tester, openBackendSwap);
    expect(find.text(backendSwapReason), findsOneWidget);
    await closePanel(tester);
    expect(find.text(backendSwapReason), findsNothing);
    swap.finish();
  });
}
