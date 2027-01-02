import 'dart:async';
import 'dart:convert';

import 'package:bitwindow/models/chat_models.dart';
import 'package:bitwindow/pages/chat_page.dart';
import 'package:bitwindow/providers/chat_provider.dart';
import 'package:bitwindow/providers/nickname_payments.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:thirds/blake3.dart';

import 'modern_harness.dart';
import 'modern_page.dart';
import 'test_utils.dart';

String _hash(String name) => blake3Hex(utf8.encode(name));

BitnameEntry _entry(String name, {bool key = true}) => BitnameEntry(
  hash: _hash(name),
  plaintextName: name,
  details: BitnameDetails(seqId: '1', xpubkey: key ? 'key-$name' : null, paymailFeeSats: 200),
);

ChatContact _contact(String name, int postage) => ChatContact(
  id: _hash(name),
  name: _hash(name),
  plaintextName: name,
  encryptionPubkey: 'key-$name',
  address: 'addr-$name',
  paymailFeeSats: postage,
);

ChatMessage _message(String content, String contact, int minute, {bool own = false, bool pending = false}) =>
    ChatMessage(
      id: content,
      content: content,
      senderPubkey: own ? 'key-alice' : 'key-$contact',
      recipientPubkey: own ? 'key-$contact' : 'key-alice',
      timestamp: DateTime(2026, 11, 12, 9, minute),
      isOutgoing: own,
      isPending: pending,
      valueSats: own ? 200 : null,
    );

class _Chat extends ChangeNotifier implements ChatProvider {
  @override
  List<BitnameEntry> allBitNames = [_entry('alice'), _entry('shop'), _entry('carol'), _entry('nokey', key: false)];
  @override
  List<BitnameEntry> myIdentities = [_entry('alice'), _entry('shop')];
  @override
  BitnameEntry? selectedIdentity = _entry('alice');
  @override
  bool hasSufficientBalance = true;
  @override
  List<ChatContact> contacts = [_contact('coffeeshop', 200), _contact('satoshi', 1000)];
  @override
  ChatContact? selectedContact;
  @override
  bool isSending = false;
  @override
  bool isClaiming = false;
  @override
  String? error;
  @override
  String? sendError;
  @override
  List<StatusMessage> statusMessages = [];
  @override
  int walletChange = 0;
  @override
  String? get claimingStatus => null;

  final calls = <String>[];
  final _messages = {
    'coffeeshop': [
      _message('Are you open today?', 'coffeeshop', 2, own: true),
      _message('See you at noon.', 'coffeeshop', 12),
    ],
    'satoshi': [_message('Hello', 'satoshi', 14, own: true, pending: true)],
  };

  @override
  List<ChatMessage> get currentConversation => _messages[selectedContact?.plaintextName] ?? [];
  @override
  ChatMessage? lastMessage(ChatContact contact) => _messages[contact.plaintextName]?.last;
  @override
  int unreadCount(String contactId) => contactId == _hash('coffeeshop') && !calls.contains('open coffeeshop') ? 1 : 0;
  @override
  int get postageSats => selectedContact?.paymailFeeSats ?? 1000;
  @override
  int get messageCostSats => postageSats + ChatProvider.networkFeeSats;
  @override
  void startPolling() {}
  @override
  void stopPolling() {}

  void change(void Function() action) {
    action();
    notifyListeners();
  }

  @override
  void selectContact(ChatContact contact) => change(() {
    selectedContact = contact;
    calls.add('open ${contact.plaintextName}');
  });
  @override
  void clearSelectedContact() => change(() {
    calls.add('close ${selectedContact?.plaintextName}');
    selectedContact = null;
  });
  @override
  void selectIdentity(BitnameEntry identity) => change(() => selectedIdentity = identity);
  @override
  Future<void> saveNameMapping(String plaintextName) async => calls.add('map $plaintextName');
  @override
  Future<void> addContactFromEntry(BitnameEntry entry, {String? plaintextName}) async =>
      calls.add('add ${entry.plaintextName} $plaintextName');
  @override
  Future<String?> claimIdentity(String plaintextName) async {
    calls.add('claim $plaintextName');
    return 'txid';
  }

