import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bitwindow/models/multisig_transaction.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/widgets/modern_multisig.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/multisig/v1/multisig.pb.dart' as multisigpb;

import 'fake_file_picker.dart';
import 'modern_harness.dart';
import 'modern_multisig_fakes.dart';
import 'modern_panel_host.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

void main() {
  late MultisigFakes fakes;

  setUpAll(loadBundledFonts);

  Future<void> register({bool empty = false}) async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    registerWalletFakes();
    fakes = await registerMultisigFakes(empty: empty);
  }

  setUp(register);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModern(
      tester,
      QtPageInsets(
        insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
        child: ModernBack(
          onBack: () async {},
          child: const QtPage(child: MultisigLoungeView()),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    await settle(tester);
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  Finder transaction(String id) => key('multisig_transaction_$id');
  Finder button(String label) => find.widgetWithText(ModernButton, label);
  bool enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label)).onPressed != null;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String field, String text) async {
    await tester.enterText(find.descendant(of: key(field), matching: find.byType(TextField)), text);
    await settle(tester);
  }

  void mockClipboard(WidgetTester tester, List<String> copied, {String text = ''}) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return call.method == 'Clipboard.getData' ? {'text': text} : null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  testWidgets('the lounge shows the groups, the transactions and the actions', (tester) async {
    await show(tester);
    expect(find.text('2 of 3 · 4 UTXOs'), findsOneWidget);
    expect(find.text('1 of 2 · 1 UTXO · Pending'), findsOneWidget);
    expect(find.text('1 of 2 signatures'), findsOneWidget);
    expect(find.text('Ready to broadcast'), findsOneWidget);
    expect(find.text('Import from TXID'), findsOneWidget);
    await modernShot('multisig');
  });

  testWidgets('a wallet with no groups shows the empty texts, and nothing to fund or spend', (tester) async {
    await register(empty: true);
    await show(tester);
    expect(find.text('No multisig groups yet'), findsOneWidget);
    expect(find.text('No transactions yet'), findsOneWidget);
    for (final label in ['Fund', 'Spend']) {
      expect(tester.widget<ModernAction>(find.widgetWithText(ModernAction, label)).onTap, isNull);
    }
    await modernShot('multisig_empty');
  });

  testWidgets('a failed read shows its error, and Retry reads again', (tester) async {
    await show(tester);
    fakes.store.failure = 'disk is full';
    multisigStoreChanges.notifyStoreChange();
    await settle(tester);
    expect(find.text('Error Loading Multisig Data'), findsOneWidget);
    expect(find.textContaining('disk is full'), findsOneWidget);
    fakes.store.failure = null;
    await tap(tester, find.text('Retry'));
    expect(find.text('2 of 3 · 4 UTXOs'), findsOneWidget);
  });

  testWidgets('the filter menu sorts both lists', (tester) async {
    await show(tester);
    double y(Finder finder) => tester.getTopLeft(finder).dy;
    expect(y(key('multisig_group_c0de')), lessThan(y(key('multisig_group_fa31'))));
    await tap(tester, key('tool_filter'));
    await tap(tester, find.text('Sort by Keys Required'));
    await tap(tester, key('tool_filter'));
    await tap(tester, find.text('Sort by Keys Required ↑'));
    expect(y(key('multisig_group_fa31')), lessThan(y(key('multisig_group_c0de'))));

    expect(y(transaction('B52E')), lessThan(y(transaction('C63D'))));
    await tap(tester, key('tool_filter'));
    await tap(tester, find.text('Sort by Amount').last);
    await tap(tester, key('tool_filter'));
    await tap(tester, find.text('Sort by Amount ↑').last);
    expect(y(transaction('A41F')), lessThan(y(transaction('C63D'))));
    expect(y(transaction('C63D')), lessThan(y(transaction('B52E'))));
  });

  testWidgets('the date sorts the transactions both ways, the newest first', (tester) async {
    await show(tester);
    double y(Finder finder) => tester.getTopLeft(finder).dy;
    await tap(tester, key('tool_filter'));
    expect(find.text('Sort by Date ↓'), findsOneWidget);
    expect(y(transaction('B52E')), lessThan(y(transaction('C63D'))));
    await tap(tester, find.text('Sort by Date ↓'));
    expect(y(transaction('C63D')), lessThan(y(transaction('B52E'))));
  });

  testWidgets('a signature stays on screen until it ends, then the transaction is ready', (tester) async {
    await show(tester);
    await tap(tester, transaction('A41F'));
    expect(find.text('Waits for a signature'), findsNWidgets(2));
    await modernShot('multisig_transaction');

    await tap(tester, button('Sign'));
    expect(find.text('Wallet key · ready to sign'), findsOneWidget);
    await modernShot('multisig_sign');

    final hold = fakes.lounge.holdSign = Completer<void>();
    await tester.tap(button('Sign Transaction'));
    await tester.pump();
    await tester.tap(key('modern_panel_back'), warnIfMissed: false);
    await tester.tap(key('multisig_group_fa31'), warnIfMissed: false);
    await settle(tester);
    expect(key('multisig_sign_panel'), findsOneWidget);
    expect(key('multisig_group_panel'), findsNothing);

    hold.complete();
    await settle(tester);
    expect(fakes.lounge.signed, ['draft-A41F']);
    expect(key('multisig_transaction_panel'), findsOneWidget);
    expect(find.text('Not necessary'), findsOneWidget);
    expect(button('Sign'), findsNothing);
    expect(button('Combine & Broadcast'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a signature that fails keeps its step open with the error', (tester) async {
    await show(tester);
    await tap(tester, transaction('A41F'));
    await tap(tester, button('Sign'));
    fakes.lounge.failure = 'wallet is locked';
    await tap(tester, button('Sign Transaction'));
    expect(find.textContaining('wallet is locked'), findsOneWidget);
    expect(enabled(tester, 'Sign Transaction'), isTrue);
    expect(fakes.store.rows['A41F']!.status, multisigpb.TxStatus.TX_STATUS_NEEDS_SIGNATURES);
  });

  testWidgets('Broadcast sends the signed PSBTs of that transaction only', (tester) async {
    await show(tester);
    await tap(tester, transaction('B52E'));
    await tap(tester, button('Broadcast'));
    expect(find.text('Available Transactions (1)'), findsNothing);
    await modernShot('multisig_broadcast');
    fakes.lounge.failure = 'missing inputs';
    await tap(tester, button('Broadcast'));
    expect(find.textContaining('Missing inputs'), findsOneWidget);
    fakes.lounge.failure = null;
    await tap(tester, button('Broadcast'));
    expect(fakes.lounge.broadcasts, [
      ['signed-Anna'],
    ]);
    expect(fakes.store.rows['B52E']!.txid, 'cd' * 32);
    expect(key('multisig_transaction_panel'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('Combine & Broadcast shows why it has nothing to do', (tester) async {
    fakes.store.rows.remove('B52E');
    await show(tester);
    await tap(tester, find.text('Combine & Broadcast'));
    expect(find.text('No transactions ready for processing found.'), findsOneWidget);
    expect(find.byType(ModernButton), findsNothing);
  });

  testWidgets('Combine & Broadcast selects one of more transactions', (tester) async {
    final second = fakes.store.rows['B52E']!.deepCopy()
      ..id = 'D74C'
      ..status = multisigpb.TxStatus.TX_STATUS_READY_TO_COMBINE;
    fakes.store.rows['D74C'] = second;
    await show(tester);
    await tap(tester, find.widgetWithText(ModernRow, 'Combine & Broadcast'));
    expect(find.text('Available Transactions (2)'), findsOneWidget);
    expect(button('Broadcast'), findsOneWidget);
    await tap(tester, key('multisig_combine_D74C'));
    expect(button('Combine & Broadcast'), findsOneWidget);
    await modernShot('multisig_combine');
  });

  testWidgets('Export writes the PSBT of a key to a file', (tester) async {
    final picker = FakeFilePicker.install();
    await show(tester);
    await tap(tester, transaction('A41F'));
    await tap(tester, key('multisig_export'));
    await modernShot('multisig_export');
    await tap(tester, key('multisig_export_xpub-bjorn'));
    final MapEntry(key: name, value: text) = picker.saved.entries.single;
    expect(name, startsWith('psbt_signed_A41F_'));
    expect(jsonDecode(text), containsPair('psbt', 'signed-Bjorn'));
    await tap(tester, find.text('Initial PSBT'));
    expect(
      jsonDecode(picker.saved.values.last),
      allOf(containsPair('is_initial', true), containsPair('psbt', 'draft-A41F')),
    );
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Void Draft ends the draft and its actions', (tester) async {
    await show(tester);
    await tap(tester, transaction('A41F'));
    await tap(tester, key('multisig_void'));
    expect(fakes.store.rows['A41F']!.status, multisigpb.TxStatus.TX_STATUS_VOIDED);
    expect(find.text(TxStatus.voided.displayName), findsNWidgets(2));
    expect(key('multisig_void'), findsNothing);
    expect(button('Sign'), findsNothing);
  });

  testWidgets('a group shows its details, and funds itself with one new address', (tester) async {
    await show(tester);
    await tap(tester, key('multisig_group_fa31'));
    expect(find.text('FA31'), findsOneWidget);
    await modernShot('multisig_group');
    await tap(tester, button('Fund This Group'));
    expect(fakes.orchestrator.addresses, 1);
    expect(find.byType(ModernQr), findsOneWidget);
    await modernShot('multisig_fund');
  });

  testWidgets('Fund asks for the group first', (tester) async {
    await show(tester);
    await tap(tester, find.widgetWithText(ModernAction, 'Fund'));
    expect(fakes.orchestrator.addresses, 0);
    await modernShot('multisig_fund_select');
    await tap(tester, key('multisig_fund_c0de'));
    expect(fakes.orchestrator.addresses, 1);
    expect(find.text('Fund Company'), findsOneWidget);
  });

  testWidgets('Spend checks the address and the amount, then saves a draft', (tester) async {
    mockClipboard(tester, []);
    await show(tester);
    await tap(tester, find.widgetWithText(ModernAction, 'Spend'));
    await tap(tester, key('multisig_spend_fa31'));
    // The open draft of 0.2 holds no coins, so the group can spend all of them.
    expect(enabled(tester, 'Create Transaction'), isFalse);
    await type(tester, 'multisig_destination', 'nonsense');
    await type(tester, 'multisig_amount', '9');
    expect(find.text('Invalid address'), findsOneWidget);
    expect(find.text('The amount is more than the available balance.'), findsOneWidget);
    expect(enabled(tester, 'Create Transaction'), isFalse);
    await type(tester, 'multisig_destination', familyAddress);
    await tap(tester, find.text('Max'));
    await modernShot('multisig_spend');
    fakes.lounge.failure = 'no coins';
    await tap(tester, button('Create Transaction'));
    expect(find.textContaining('no coins'), findsOneWidget);
    fakes.lounge.failure = null;
    await tap(tester, button('Create Transaction'));
    final spend = fakes.lounge.spends.single;
    expect(spend.destinations.single.address, familyAddress);
    expect(spend.destinations.single.sats.toInt(), 125000000);
    expect(spend.subtractFeeFromOutputs, isTrue);
    expect(fakes.store.rows, hasLength(4));
    expect(key('multisig_spend_panel'), findsNothing);
  });

  testWidgets('a new group takes its keys, then stores itself on chain', (tester) async {
    mockClipboard(tester, [], text: 'not a key');
    await show(tester);
    await tap(tester, find.widgetWithText(ModernAction, 'New Group'));
    await type(tester, 'multisig_name', 'family');
    await type(tester, 'Total Keys', '1');
    expect(find.textContaining('must be less than or equal'), findsOneWidget);
    await type(tester, 'Required Signatures', '1');
    await tap(tester, key('multisig_add_key'));
    expect(find.text('A multisig group with this name already exists'), findsOneWidget);

    await type(tester, 'multisig_name', 'Savings');
    await tap(tester, key('multisig_add_key'));
    expect(key('multisig_key_form'), findsOneWidget);
    await modernShot('multisig_new_key');
    await tap(tester, find.byWidgetPredicate((widget) => widget is ModernFieldButton && widget.tooltip == 'Paste'));
    expect(find.textContaining('Invalid xPub format'), findsOneWidget);
    await tap(tester, key('multisig_generate'));
    await tap(tester, button('Save Key'));
    expect(find.text('Maximum keys reached'), findsOneWidget);
    await modernShot('multisig_new');

    await tap(tester, key('multisig_key_0'));
    expect(find.text('Wallet key'), findsOneWidget);
    await tap(tester, key('modern_panel_back'));
    await tap(tester, key('multisig_store'));
    await modernShot('multisig_store');
    await tap(tester, key('modern_panel_back'));

    fakes.lounge.failure = 'no funds';
    await tap(tester, button('Save Multisig Group'));
    expect(find.textContaining('no funds'), findsOneWidget);
    fakes.lounge.failure = null;
    await tap(tester, button('Save Multisig Group'));
    expect(fakes.lounge.published, ['Savings']);
    expect(fakes.store.groups.values.map((group) => group.name), contains('Savings'));
    expect(key('multisig_new_panel'), findsNothing);
  });

  testWidgets('a key added after a full group can generate its xPub', (tester) async {
    await show(tester);
    await tap(tester, find.widgetWithText(ModernAction, 'New Group'));
    await type(tester, 'multisig_name', 'Savings');
    await type(tester, 'Total Keys', '1');
    await type(tester, 'Required Signatures', '1');
    await tap(tester, key('multisig_add_key'));
    await tap(tester, key('multisig_generate'));
    await tap(tester, button('Save Key'));
    expect(key('multisig_key_0'), findsOneWidget);

    await type(tester, 'Total Keys', '2');
    await tap(tester, key('multisig_add_key'));
    expect(tester.widget<ModernRow>(key('multisig_generate')).onTap, isNotNull);
  });

  testWidgets('a group with Store off stays off the chain', (tester) async {
    await show(tester);
    await tap(tester, find.widgetWithText(ModernAction, 'New Group'));
    await type(tester, 'multisig_name', 'Quiet');
    await type(tester, 'Required Signatures', '1');
    await type(tester, 'Total Keys', '1');
    await tap(tester, key('multisig_add_key'));
    await tap(tester, button('Save Key'));
    await tap(tester, key('multisig_store'));
    await tap(tester, find.widgetWithText(ModernChoiceRow, 'Off'));
    await tap(tester, key('modern_panel_back'));
    await tap(tester, button('Save Multisig Group'));
    expect(fakes.lounge.published, isEmpty);
    expect(fakes.store.groups.values.map((group) => group.name), contains('Quiet'));
  });

  testWidgets('Get Key saves the next key to a file', (tester) async {
    final picker = FakeFilePicker.install();
    await show(tester);
    await tap(tester, find.widgetWithText(ModernAction, 'Get Key'));
    await modernShot('multisig_get_key');
    await type(tester, 'multisig_key_name', '');
    await tap(tester, button('Save Key'));
    expect(find.text('Please enter a key name'), findsOneWidget);
    await type(tester, 'multisig_key_name', 'Laptop');
    await tap(tester, button('Save Key'));
    expect(picker.saved.keys, ['Laptop.conf']);
    expect(fakes.store.soloKeys.single.owner, 'Laptop');
    expect(key('multisig_get_key_panel'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Import from TXID shows why it cannot import', (tester) async {
    await show(tester);
    await tap(tester, find.text('Import from TXID'));
    expect(enabled(tester, 'Import'), isFalse);
    await type(tester, 'multisig_txid', 'abc');
    await tap(tester, button('Import'));
    expect(find.text('Invalid transaction ID format'), findsOneWidget);
    await modernShot('multisig_import_txid');
  });

  testWidgets('Import PSBT records the signature of the file', (tester) async {
    final picker = FakeFilePicker.install();
    final directory = Directory.systemTemp.createTempSync('modern-multisig-');
    addTearDown(() => directory.deleteSync(recursive: true));
    picker.pick = File('${directory.path}/anna.json')
      ..writeAsStringSync(
        jsonEncode({
          'transaction_id': 'A41F',
          'psbt': 'signed-by-anna',
          'is_signed': true,
          'key_owner': 'Anna',
          'exported_at': '2026-12-20T10:00:00Z',
        }),
      );
    await show(tester);
    await tap(tester, find.text('Import PSBT'));
    await tapFile(tester, key('multisig_import_file'), find.text('anna.json'));
    await tap(tester, button('Import'));
    expect(find.text('Please select a file and choose a group'), findsOneWidget);
    await tap(tester, key('multisig_import_group'));
    await tap(tester, find.text('Family (2 of 3)'));
    expect(find.text('Please select a file and choose a group'), findsNothing);
    await modernShot('multisig_import_psbt');
    await tap(tester, button('Import'));
    expect(fakes.store.rows['A41F']!.keyPsbts.where((key) => key.isSigned), hasLength(2));
    expect(key('multisig_import_psbt_panel'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a right click on a row has its actions', (tester) async {
    await show(tester);
    await tester.tap(transaction('A41F'), buttons: kSecondaryButton);
    await settle(tester);
    expect(find.text('Void Draft'), findsOneWidget);
    await tap(tester, find.text('Sign'));
    expect(key('multisig_sign_panel'), findsOneWidget);
  });

  for (final (name, size, phone) in [
    ('wide', const Size(1920, 1080), false),
    ('narrow', const Size(760, 900), false),
    ('phone', const Size(390, 844), true),
  ]) {
    testWidgets('$name shows the lounge and its panels with no overflow', (tester) async {
      await show(tester, size: size, phone: phone, dark: name == 'narrow');
      await modernShot('multisig_$name');
      await tap(tester, transaction('A41F'));
      await modernShot('multisig_${name}_transaction');
      await tap(tester, button('Sign'));
      await modernShot('multisig_${name}_sign');
      expect(tester.takeException(), isNull);
    });
  }
}
