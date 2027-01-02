import 'package:bitnames/pages/tabs/my_names_page.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitnames/providers/nickname_claims.dart';
import 'package:bitnames/widgets/modern_bitnames.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';
import 'package:sail_ui/shell/parent_chain_moves.dart';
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
    xpubkey: commitment == null ? null : 'xpub${'q' * 58}',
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

class _Moves extends ChangeNotifier implements ParentChainMoves {
  List<WaitingPeg> pegs = [];
  final pegged = <int>[];
  final paid = <(String, String)>[];

  @override
  List<WaitingPeg> waitingPegs(int slot, int maturity) => pegs;

  @override
  Future<void> peg(BuildContext context, int slot) async => pegged.add(slot);

  @override
  Future<void> payNickname(BuildContext context, {required String name, required String ownerAddress}) async =>
      paid.add((name, ownerAddress));
}

const _own = 'ownAddress1';

final _reservation = BitnamesUTXO.fromJson({
  'outpoint': {
    'Regular': {'txid': 'f' * 64, 'vout': 0},
  },
  'output': {
    'address': _own,
    'content': {'BitNameReservation': 'ab' * 32},
  },
});

class _RPC extends MockBitnamesRPC {
  String? listError;
  int availableSats = 0;
  String owner = 'mock_bitname_owner_address';
  List<BitnameEntry> others = [];

  @override
  Future<String> getBitNameOwner(String bitname) async => owner;
  bool reservationMined = false;
  final reserved = <String>[];
  final registered = <(String, BitNameData?)>[];
  final read = <String>[];
  String? registerError;

  @override
  Future<List<BitnameEntry>> listBitNames() async {
    if (listError case final error?) {
      throw Exception(error);
    }
    return [_alice, _shop, _name('satoshi'), _name('bo'), ...others];
  }

  @override
  Future<List<SidechainUTXO>> listUTXOs() async => [
    _coin(_alice),
    _coin(_shop),
    if (reservationMined) _reservation,
  ];

  @override
  Future<BalanceResponse> getBalance() async => BalanceResponse(totalSats: availableSats, availableSats: availableSats);

  @override
  Future<List<String>> getWalletAddresses() async => [_own];