  @override
  Future<String?> sendMessage(String content) async {
    calls.add('send $content');
    return sendError == null ? 'txid' : null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PaidRpc extends MockBitnamesRPC {
  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async => [
    {
      'outpoint': {'Deposit': '${'b' * 64}:1'},
      'output': {
        'output': {
          'address': 'mock_bitname_owner_address',
          'content': {'BitcoinSats': 7000},
        },
        'inpoint': {
          'Regular': {'txid': 'c' * 64, 'vin': 0},
        },
      },
    },
  ];

  @override
  Future<List<SidechainUTXO>> listUTXOs() async => [
    SidechainUTXO(
      outpoint: '${'a' * 64}:0',
      address: 'mock_bitname_owner_address',
      valueSats: 5000,
      type: OutpointType.deposit,
    ),
  ];
}

class _L1 implements OrchestratorRPC {
  final calls = <String>[];

  @override
  Future<CoreRawCallResponse> coreRawCall(String method, {String? paramsJson, String? wallet}) async {
    calls.add('$method $paramsJson');
    return CoreRawCallResponse(resultJson: jsonEncode({'confirmations': 11, 'blocktime': 1798880000}));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Chat chat;
  late MockBitnamesRPC rpc;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    chat = _Chat();
    rpc = MockBitnamesRPC()..setConnected(true);
    if (GetIt.I.isRegistered<BitnamesRPC>()) {
      GetIt.I.unregister<BitnamesRPC>();
    }
    GetIt.I
      ..registerSingleton<BitnamesRPC>(rpc)
      ..registerSingleton<ChatProvider>(chat);
  });

  Future<void> show(WidgetTester tester, {Size size = modernDesktop, bool phone = false, bool dark = false}) async {
    await pumpModernPage(tester, const ChatPage(), size: size, phone: phone, dark: dark);
    await settleModern(tester);
  }

  Finder input(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));
  Finder button(String label) => find.widgetWithText(ModernButton, label);

  testWidgets('a row shows the last message, the unread count and a wait', (tester) async {
    await show(tester);
    expect(find.text('See you at noon.'), findsOneWidget);
    expect(find.text('1 unread'), findsOneWidget);
    expect(find.text('Waiting for a block'), findsOneWidget);
    expect(find.text('1 000 ${activeTicker.subunit}'), findsOneWidget);
  });

  testWidgets('a chat opens beside the list, sends, and closes in the provider', (tester) async {
    await show(tester);
    await tapModern(tester, find.text('coffeeshop'));
    expect(find.text('Are you open today?'), findsOneWidget);
    expect(find.text('Postage, Which They Keep'), findsOneWidget);
    expect(tester.widget<ModernButton>(button('Send · 300 ${activeTicker.subunit}')).onPressed, isNull);

    await tester.enterText(input('chat_message'), 'Thanks');
    await settleModern(tester);
    await tapModern(tester, button('Send · 300 ${activeTicker.subunit}'));
    expect(chat.calls, contains('send Thanks'));
    expect(tester.widget<TextField>(input('chat_message')).controller!.text, isEmpty);

    await tapModern(tester, find.text('satoshi'));
    expect(chat.selectedContact!.plaintextName, 'satoshi', reason: 'the old panel does not close the new chat');
    expect(find.textContaining('waiting for a block'), findsOneWidget);

    await tapModern(tester, find.byKey(const ValueKey('modern_panel_close')));
    expect(chat.calls.last, 'close satoshi');
  });

  testWidgets('an L1 payment to a name of the wallet shows in its own chat, with its blocks', (tester) async {
    final l1 = _L1();
    GetIt.I
      ..unregister<BitnamesRPC>()
      ..registerSingleton<BitnamesRPC>(_PaidRpc()..setConnected(true));
    if (GetIt.I.isRegistered<OrchestratorRPC>()) {
      GetIt.I.unregister<OrchestratorRPC>();
    }
    GetIt.I.registerSingleton<OrchestratorRPC>(l1);
    await show(tester);
    expect(l1.calls, ['getrawtransaction ["${'a' * 64}",true]', 'getrawtransaction ["${'b' * 64}",true]']);
    expect(find.text('${activeTicker.name} payments'), findsOneWidget);
    expect(find.text('Payment received'), findsOneWidget);
    await tapModern(tester, find.byKey(const ValueKey('chat_payments')));
    expect(find.text('5 000 ${activeTicker.subunit}'), findsOneWidget);
    expect(find.text('7 000 ${activeTicker.subunit}'), findsOneWidget, reason: 'a spent deposit stays in the chat');
    expect(find.text('Waiting (10 of 50 blocks)'), findsNWidgets(2));
    expect(find.text('You cannot reply because the payer is unknown.'), findsOneWidget);
  });

  test('a wallet change drops the payments that the old wallet still reads', () async {
    GetIt.I
      ..unregister<BitnamesRPC>()
      ..registerSingleton<BitnamesRPC>(_PaidRpc()..setConnected(true));
    final held = Completer<({int confirmations, DateTime? time})>();
    final payments = NicknamePayments(chat: chat, readL1Tx: (_) => held.future);
    addTearDown(payments.dispose);
    await pumpEventQueue();
    chat.change(() {
      chat.walletChange++;
      chat.myIdentities = [];
    });
    await pumpEventQueue();
    held.complete((confirmations: 60, time: null));
    await pumpEventQueue();
    expect(payments.payments, isEmpty);
  });

