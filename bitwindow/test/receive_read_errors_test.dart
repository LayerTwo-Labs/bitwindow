import 'package:bitwindow/widgets/regtest_wallet_warning.dart';
import 'package:bitwindow/pages/wallet/wallet_receive.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/hd_wallet_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

const _address = 'bcrt1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
const _taproot = 'bcrt1p4h2x9uqcy0mfe6l2u3e6fq7lpgkw4x4zjggx0whqdn9h9kxr8ttqfc6l3c';

List<ReceiveAddress> _rows() => [
  ReceiveAddress(address: _address, derivationPath: "m/84'/1'/0'/0/12", label: 'Invoice 42'),
  ReceiveAddress(
    address: _taproot,
    derivationPath: "m/86'/1'/0'/0/3",
    currentBalanceSat: Int64(123456789),
  ),
];

class _FakeBitwindow extends ChangeNotifier implements BitwindowRPC {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAddressBook extends ChangeNotifier implements AddressBookProvider {
  @override
  String receiveLabel(String address) => '';

  @override
  List<AddressBookEntry> get receiveEntries => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHDWallet extends ChangeNotifier implements HDWalletProvider {
  @override
  bool get isInitialized => true;

  @override
  String get bip47PaymentCode => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransactions extends ChangeNotifier implements TransactionProvider {
  @override
  String address = '';

  @override
  String addressDerivationPath = '';

  @override
  String? addressError;

  @override
  String? issueError;

  @override
  String? error;

  @override
  List<wmpb.AddressType> get addressTypes => const [wmpb.AddressType.ADDRESS_TYPE_SEGWIT];

  @override
  wmpb.AddressType get addressType => wmpb.AddressType.ADDRESS_TYPE_SEGWIT;

  @override
  List<ReceiveAddress> receiveAddresses = [];

  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWalletReader extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'wallet-1';

  @override
  WalletData? activeWallet;

  @override
  bool get isWalletLocked => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestratorWallet implements OrchestratorWalletRPC {
  @override
  Future<wmpb.GetNewAddressResponse> getNewAddress(String walletId, {wmpb.AddressType? addressType}) async =>
      wmpb.GetNewAddressResponse(address: _address);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  @override
  OrchestratorWalletRPC wallet = _FakeOrchestratorWallet();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  String currentNetworkOptionId = 'regtest';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _code =
    'PM8TJTLJbPRGxSbc8EJi42Wrr6QbNSaSSVJ5Y3E4pbCYiTHUskHg13935Ubb7q8tx9GVbh2UuRnBc3WSyJHhUrw8KhprKnn9eDznYGieTzFcwQRya4GA';

WalletData _wallet({String code = '', String name = 'wallet', String mnemonic = ''}) => WalletData(
  version: 1,
  master: MasterWallet(mnemonic: mnemonic, seedHex: '', masterKey: '', chainCode: ''),
  l1: L1Wallet(mnemonic: ''),
  sidechains: const [],
  id: 'wallet-1',
  name: name,
  gradient: WalletGradient.fromWalletId('wallet-1'),
  createdAt: DateTime(2026),
  walletType: BinaryType.BINARY_TYPE_BITCOIND,
  bip47PaymentCode: code,
);

Future<_FakeTransactions> _pumpReceiveTab(
  WidgetTester tester, {
  _FakeWalletReader? reader,
  SailThemeStyle? style,
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_REGTEST,
}) async {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await GetIt.I.reset();
  });
  final transactions = _FakeTransactions();
  GetIt.I.registerSingleton<BitwindowRPC>(_FakeBitwindow());
  GetIt.I.registerSingleton<AddressBookProvider>(_FakeAddressBook());
  GetIt.I.registerSingleton<HDWalletProvider>(_FakeHDWallet());
  GetIt.I.registerSingleton<TransactionProvider>(transactions);
  GetIt.I.registerSingleton<WalletReaderProvider>(reader ?? _FakeWalletReader());
  GetIt.I.registerSingleton<BitcoinConfProvider>(_FakeConf()..network = network);
  GetIt.I.registerSingleton<OrchestratorRPC>(_FakeOrchestrator());

  await tester.pumpSailPage(const ReceiveTab(), style: style);
  await tester.pump();
  return transactions;
}

void main() {
  setUp(() async {
    await GetIt.I.reset();
  });

  testWidgets('a failed address read shows on the address strip in place of the loading hint', (tester) async {
    final transactions = await _pumpReceiveTab(tester);
    transactions
      ..addressError = 'no chain source'
      ..notifyListeners();
    await tester.pump();

    final strip = find.byType(ReceiveAddressStrip);
    expect(
      find.descendant(of: strip, matching: find.text('Could not get a receive address: no chain source')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: strip, matching: find.text('Waiting for enforcer to start and wallet to sync..')),
      findsNothing,
    );
    expect(find.text('Generate new address'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed address read keeps the last address beside the error', (tester) async {
    final transactions = await _pumpReceiveTab(tester);
    transactions
      ..address = _address
      ..addressError = 'connection refused'
      ..notifyListeners();
    await tester.pump();

    expect(find.text('Could not get a receive address: connection refused'), findsOneWidget);
    expect(find.text('Generate new address'), findsNothing);
  });

  testWidgets('a refused new address names the refused step beside the shown address', (tester) async {
    final transactions = await _pumpReceiveTab(tester);
    transactions
      ..address = _address
      ..issueError = 'the last 20 addresses are unused, use one of them first'
      ..notifyListeners();
    await tester.pump();

    final strip = find.byType(ReceiveAddressStrip);
    expect(
      find.descendant(
        of: strip,
        matching: find.text('Could not make a new address: the last 20 addresses are unused, use one of them first'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Could not get a receive address'), findsNothing);
    expect(find.descendant(of: strip, matching: find.text(_address)), findsOneWidget);
  });

  testWidgets('a failed wallet read does not call the shown address never used', (tester) async {
    final transactions = await _pumpReceiveTab(tester);
    transactions
      ..address = _address
      ..addressDerivationPath = "m/84'/1'/0'/0/12"
      ..receiveAddresses = _rows()
      ..notifyListeners();
    await tester.pump();
    final strip = find.byType(ReceiveAddressStrip);
    expect(find.descendant(of: strip, matching: find.text("m/84'/1'/0'/0/12 \u00b7 never used")), findsOneWidget);

    transactions
      ..error = 'esplora GET /blocks/tip/height: 503'
      ..notifyListeners();
    await tester.pump();

    expect(find.descendant(of: strip, matching: find.textContaining('never used')), findsNothing);
    expect(find.descendant(of: strip, matching: find.text("m/84'/1'/0'/0/12")), findsOneWidget);
  });

  testWidgets('a failed wallet read shows on the address table in place of the skeleton', (tester) async {
    final transactions = await _pumpReceiveTab(tester);
    transactions
      ..error = 'bitcoind is down'
      ..notifyListeners();
    await tester.pump();

    final card = find.widgetWithText(WalletTableCard, 'Addresses');
    expect(
      find.descendant(of: card, matching: find.text('Could not read the wallet: bitcoind is down')),
      findsOneWidget,
    );
    final skeleton = tester.widget<SailSkeletonizer>(
      find.descendant(of: card, matching: find.byType(SailSkeletonizer)),
    );
    expect(skeleton.enabled, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a read that works again clears both errors', (tester) async {
    final transactions = await _pumpReceiveTab(tester);
    transactions
      ..addressError = 'no chain source'
      ..error = 'bitcoind is down'
      ..notifyListeners();
    await tester.pump();
    transactions
      ..addressError = null
      ..error = null
      ..address = _address
      ..notifyListeners();
    await tester.pump();

    expect(find.textContaining('Could not'), findsNothing);
  });

  testWidgets('the address table fits at 1024 wide with a Taproot address', (tester) async {
    await loadBundledFonts();
    final transactions = await _pumpReceiveTab(tester, style: SailThemeStyle.bitwindowV2);
    await tester.binding.setSurfaceSize(const Size(1024, 700));
    transactions
      ..address = _address
      ..receiveAddresses = _rows()
      ..notifyListeners();
    await tester.pumpAndSettle();

    final card = find.widgetWithText(WalletTableCard, 'Addresses');
    final sideways = find
        .descendant(of: card, matching: find.byType(Scrollable))
        .evaluate()
        .map((e) => (e as StatefulElement).state as ScrollableState)
        .where((s) => s.position.axis == Axis.horizontal);
    expect(sideways, isNotEmpty);
    for (final scrollable in sideways) {
      expect(scrollable.position.maxScrollExtent, 0);
    }
    final cardBox = tester.getRect(card);
    final balance = tester.getRect(find.descendant(of: card, matching: find.text('Balance')));
    expect(balance.right, lessThanOrEqualTo(cardBox.right));
    expect(find.descendant(of: card, matching: find.text('Invoice 42')), findsOneWidget);
    for (final address in [_address, _taproot].map(displayAddress)) {
      final shown = find.descendant(
        of: card,
        matching: find.byWidgetPredicate((w) {
          final text = w is Text ? w.data ?? '' : '';
          final cut = text.indexOf('…');
          return text == address ||
              (cut >= 4 && address.startsWith(text.substring(0, cut)) && address.endsWith(text.substring(cut + 1)));
        }),
      );
      expect(shown, findsOneWidget, reason: 'both ends of $address stay visible');
      final text = tester.widget<Text>(shown).data!;
      if (text != address) {
        expect(text.length - text.indexOf('…') - 1, greaterThanOrEqualTo(4));
      }
      expect(tester.getRect(shown).right, lessThanOrEqualTo(balance.left));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a search with no match says that no address matches', (tester) async {
    final transactions = await _pumpReceiveTab(tester);
    transactions
      ..address = _address
      ..receiveAddresses = _rows()
      ..notifyListeners();
    await tester.pump();

    await tester.enterText(
      find.descendant(of: find.byType(WalletSearchField), matching: find.byType(EditableText)),
      'no such address',
    );
    await tester.pump();

    expect(find.text('No addresses match'), findsOneWidget);
    expect(find.text('No receive addresses yet'), findsNothing);
  });

  testWidgets('Copy of a request with an amount names the payment request', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final transactions = await _pumpReceiveTab(tester);
    transactions
      ..address = _address
      ..notifyListeners();
    await tester.pump();
    final model = tester.widget<ReceiveAddressStrip>(find.byType(ReceiveAddressStrip)).model;
    model.amountController.text = '0.1';
    await tester.pump();

    await tester.tap(find.widgetWithText(SailButton, 'Copy'));
    await tester.pump();

    expect(copied, ['bitcoin:$_address?amount=0.1']);
    expect(find.text('Payment request copied to clipboard'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
  testWidgets('a wallet with no BIP47 code shows no payment code line', (tester) async {
    final transactions = await _pumpReceiveTab(tester, reader: _FakeWalletReader()..activeWallet = _wallet());
    transactions
      ..address = _address
      ..notifyListeners();
    await tester.pump();

    final strip = find.byType(ReceiveAddressStrip);
    expect(find.descendant(of: strip, matching: find.text('BIP47 payment code')), findsNothing);
    expect(find.descendant(of: strip, matching: find.text('Waiting for wallet to sync..')), findsNothing);
  });

  testWidgets('the payment code line waits for the wallet, then shows its code', (tester) async {
    final reader = _FakeWalletReader();
    final transactions = await _pumpReceiveTab(tester, reader: reader);
    transactions
      ..address = _address
      ..notifyListeners();
    await tester.pump();
    final strip = find.byType(ReceiveAddressStrip);
    expect(find.descendant(of: strip, matching: find.text('Waiting for wallet to sync..')), findsOneWidget);

    reader
      ..activeWallet = _wallet(code: _code)
      ..notifyListeners();
    await tester.pump();

    expect(find.descendant(of: strip, matching: find.text('BIP47 payment code')), findsOneWidget);
    expect(find.descendant(of: strip, matching: find.text('Waiting for wallet to sync..')), findsNothing);
  });

  testWidgets('on a phone the payment code card names a BIP47 payment code', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    await _pumpReceiveTab(tester, reader: _FakeWalletReader()..activeWallet = _wallet(code: _code));

    expect(find.text('Your BIP47 payment code'), findsOneWidget);
    expect(find.textContaining('v3'), findsNothing);
  });

  testWidgets('on a phone a wallet with no BIP47 code shows no payment code card', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    await _pumpReceiveTab(tester, reader: _FakeWalletReader()..activeWallet = _wallet());

    expect(find.byType(PaymentCodeField), findsNothing);
  });

  group('the public regtest wallet', () {
    const warning =
        "Do not send real money to 'Regtest Wallet' as its keys are known! Generate your own wallet instead!";
    for (final (network, mnemonic, shown) in [
      (BitcoinNetwork.BITCOIN_NETWORK_MAINNET, regtestWalletMnemonic, true),
      (BitcoinNetwork.BITCOIN_NETWORK_ECASH, regtestWalletMnemonic, true),
      (BitcoinNetwork.BITCOIN_NETWORK_REGTEST, regtestWalletMnemonic, false),
      (BitcoinNetwork.BITCOIN_NETWORK_MAINNET, 'abandon abandon abandon', false),
    ]) {
      final seed = mnemonic == regtestWalletMnemonic ? 'the public seed' : 'another seed';
      testWidgets('${shown ? 'warns' : 'stays quiet'} for $seed on ${network.name}', (tester) async {
        await _pumpReceiveTab(
          tester,
          reader: _FakeWalletReader()..activeWallet = _wallet(name: regtestWalletName, mnemonic: mnemonic),
          network: network,
        );
        expect(find.text(warning), shown ? findsOneWidget : findsNothing);
      });
    }
  });
}
