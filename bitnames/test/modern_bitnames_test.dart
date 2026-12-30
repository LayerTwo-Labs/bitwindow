import 'package:bitnames/pages/tabs/reserve_register_page.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitnames/widgets/modern_bitnames.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import '../../sail_ui/test/modern_harness.dart';
import 'mocks/rpc_mock_sidechain.dart';
import 'test_utils.dart';

const _json = '{"email":"hi@coffeeshop.com"}';

BitnameEntry _name(String name, {int? postage, String? commitment, String? seqId}) => BitnameEntry(
  hash: bitnameHash(name),
  plaintextName: name,
  details: BitnameDetails(
    seqId: seqId ?? '7',
    commitment: commitment,
    socketAddrV4: commitment == null ? null : '203.0.113.7:6002',
    encryptionPubkey: commitment == null ? null : 'enc1${'q' * 58}',
    paymailFeeSats: postage,
  ),
);

final _alice = _name('alice', postage: 1000, commitment: 'c' * 64);
final _shop = _name('coffeeshop', postage: 200);

BitnamesUTXO _coin(BitnameEntry entry) => BitnamesUTXO.fromJson({
  'outpoint': {
    'Regular': {'txid': '1' * 64, 'vout': 0},
  },
  'output': {
    'address': '3xWk7dEoLfqPbR9h',
    'content': {'BitName': entry.hash},
  },
});

class _RPC extends MockBitnamesRPC {
  String? listError;
  final reserved = <String>[];
  final registered = <(String, BitNameData?)>[];
  final read = <String>[];
  String? registerError;

  @override
  Future<List<BitnameEntry>> listBitNames() async {
    if (listError case final error?) {
      throw Exception(error);
    }
    return [_alice, _shop, _name('satoshi'), _name('bo')];
  }

  @override
  Future<List<SidechainUTXO>> listUTXOs() async => [_coin(_alice), _coin(_shop)];

  @override
  Future<String> getNewEncryptionKey() async => 'enc1${'w' * 58}';

  @override
  Future<String> getNewVerifyingKey() async => 'ver1${'z' * 58}';

  @override
  Future<String> reserveBitName(String name) async {
    reserved.add(name);
    return 'f' * 64;
  }

  @override
  Future<String> registerBitName(String plainName, BitNameData? data) async {
    if (registerError case final error?) {
      throw Exception(error);
    }
    registered.add((plainName, data));
    return 'e' * 64;
  }

  @override
  Future<ReadCommitmentResult> readCommitment(String address) async {
    read.add(address);
    if (address.startsWith('bad')) {
      throw Exception('no server');
    }
    return ReadCommitmentResult(dataJson: _json, commitment: '9f86${'0' * 56}0a08', socketAddrV4: '203.0.113.7:6002');
  }

  @override
  Future<ResolveCommitResult> resolveCommit(String bitname) async =>
      ResolveCommitResult(commitment: 'c' * 64, dataJson: _json, matches: true);
}