  testWidgets('a failed send keeps the text and shows why', (tester) async {
    await show(tester);
    await tapModern(tester, find.text('coffeeshop'));
    chat.sendError = 'Insufficient balance';
    await tester.enterText(input('chat_message'), 'Thanks');
    await settleModern(tester);
    await tapModern(tester, button('Send · 300 ${activeTicker.subunit}'));
    expect(tester.widget<TextField>(input('chat_message')).controller!.text, 'Thanks');
    expect(find.text('Insufficient balance'), findsOneWidget);
  });

  testWidgets('a wallet change clears the draft and the open chat', (tester) async {
    await show(tester);
    await tapModern(tester, find.text('coffeeshop'));
    await tester.enterText(input('chat_message'), 'Secret');
    chat.change(() {
      chat.walletChange++;
      chat.selectedContact = null;
    });
    await settleModern(tester);
    expect(find.text('Secret'), findsNothing);
    expect(find.text('Select a contact to start chatting'), findsOneWidget);
  });

  testWidgets('a chat selects the name it writes as', (tester) async {
    await show(tester);
    await tapModern(tester, find.text('coffeeshop'));
    await tapModern(tester, find.text('Chatting As'));
    await tester.enterText(input('identity_search'), 'none');
    await settleModern(tester);
    expect(find.text('No matching identities found'), findsOneWidget);
    await tester.enterText(input('identity_search'), 'shop');
    await settleModern(tester);
    await tapModern(tester, find.widgetWithText(ModernChoiceRow, 'shop'));
    expect(chat.selectedIdentity!.plaintextName, 'shop');
    expect(find.widgetWithText(ModernSumRow, 'shop'), findsOneWidget);
  });

  testWidgets('Add Contact finds a name by its hash and refuses a name without a key', (tester) async {
    await show(tester);
    await tapModern(tester, find.bySemanticsLabel('Add Contact').first);
    expect(tester.widget<ModernButton>(button('Add')).onPressed, isNull);
    await tapModern(tester, find.text('nokey'));
    expect(find.text('This BitName has no encryption key set - cannot chat'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));

    await tester.enterText(input('contact_search'), 'carol');
    await settleModern(tester);
    expect(find.text('1 BitName'), findsOneWidget);
    await modernShot('chat-add');
    await tapModern(tester, button('Add'));
    expect(chat.calls, ['map carol', 'add carol carol']);
    expect(button('Add'), findsNothing);
  });

  testWidgets('Register BitName claims the name, and no balance offers a deposit', (tester) async {
    await show(tester);
    await tapModern(tester, find.text('Register BitName'));
    await tester.enterText(input('bitname'), 'dave');
    await settleModern(tester);
    await modernShot('chat-register');
    await tapModern(tester, button('Register'));
    expect(chat.calls, ['claim dave']);

    chat.change(() {
      chat
        ..isClaiming = true
        ..statusMessages = [StatusMessage(id: 'claiming_dave', message: 'Reserving "dave"...')]
        ..error = 'Could not read pending paymail';
    });
    await settleModern(tester);
    expect(find.text('Reserving "dave"...'), findsOneWidget);
    expect(find.text('Could not read pending paymail'), findsOneWidget);
    await modernShot('chat-status');
    expect(tester.widget<ModernRow>(find.widgetWithText(ModernRow, 'Register BitName')).onTap, isNull);

    chat.change(() => chat.hasSufficientBalance = false);
    await settleModern(tester);
    expect(find.text('Register BitName'), findsNothing);
  });

  testWidgets('no contacts and no names say so', (tester) async {
    chat
      ..contacts = []
      ..myIdentities = [];
    await show(tester);
    expect(find.textContaining('No contacts yet'), findsOneWidget);
    expect(find.text('No BitNames owned'), findsOneWidget);
    await modernShot('chat-empty');
  });

  testWidgets('without BitNames the page tells what to do', (tester) async {
    rpc.setConnected(false);
    await show(tester);
    expect(find.text('BitNames II sidechain is not connected'), findsOneWidget);
    expect(find.bySemanticsLabel('Add Contact'), findsNothing);
    await modernShot('chat-off');
    rpc.setConnected(true);
    await settleModern(tester);
    expect(find.text('Chats'), findsOneWidget);
  });

  for (final MapEntry(key: name, value: look) in modernLooks.entries) {
    testWidgets('picture $name', (tester) async {
      await show(tester, size: look.size, phone: look.phone, dark: look.dark);
      await modernShot('chat-$name');
      expect(tester.takeException(), isNull);
      await tapModern(tester, find.text('coffeeshop'));
      await modernShot('chat-$name-panel');
      expect(tester.takeException(), isNull);
    });
  }
}