  @override
  Future<String> getNewXpubkey() async => 'xpub${'w' * 58}';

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
  late NicknameClaims claims;
  late _Moves moves;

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
    moves = _Moves();
    GetIt.I.registerSingleton<ParentChainMoves>(moves);
  });

  tearDown(() async {
    claims.dispose();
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
    claims = NicknameClaims();
    GetIt.I.registerSingleton<NicknameClaims>(claims);
    await pumpModern(tester, const MyNamesTabPage(), size: size, phone: phone, dark: dark, shell: true);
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
      find.descendant(of: find.widgetWithText(ModernAction, 'PayMail'), matching: find.byType(SailTappable)),
    );
    expect(navigator.tabs, ['PaymailTabRoute']);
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
    await tap(tester, find.text('Private and Signed Messages'));
    expect(find.text('xpub${'w' * 58}'), findsOneWidget);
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
    expect(data.xpubkey, 'xpub${'w' * 58}');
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

  Future<void> openFind(WidgetTester tester, String name) async {
    await tap(
      tester,
      find.descendant(of: find.widgetWithText(ModernAction, 'Get nickname'), matching: find.byType(SailTappable)),
    );
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('nickname_name')), matching: find.byType(EditableText)),
      name,
    );
    await tester.pumpAndSettle();
  }

  group('the deposit step of a new nickname', () {
    testWidgets('none: an empty wallet asks for a peg', (tester) async {
      await open(tester);
      await openFind(tester, 'tickets');
      expect(find.text('tickets is available'), findsOneWidget);
      expect(tester.widget<ModernFactRow>(find.widgetWithText(ModernFactRow, 'tickets is available')).positive, isTrue);
      expect(find.text('BitNames wallet is empty'), findsOneWidget);
      expect(
        find.text(
          'A nickname costs 2 000 sats. Peg ${activeTicker.symbol} from ${activeTicker.name} to BitNames first.',
        ),
        findsOneWidget,
      );
      await tap(tester, button('Peg ${activeTicker.symbol}'));
      expect(moves.pegged, [rpc.chain.slot]);
    });

    testWidgets('waiting: a peg to this wallet waits for its blocks', (tester) async {
      moves.pegs = [(txid: 'a' * 64, address: formatDepositAddress(_own, 3), sats: 50000, confirmations: 3)];
      await open(tester);
      await openFind(tester, 'tickets');
      expect(find.text('Waiting for your peg'), findsOneWidget);
      expect(tester.widget<ModernButton>(button('Get nickname')).onPressed, isNull);
    });

    testWidgets('a peg to another wallet does not count', (tester) async {
      moves.pegs = [(txid: 'a' * 64, address: formatDepositAddress('other', 3), sats: 50000, confirmations: 3)];
      await open(tester);
      await openFind(tester, 'tickets');
      expect(find.text('BitNames wallet is empty'), findsOneWidget);
    });

    testWidgets('ready: claims the name, then registers it after a block', (tester) async {
      rpc.availableSats = 5000;
      await open(tester);
      await openFind(tester, 'tickets');
      expect(find.text('1 000 sats'), findsWidgets);
      await tap(tester, find.byKey(const ValueKey('nickname_postage')));
      expect(find.text('Postage is the amount other people must pay you for sending you a message.'), findsOneWidget);
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('nickname_postage_field')), matching: find.byType(EditableText)),
        '250',
      );
      await tap(tester, button('Done'));
      await tap(tester, button('Get nickname'));
      expect(rpc.reserved, ['tickets']);
      expect(find.text('Registering tickets'), findsOneWidget);
      expect(find.text('0 of 2 confirmations'), findsOneWidget);
      await tap(tester, find.text('Why is this taking time?'));
      expect(
        find.text('Your wallet handles both steps automatically, so you do not need to do anything.'),
        findsOneWidget,
      );
      await tap(tester, find.byKey(const ValueKey('modern_panel_back')));

      rpc.reservationMined = true;
      await provider.fetch();
      await tester.pumpAndSettle();
      expect(rpc.registered.single.$1, 'tickets');
      expect(rpc.registered.single.$2?.paymailFeeSats, 250);
      expect(find.text('1 of 2 confirmations'), findsOneWidget);
      expect(find.byKey(const ValueKey('claim_tickets')), findsOneWidget);
    });
  });

  testWidgets('an older reservation still registers after another wallet takes the name', (tester) async {
    rpc.availableSats = 5000;
    await open(tester);
    await openFind(tester, 'tickets');
    await tap(tester, button('Get nickname'));
    rpc.others = [_name('tickets')];
    rpc.reservationMined = true;
    await provider.fetch();
    await tester.pumpAndSettle();
    expect(rpc.registered.single.$1, 'tickets');
    expect(find.text('tickets is taken'), findsOneWidget);
  });

  testWidgets('a refused registration of a taken name is a lost claim', (tester) async {
    rpc.availableSats = 5000;
    await open(tester);
    await openFind(tester, 'tickets');
    await tap(tester, button('Get nickname'));
    rpc
      ..others = [_name('tickets')]
      ..reservationMined = true
      ..registerError = 'newer reservation';
    await provider.fetch();
    await tester.pumpAndSettle();
    expect(claims.claims.single.lost, isTrue);
    expect(find.text('Claim lost'), findsWidgets);
    expect(claims.error, isNull);
  });

  testWidgets('a name of the chain is taken, and one of the wallet is yours', (tester) async {
    await open(tester);
    await openFind(tester, 'satoshi');
    expect(find.text('satoshi is taken'), findsOneWidget);
    await tap(tester, button('Send message'));
    expect(navigator.tabs, ['PaymailTabRoute']);
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('nickname_name')), matching: find.byType(EditableText)),
      'alice',
    );
    await tester.pumpAndSettle();
    expect(find.text('alice is yours'), findsOneWidget);
  });

  testWidgets('pays the name of another wallet from L1', (tester) async {
    await open(tester);
    await tap(tester, find.text('satoshi').first);
    expect(find.widgetWithText(ModernButton, 'Send message'), findsOneWidget);
    await tap(tester, button('Pay with ${activeTicker.name}'));
    expect(moves.paid, [('satoshi', 'mock_bitname_owner_address')]);
    rpc.owner = 'newOwner';
    await tap(tester, button('Pay with ${activeTicker.name}'));
    expect(moves.paid.last, ('satoshi', 'newOwner'), reason: 'each pay reads the owner again');
  });

  testWidgets('a name of the wallet has no pay button', (tester) async {
    await open(tester);
    await tap(tester, find.text('alice').first);
    expect(button('Pay with ${activeTicker.name}'), findsNothing);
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
      await tap(tester, find.text('Private and Signed Messages'));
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