void main() {
  late _RPC rpc;
  late BitnamesProvider provider;
  late FakeChainNavigator navigator;

  setUpAll(loadModernFonts);

  setUp(() async {
    await GetIt.I.reset();
    await registerTestDependencies();
    rpc = _RPC();
    navigator = FakeChainNavigator();
    GetIt.I.registerSingleton<BitnamesRPC>(rpc);
    GetIt.I.registerSingleton<SidechainRPC>(MockSidechainRPC());
    GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
    GetIt.I.registerSingleton<ChainNavigator>(navigator);
  });

  tearDown(() async {
    provider.dispose();
    await GetIt.I.reset();
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    provider = BitnamesProvider();
    GetIt.I.registerSingleton<BitnamesProvider>(provider);
    await pumpModern(tester, const BitnamesTabPage(), size: size, phone: phone, dark: dark, shell: true);
    await tester.pumpAndSettle();
  }

  Finder field(String label) =>
      find.descendant(of: find.widgetWithText(ModernField, label), matching: find.byType(EditableText));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openForm(WidgetTester tester) => tap(
    tester,
    find.descendant(of: find.widgetWithText(ModernAction, 'Register'), matching: find.byType(SailTappable)),
  );

  Finder button(String label) => find.widgetWithText(ModernButton, label);

  testWidgets('shows the names of the wallet with their postage, and all names', (tester) async {
    await open(tester);
    expect(find.text('alice'), findsOneWidget);
    expect(find.text('satoshi'), findsOneWidget);
    expect(find.text('1 000 sats'), findsOneWidget);
    expect(find.text(shortId(_shop.hash)), findsOneWidget);

    await tap(
      tester,
      find.descendant(of: find.widgetWithText(ModernAction, 'Messaging'), matching: find.byType(SailTappable)),
    );
    expect(navigator.tabs, ['BitnamesMessagingRoute']);
  });

  testWidgets('one search filters both lists', (tester) async {
    await open(tester);
    await tap(tester, find.byKey(const ValueKey('tool_search')));
    await tester.enterText(find.byType(EditableText), 'satoshi');
    await tester.pumpAndSettle();
    expect(find.text('No BitNames match your search'), findsOneWidget);
    expect(find.widgetWithText(ModernRow, 'satoshi'), findsOneWidget);
    expect(find.widgetWithText(ModernRow, 'alice'), findsNothing);
  });

  testWidgets('shows the read error, and Retry reads again', (tester) async {
    rpc.listError = 'offline';
    await open(tester);
    expect(find.text('Could not load BitNames: offline'), findsNWidgets(2));
    rpc.listError = null;
    await tap(tester, find.text('Retry').first);
    expect(find.textContaining('offline'), findsNothing);
    expect(find.text('alice'), findsOneWidget);
  });

  testWidgets('reserves a name', (tester) async {
    await open(tester);
    await openForm(tester);
    await tap(tester, find.byKey(const ValueKey('pill_Reserve')));
    await tap(tester, button('Reserve'));
    expect(find.text('Name cannot be empty'), findsOneWidget);

    await tester.enterText(field('Name'), 'tickets');
    await tester.pumpAndSettle();
    expect(find.text('Name cannot be empty'), findsNothing);
    expect(find.text('Not registered'), findsOneWidget);
    await tester.enterText(field('Name'), 'satoshi');
    await tester.pumpAndSettle();
    expect(find.text('Registered'), findsOneWidget);

    await tester.enterText(field('Name'), 'tickets');
    await tap(tester, button('Reserve'));
    expect(rpc.reserved, ['tickets']);
    expect(GetIt.I.get<NotificationProvider>().history.first.content, contains('"tickets" reserved'));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('looks a domain up, and registers the name with its record and keys', (tester) async {
    await open(tester);
    await openForm(tester);
    await tester.enterText(field('Name'), 'tickets');
    await tester.enterText(field('Domain'), 'bad.com');
    await tap(tester, find.bySemanticsLabel('Get IP Addresses'));
    expect(find.text('No server'), findsOneWidget);

    await tester.enterText(field('Domain'), 'example.com');
    await tap(tester, find.bySemanticsLabel('Get IP Addresses'));
    expect(rpc.read.last, 'example.com:6002');
    expect(find.text('No server'), findsNothing);
    expect(find.text('203.0.113.7:6002'), findsWidgets);
    await tap(tester, find.text('9f86…0a08'));
    expect(find.text(_json), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('modern_panel_back')));

    await tester.enterText(field('Postage in sats'), 'many');
    await tap(tester, find.text('Private Messages'));
    expect(find.text('enc1${'w' * 58}'), findsOneWidget);
    await tap(tester, find.text('Publish the Key'));
    await tap(tester, find.byKey(const ValueKey('modern_panel_back')));
    expect(find.text('On'), findsOneWidget);

    await tap(tester, button('Register'));
    expect(rpc.registered, isEmpty);
    expect(find.text('Paymail fee must be a whole number of sats, and zero or more'), findsOneWidget);

    await tester.enterText(field('Postage in sats'), '200');
    await tap(tester, button('Register'));
    final (name, data) = rpc.registered.single;
    expect(name, 'tickets');
    expect(data!.commitment, '9f86${'0' * 56}0a08');
    expect(data.socketAddrV4, '203.0.113.7:6002');
    expect(data.paymailFeeSats, 200);
    expect(data.encryptionPubkey, 'enc1${'w' * 58}');
    expect(data.signingPubkey, isNull);
    expect(find.text('On'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('shows why the register failed', (tester) async {
    rpc.registerError = 'name is taken';
    await open(tester);
    await openForm(tester);
    await tap(tester, button('Register'));
    expect(find.text('Name cannot be empty'), findsOneWidget);
    await tester.enterText(field('Name'), 'tickets');
    await tap(tester, button('Register'));
    expect(find.text('Name is taken'), findsOneWidget);
  });

  testWidgets('the help of the form keeps each text', (tester) async {
    await open(tester);
    await openForm(tester);
    await tap(tester, find.byKey(const ValueKey('modern_panel_menu')));
    await tap(tester, find.text('Help'));
    expect(find.text(postageHelp), findsOneWidget);
    expect(find.textContaining(domainHelp), findsOneWidget);
    expect(find.textContaining(domainReadHelp), findsOneWidget);
    expect(find.text(addressHelp), findsOneWidget);
  });

  testWidgets('a name opens its details, and a tap copies a field', (tester) async {
    final copied = watchClipboard(tester);
    await open(tester);
    await tap(tester, find.text('alice').first);
    expect(find.text(_json), findsOneWidget);
    expect(find.text('This data hashes to the commitment on the chain.'), findsOneWidget);
    await tap(tester, find.text(_alice.hash));
    expect(copied, [_alice.hash]);
    await tester.pump(const Duration(seconds: 10));
  });

  for (final MapEntry(key: end, value: window) in modernWindows.entries) {
    testWidgets('fits a $end window', (tester) async {
      await open(tester, size: window.size, phone: window.phone, dark: window.dark);
      await modernShot('names_$end');
      await openForm(tester);
      await tester.enterText(field('Name'), 'tickets');
      await tester.enterText(field('Domain'), 'example.com');
      await tap(tester, find.bySemanticsLabel('Get IP Addresses'));
      await tester.enterText(field('Postage in sats'), '200');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await modernShot('names_register_$end');
      await tap(tester, find.text('Private Messages'));
      await modernShot('names_key_$end');
      await tap(tester, find.byKey(const ValueKey('modern_panel_back')));
      await tap(tester, find.byKey(const ValueKey('pill_Reserve')));
      await modernShot('names_reserve_$end');
      await tap(tester, find.byKey(const ValueKey('modern_panel_close')));
      await tap(tester, find.text('alice').first);
      await modernShot('names_details_$end');
      expect(find.text('1 000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
