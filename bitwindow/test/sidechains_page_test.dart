import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/sidechain_activation_management_page.dart';
import 'package:bitwindow/pages/sidechains/slot_list.dart';
import 'package:bitwindow/pages/sidechains/withdrawals_tab.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/fast_withdrawal_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'fake_sidechain_windows.dart';
import 'mocks/store_mock.dart';
import 'test_utils.dart';

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  String? get detectedDataDir => null;

  @override
  bool get networkSupportsSidechains => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sidechains extends ChangeNotifier implements SidechainProvider {
  @override
  List<SidechainOverview?> sidechains = List.filled(256, null);

  @override
  List<SidechainProposal> sidechainProposals = [];

  @override
  String? error;

  @override
  bool loaded = true;

  void addChain(int slot, String title, {List<WithdrawalBundle> withdrawals = const []}) {
    sidechains = List.of(sidechains);
    sidechains[slot] = SidechainOverview(
      ListSidechainsResponse_Sidechain(title: title, slot: slot, balanceSatoshi: Int64.ZERO),
      [],
      withdrawals,
    );
    notifyListeners();
  }

  @override
  Future<void> fetch() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallet extends ChangeNotifier implements WalletReaderProvider {
  @override
  List<WalletData> wallets = [];

  @override
  String? get activeWalletId => null;

  @override
  WalletData? get activeWallet => null;

  @override
  WalletData? get primaryWallet => null;

  @override
  String? resolveFundingWalletId(String? walletId) => null;

  @override
  List<WalletData> fundingWallets() => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletWriter extends ChangeNotifier implements WalletWriterProvider {
  @override
  Future<Map<String, dynamic>?> loadMasterStarter() async => null;

  @override
  Future<String?> getL1Starter() async => null;

  @override
  Future<String?> getSidechainStarter(int sidechainSlot) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Transactions implements TransactionProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Binaries extends BinaryProvider {
  final updated = <Binary>[];
  final downloaded = <Binary>[];

  // ignore: invalid_use_of_visible_for_testing_member
  _Binaries(List<Binary> binaries) : super.test(appDir: Directory.systemTemp, binaries: binaries);

  @override
  Future<void> update(Binary binary) async {
    updated.add(binary);
  }

  @override
  Future<void> download(Binary binary, {bool shouldUpdate = false}) async {
    downloaded.add(binary);
  }

  final stopped = <Binary>[];

  @override
  Future<void> stop(Binary binary, {bool skipDownstream = false}) async {
    stopped.add(binary);
  }
}

class _Downloads extends DownloadProvider {
  final progress = <BinaryType, DownloadProgress>{};

  _Downloads() : super(startTimer: false);

  @override
  DownloadProgress? statusFor(BinaryType binary) => progress[binary];
}

class _ThunderRPC extends MockThunderRPC {
  (double, double) wallet = (0, 0);

  @override
  Future<(double, double)> balance() async => wallet;
}

class _CoinShiftRPC extends MockCoinShiftRPC {
  (double, double) wallet = (0, 0);

  @override
  Future<(double, double)> balance() async => wallet;
}

class _Orchestrator implements OrchestratorRPC {
  final starts = <(String, bool)>[];
  final paths = <(String, String)>[];
  final statusAsks = <(String, bool)>[];
  BinaryStatusMsg binaryStatus = BinaryStatusMsg();

  @override
  Future<GetBinaryStatusResponse> getBinaryStatus(String name, {bool forceBackend = false}) async {
    statusAsks.add((name, forceBackend));
    return GetBinaryStatusResponse(status: binaryStatus);
  }

  @override
  Future<SetBinaryPathResponse> setBinaryPath(String name, String path) async {
    paths.add((name, path));
    return SetBinaryPathResponse();
  }

  @override
  Future<GetBinaryVersionResponse> getBinaryVersion(String name, {bool forceBackend = false}) async =>
      GetBinaryVersionResponse(version: '$name 1.0');

  @override
  Future<StartWithL1Response> startWithL1(
    String target, {
    List<String>? targetArgs,
    Map<String, String>? targetEnv,
    List<String>? coreArgs,
    List<String>? enforcerArgs,
    bool immediate = false,
    bool forceBackend = false,
  }) async {
    starts.add((target, forceBackend));
    return StartWithL1Response();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The votes of the bundles of one slot, with no enforcer behind it.
class _History extends WithdrawalHistoryProvider {
  final Map<String, int> votes;
  final int threshold;

  @override
  final List<String> attacks;

  @override
  final List<String> abandoned;

  _History(this.votes, this.threshold, {String? failure, this.attacks = const [], this.abandoned = const []}) {
    error = failure;
  }

  @override
  Future<void> fetch() async {}

  @override
  int? votesOf(String m6id) => votes[m6id];

  @override
  int get voteThreshold => threshold;
}

Thunder _thunder({bool downloaded = true, bool updateAvailable = false}) {
  final base = Thunder();
  return base.copyWith(
    metadata: base.metadata.copyWith(
      remoteTimestamp: updateAvailable ? DateTime(2026, 2) : null,
      downloadedTimestamp: downloaded ? DateTime(2026, 1) : null,
      binaryPath: downloaded ? File('/tmp/thunder') : null,
      updateable: true,
    ),
  );
}

Finder _button(String label) => find.byWidgetPredicate((widget) => widget is SailButton && widget.label == label);

Future<void> _registerSettings() async {
  GetIt.I.registerSingleton<BitwindowClientSettings>(
    BitwindowClientSettings(
      store: MockStore(),
      log: Logger(level: Level.off),
    ),
  );
  GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
}

String _hash(String tail) => '${'0' * (64 - tail.length)}$tail';

final _defaultHistory = withdrawalHistoryFor;

/// An M6 transaction with one input, the treasury output, and payouts of 1000 and 2000 sats.
final String _m6Hex =
    '01000000'
    '01${'00' * 36}00ffffffff'
    '03'
    '000000000000000000'
    'e8030000000000000151'
    'd0070000000000000151'
    '00000000';

void main() {
  late _ThunderRPC thunderRPC;
  late _CoinShiftRPC coinShiftRPC;
  late _Downloads downloads;
  late _Sidechains sidechains;
  late BalanceProvider balances;
  late SyncProvider sync;
  late FakeSidechainWindows windows;
  late _Orchestrator orchestrator;
  late BackendStateProvider backendState;
  late List<int> openedWithdrawals;
  late _Router router;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadBundledFonts();
  });

  _Binaries setUpChain(Thunder thunder) {
    final binaries = _Binaries([thunder]);
    GetIt.I.registerSingleton<BinaryProvider>(binaries);
    return binaries;
  }

  setUp(() async {
    await GetIt.I.reset();
    selectedSidechainSlot.value = null;
    sidechainSubtab.value = 0;
    highlightedWithdrawal.value = null;
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    windows = FakeSidechainWindows();
    GetIt.I.registerSingleton<SidechainWindows>(windows);
    orchestrator = _Orchestrator();
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    backendState = BackendStateProvider(orchestrator);
    GetIt.I.registerSingleton<BackendStateProvider>(backendState);
    openedWithdrawals = [];
    sync = SyncProvider(startTimer: false);
    thunderRPC = _ThunderRPC();
    downloads = _Downloads();
    sidechains = _Sidechains();
    sidechains.sidechains[9] = SidechainOverview(
      ListSidechainsResponse_Sidechain(
        title: 'Thunder',
        slot: 9,
        balanceSatoshi: Int64(11000000),
        description: 'Fast payments',
        nversion: 1,
        hashid1: 'aa11',
        hashid2: 'bb22',
      ),
      [],
      [],
    );
    GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
    GetIt.I.registerSingleton<SyncProvider>(sync);
    GetIt.I.registerSingleton<SidechainProvider>(sidechains);
    GetIt.I.registerSingleton<WalletReaderProvider>(_Wallet());
    GetIt.I.registerSingleton<TransactionProvider>(_Transactions());
    GetIt.I.registerSingleton<LogProvider>(LogProvider());
    GetIt.I.registerSingleton<DownloadProvider>(downloads);
    GetIt.I.registerSingleton<ThunderRPC>(thunderRPC);
    coinShiftRPC = _CoinShiftRPC();
    GetIt.I.registerSingleton<CoinShiftRPC>(coinShiftRPC);
    balances = BalanceProvider(connections: [thunderRPC, coinShiftRPC]);
    GetIt.I.registerSingleton<BalanceProvider>(balances);
    GetIt.I.registerSingleton<ClientSettings>(
      ClientSettings(
        store: MockStore(),
        log: Logger(level: Level.off),
      ),
    );
    GetIt.I.registerSingleton<WalletWriterProvider>(_WalletWriter());
    GetIt.I.registerSingleton<FastWithdrawalProvider>(FastWithdrawalProvider());
    router = _Router();
    GetIt.I.registerSingleton<AppRouter>(router);
    await _registerSettings();
  });

  tearDown(() async {
    sync.dispose();
    await GetIt.I.reset();
  });

  // Classic unless a test asks for another style.
  Future<void> pumpPage(WidgetTester tester, {SailThemeStyle style = SailThemeStyle.classic}) async {
    SailApp.activeStyle = style;
    addTearDown(() => SailApp.activeStyle = null);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpSailPage(
      ViewModelBuilder<SidechainsViewModel>.reactive(
        viewModelBuilder: () => SidechainsViewModel(openWithdrawals: (slot) async => openedWithdrawals.add(slot)),
        builder: (context, model, child) => const Padding(padding: EdgeInsets.all(12), child: SidechainsBody()),
      ),
      style: style,
    );
    await tester.pumpAndSettle();
  }

  Finder row(int slot) => find.byKey(ValueKey('slot_row_$slot'));
  Finder header(String text) => find.descendant(of: find.byType(SidechainHeader), matching: find.text(text));

  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
  }

  Future<void> doubleClick(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> rightClick(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
  }

  Future<void> pickMenuItem(WidgetTester tester, String label) async {
    await tester.tap(find.descendant(of: find.byType(SailMenuItem), matching: find.text(label)));
    await tester.pumpAndSettle();
  }

  Future<void> openSubtab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).first);
    await tester.pumpAndSettle();
  }

  Finder action(String kind) => find.byKey(ValueKey('${kind}_slot_9_Thunder'));

  group('slot list', () {
    testWidgets('lists all 256 slots, the active ones with name and escrow balance', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);

      final list = tester.widget<ListView>(find.byKey(const ValueKey('sidechain_slot_list')));
      expect(list.childrenDelegate.estimatedChildCount, 256);
      final thunder = row(9);
      expect(find.descendant(of: thunder, matching: find.text('9:')), findsOneWidget);
      expect(find.descendant(of: thunder, matching: find.text('Thunder')), findsOneWidget);
      expect(
        find.descendant(of: thunder, matching: find.text(GetIt.I<FormatterProvider>().formatSats(11000000))),
        findsOneWidget,
      );
      expect(find.text('0:'), findsOneWidget);
      final inactive = tester.widget<Text>(find.text('Inactive').first);
      expect(inactive.style?.color, SailTheme.of(tester.element(find.text('0:'))).colors.textTertiary);
      expect(row(0), findsNothing, reason: 'an inactive slot is no selectable row');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the first active slot is selected, and a click on an inactive slot keeps it', (tester) async {
      setUpChain(_thunder());
      sidechains.addChain(2, 'BitNames');
      await pumpPage(tester);

      expect(header('2: BitNames'), findsOneWidget);
      await click(tester, find.text('0:'));
      expect(header('2: BitNames'), findsOneWidget);

      await click(tester, row(9));
      expect(header('9: Thunder'), findsOneWidget);
      expect(selectedSidechainSlot.value, 9);
    });

    testWidgets('a click selects the slot at once', (tester) async {
      setUpChain(_thunder());
      sidechains.addChain(2, 'BitNames');
      await pumpPage(tester);
      await tester.tap(row(9));
      await tester.pump();

      expect(selectedSidechainSlot.value, 9);
      await tester.pumpAndSettle();
    });

    testWidgets('a slot that is no longer active hands the selection to the first active slot', (tester) async {
      setUpChain(_thunder());
      sidechains.addChain(2, 'BitNames');
      await pumpPage(tester);
      await click(tester, row(9));

      sidechains.sidechains = List.of(sidechains.sidechains)..[9] = null;
      sidechains.notifyListeners();
      await tester.pumpAndSettle();
      expect(selectedSidechainSlot.value, 2);

      sidechains.addChain(9, 'Thunder');
      await tester.pumpAndSettle();
      expect(header('2: BitNames'), findsOneWidget, reason: 'a slot that comes back does not take the selection');
    });

    testWidgets('the selected slot drives the deposit hint and the withdrawals table', (tester) async {
      setUpChain(_thunder());
      sidechains.addChain(
        2,
        'BitNames',
        withdrawals: [WithdrawalBundle(m6id: _hash('bb'), status: 'pending', blockHeight: 10)],
      );
      sidechains.sidechains[9]!.withdrawals.add(
        WithdrawalBundle(m6id: _hash('99'), status: 'succeeded', blockHeight: 11),
      );
      withdrawalHistoryFor = (slot) => _History(const {}, 0);
      addTearDown(() => withdrawalHistoryFor = _defaultHistory);
      await pumpPage(tester);

      expect(find.text('s2_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx_xxxxxx'), findsOneWidget);
      await click(tester, row(9));
      expect(find.text('s9_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx_xxxxxx'), findsOneWidget);

      await openSubtab(tester, 'See Withdrawals');
      expect(find.textContaining(txidOrder(_hash('99')).substring(0, 16)), findsOneWidget);
      expect(find.textContaining(txidOrder(_hash('bb')).substring(0, 16)), findsNothing);
      await click(tester, row(2));
      expect(find.textContaining(txidOrder(_hash('bb')).substring(0, 16)), findsOneWidget);
    });

    testWidgets('the row menu lists the node, move and chain items in order', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);
      await rightClick(tester, row(9));

      final labels = [
        'Open Thunder',
        'Start Thunder',
        'Make Deposit',
        'See Withdrawals',
        'ACK Withdrawals…',
        'Details',
        'View Logs',
        'Node Settings',
      ];
      final menu = find.byType(SailMenuItem);
      for (final label in labels) {
        expect(
          find.descendant(of: menu, matching: find.text(label)),
          findsOneWidget,
          reason: label,
        );
      }
      double top(String label) => tester.getTopLeft(find.descendant(of: menu, matching: find.text(label))).dy;
      for (var i = 1; i < labels.length; i++) {
        expect(top(labels[i - 1]), lessThan(top(labels[i])), reason: '${labels[i - 1]} before ${labels[i]}');
      }
      final dividers = [
        for (final e in find.byType(SailMenuItemDivider).evaluate()) tester.getCenter(find.byWidget(e.widget)).dy,
      ];
      expect(dividers, hasLength(2));
      expect(dividers[0], allOf(greaterThan(top('Start Thunder')), lessThan(top('Make Deposit'))));
      expect(dividers[1], allOf(greaterThan(top('ACK Withdrawals…')), lessThan(top('Details'))));
      expect(find.text('Show Chaintip Transaction'), findsNothing, reason: 'the chain has no chaintip');
      expect(find.text('Update Thunder'), findsNothing);
    });

    testWidgets('a chain with a chaintip offers Show chaintip transaction', (tester) async {
      setUpChain(_thunder());
      sidechains.sidechains[9]!.info.chaintipTxid = 'ab' * 32;
      await pumpPage(tester);
      await rightClick(tester, row(9));

      expect(
        find.descendant(of: find.byType(SailMenuItem), matching: find.text('Show Chaintip Transaction')),
        findsOneWidget,
      );
    });

    testWidgets('a running chain offers Stop, a chain with an update offers Update', (tester) async {
      setUpChain(_thunder(updateAvailable: true));
      thunderRPC.setConnected(true);
      await pumpPage(tester);
      await rightClick(tester, row(9));

      expect(find.text('Stop Thunder'), findsOneWidget);
      expect(find.text('Start Thunder'), findsNothing);
      expect(find.text('Update Thunder'), findsOneWidget);
    });

    testWidgets('a chain that is not downloaded offers Download only', (tester) async {
      setUpChain(_thunder(downloaded: false));
      await pumpPage(tester);
      await rightClick(tester, row(9));

      expect(find.text('Download Thunder'), findsOneWidget);
      expect(find.text('Open Thunder'), findsNothing);
    });

    testWidgets('an inactive slot has no menu', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);
      await rightClick(tester, find.text('0:'));

      expect(find.byType(SailMenuItem), findsNothing);
    });

    testWidgets('Make deposit and See withdrawals select the slot and the subtab', (tester) async {
      setUpChain(_thunder());
      sidechains.addChain(2, 'BitNames');
      withdrawalHistoryFor = (slot) => _History(const {}, 0);
      addTearDown(() => withdrawalHistoryFor = _defaultHistory);
      highlightedWithdrawal.value = _hash('ff');
      await pumpPage(tester);

      await rightClick(tester, row(9));
      await pickMenuItem(tester, 'See Withdrawals');
      expect(selectedSidechainSlot.value, 9);
      expect(highlightedWithdrawal.value, isNull);
      expect(find.text('No withdrawal bundles for Thunder yet.'), findsOneWidget);

      await rightClick(tester, row(2));
      await pickMenuItem(tester, 'Make Deposit');
      expect(find.text('s2_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx_xxxxxx'), findsOneWidget);
      expect(router.navigated, [SidechainsRoute.name, SidechainsRoute.name]);
    });

    testWidgets('ACK withdrawals… opens the withdrawal admin at the slot', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);
      await rightClick(tester, row(9));
      await pickMenuItem(tester, 'ACK Withdrawals…');

      expect(openedWithdrawals, [9]);
    });

    testWidgets('Details shows the fields of the sidechain', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);
      await rightClick(tester, row(9));
      await pickMenuItem(tester, 'Details');

      expect(find.text('Sidechain Details'), findsOneWidget);
      for (final (label, value) in [
        ('Number', '9'),
        ('Title', 'Thunder'),
        ('Description', 'Fast payments'),
        ('Version', '1'),
        ('Hash ID 1', 'aa11'),
        ('Hash ID 2', 'bb22'),
      ]) {
        final line = find.widgetWithText(SailDetailLine, label);
        expect(line, findsOneWidget, reason: label);
        expect(
          find.descendant(of: line, matching: find.text(value)),
          findsOneWidget,
          reason: label,
        );
      }
    });

    testWidgets('Add / Remove opens the activation management', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);
      await tester.tap(_button('Add / Remove'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(SidechainActivationManagementPage), findsOneWidget);
    });
  });

  test('the tab has six subtabs, and no Overview, Withdrawal explorer or BMM', () {
    expect(sidechainSubtabs, [
      'Make Deposits',
      'See Withdrawals',
      'Activity',
      'Fast Withdrawal',
      'Wallet Starters',
      'Settings',
    ]);
  });

  testWidgets('the subtabs show in order over the selected slot', (tester) async {
    setUpChain(_thunder());
    await pumpPage(tester);

    final labels = ['Make Deposits', 'See Withdrawals', 'Activity', 'Fast Withdrawal', 'Wallet Starters', 'Settings'];
    final tabs = [for (final label in labels) tester.getTopLeft(find.text(label).first).dx];
    expect([...tabs]..sort(), tabs);
    for (final gone in ['Overview', 'Withdrawal explorer', 'BMM']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
  });

  testWidgets('the header sits at the left of the band on every subtab', (tester) async {
    setUpChain(_thunder());
    GetIt.I.registerSingleton<AccountsProvider>(AccountsProvider.fixed(accounts: const []));
    await pumpPage(tester);

    final band = find.byKey(const ValueKey('sidechain_title_bar'));
    for (final label in sidechainSubtabs) {
      await openSubtab(tester, label);
      expect(
        find.descendant(of: band, matching: find.byType(SidechainHeader)),
        findsOneWidget,
        reason: label,
      );
      expect(find.byType(SidechainHeader), findsOneWidget, reason: label);
      expect(tester.getTopLeft(header('9: Thunder')).dx, lessThan(tester.getRect(band).left + 12), reason: label);
      expect(tester.takeException(), isNull, reason: label);
    }
    expect(find.text('Wallet Starters'), findsWidgets);
  });

  testWidgets('a band in the chain colour, as tall as the tab row, sits over the subtabs', (tester) async {
    setUpChain(_thunder());
    await pumpPage(tester);

    final bar = find.byKey(const ValueKey('sidechain_title_bar'));
    final rect = tester.getRect(bar);
    final pane = tester.getRect(find.byKey(const ValueKey('sidechain_subtabs')));
    final tab = tester.getRect(
      find.ancestor(of: find.text('Make Deposits'), matching: find.byType(GestureDetector)).first,
    );
    expect(rect.bottom, lessThanOrEqualTo(pane.top));
    expect(rect.left, pane.left);
    expect(rect.right, pane.right);
    expect((rect.height - tab.height).abs(), lessThanOrEqualTo(3), reason: 'bar ${rect.height}, tab ${tab.height}');
    final color = (tester.widget<Container>(bar).decoration! as BoxDecoration).color;
    expect(color, classicMenuBar(Thunder().windowColor!));
  });

  Finder inSettings(Finder finder) => find.descendant(of: find.byType(SidechainSettingsTab), matching: finder);

  // What the orchestrator says of thunder's node binary. The frame tells the tab to ask again.
  void thunderStatus(BinaryStatusMsg status) {
    orchestrator.binaryStatus = status..name = 'thunder';
    backendState.applyWatchFrame(WatchBinariesResponse(binaries: [status]));
  }

  testWidgets('Settings lists the chain details, the binary the orchestrator runs and its source', (tester) async {
    setUpChain(_thunder(downloaded: false));
    thunderStatus(
      BinaryStatusMsg(
        binaryPath: '/home/me/thunder-rust/target/release/thunder_app',
        repoUrl: 'https://github.com/LayerTwo-Labs/thunder-rust',
      ),
    );
    await pumpPage(tester);
    await openSubtab(tester, 'Settings');

    final url = sidechainDownloadUrl(_thunder());
    expect(url, startsWith('https://'));
    for (final (label, value) in [
      ('Number', '9'),
      ('Title', 'Thunder'),
      ('Description', 'Fast payments'),
      ('Version', '1'),
      ('Hash ID 1', 'aa11'),
      ('Hash ID 2', 'bb22'),
      ('Binary', '/home/me/thunder-rust/target/release/thunder_app'),
      ('Source', 'https://github.com/LayerTwo-Labs/thunder-rust'),
      ('Download URL', url!),
    ]) {
      expect(inSettings(find.text(label)), findsOneWidget, reason: label);
      expect(inSettings(find.text(value)), findsWidgets, reason: label);
    }
    expect(inSettings(find.byType(CopyButton)), findsNWidgets(5));
    expect(inSettings(_button('Open Containing Folder')), findsOneWidget);
    expect(inSettings(_button('Use Default')), findsNothing);
    // The node binary, not the test app build that the poll of the app reads.
    expect(orchestrator.statusAsks, everyElement(('thunder', true)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings says when there is no binary, and offers to select one', (tester) async {
    setUpChain(_thunder(downloaded: false));
    await pumpPage(tester);
    await openSubtab(tester, 'Settings');

    expect(inSettings(find.text('No binary: download it, or select a file you built')), findsOneWidget);
    expect(inSettings(_button('Open Containing Folder')), findsNothing);
    expect(inSettings(_button('Select File...')), findsOneWidget);
  });

  testWidgets('Select File... runs the picked file, and Use Default returns to the default', (tester) async {
    final pick = pickBinaryFile;
    addTearDown(() => pickBinaryFile = pick);
    pickBinaryFile = () async => '/home/me/thunder_app';
    setUpChain(_thunder());
    thunderStatus(BinaryStatusMsg(binaryPath: '/data/bin/thunder'));
    await pumpPage(tester);
    await openSubtab(tester, 'Settings');

    await tester.tap(inSettings(_button('Select File...')));
    await tester.pumpAndSettle();
    expect(orchestrator.paths, [('thunder', '/home/me/thunder_app')]);

    thunderStatus(BinaryStatusMsg(binaryPath: '/home/me/thunder_app', binaryPathChosen: true));
    await tester.pumpAndSettle();
    expect(inSettings(find.text('/home/me/thunder_app')), findsOneWidget);
    await tester.tap(inSettings(_button('Use Default')));
    await tester.pumpAndSettle();
    expect(orchestrator.paths.last, ('thunder', ''));
  });

  testWidgets('the hashes set what is expected beside what the binary is', (tester) async {
    setUpChain(_thunder());
    final exe = 'e' * 64;
    thunderStatus(
      BinaryStatusMsg(
        binaryPath: '/data/bin/thunder',
        sha256: exe,
        pinnedSha256: exe,
        gitCommit: 'BB22',
        archiveSha256: 'cc33',
      ),
    );
    await pumpPage(tester);
    await openSubtab(tester, 'Settings');

    final table = find.byKey(const ValueKey('sidechain_hash_table'));
    Finder inTable(String text) => find.descendant(of: table, matching: find.text(text));
    for (final text in [
      'Expected',
      'Local',
      'Match',
      'Hash 1\nTarball-Sha256',
      'Hash 2\nGit Commit',
      'Executable\nSha256',
      'aa11',
      'cc33',
      'bb22',
      'BB22',
    ]) {
      expect(inTable(text), findsOneWidget, reason: text);
    }
    expect(inTable(exe), findsNWidgets(2));
    expect(inTable('✓'), findsNWidgets(2));
    expect(inTable('✗'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an all-zero proposal hash reads as not declared, with no mark', (tester) async {
    setUpChain(_thunder());
    sidechains.sidechains[9] = SidechainOverview(
      ListSidechainsResponse_Sidechain(title: 'Thunder', slot: 9, hashid1: '0' * 64, hashid2: '0' * 40),
      [],
      [],
    );
    thunderStatus(BinaryStatusMsg(binaryPath: '/data/bin/thunder', gitCommit: 'd16fb58'));
    await pumpPage(tester);
    await openSubtab(tester, 'Settings');

    final table = find.byKey(const ValueKey('sidechain_hash_table'));
    expect(find.descendant(of: table, matching: find.text('Not declared')), findsNWidgets(2));
    expect(find.descendant(of: table, matching: find.text('✗')), findsNothing);
  });

  testWidgets('the software runs Locked; Latest is not offered yet', (tester) async {
    setUpChain(_thunder());
    await pumpPage(tester);
    await openSubtab(tester, 'Settings');

    expect(tester.widget<SailButton>(inSettings(_button('Locked (v1.0)'))).disabled, isFalse);
    expect(tester.widget<SailButton>(inSettings(_button('Latest'))).disabled, isTrue);
  });

  testWidgets('before the slots are read the pane says so', (tester) async {
    setUpChain(_thunder());
    sidechains.sidechains[9] = null;
    sidechains.loaded = false;
    await pumpPage(tester);

    expect(find.text('Reading the sidechain slots...'), findsOneWidget);
    expect(find.textContaining('No sidechains are active yet'), findsNothing);
  });

  testWidgets('with no active slot the pane says how to add one', (tester) async {
    setUpChain(_thunder());
    sidechains.sidechains[9] = null;
    await pumpPage(tester);

    expect(find.text('No sidechains are active yet. Use Add / Remove to vote one in.'), findsOneWidget);
    expect(find.byType(SidechainHeader), findsNothing);
    expect(find.text('Inactive'), findsWidgets);
  });

  group('node button', () {
    Finder inRow(Finder finder) => find.descendant(of: row(9), matching: finder);
    Color? rowColor(WidgetTester tester, int slot) => tester.widget<Container>(row(slot)).color;

    testWidgets('each slot row wears the menu bar colour of its chain window, selected or not', (tester) async {
      setUpChain(_thunder());
      sidechains.addChain(13, 'Truthcoin');
      sidechains.addChain(2, 'BitNames');
      await pumpPage(tester);

      // BitNames, the first active slot, is selected; the others wear their chain colour.
      expect(rowColor(tester, 9), classicMenuBar(Thunder().windowColor!));
      expect(rowColor(tester, 13), classicMenuBar(Truthcoin().windowColor!));
      expect(rowColor(tester, 13), isNot(rowColor(tester, 9)));

      await click(tester, row(9));
      expect(rowColor(tester, 2), const Color(0xffE3E0C0), reason: 'the BitNames sage cream');
      expect(rowColor(tester, 9), classicMenuBar(Thunder().windowColor!), reason: 'selected, it keeps its colour');
      final title = tester.widget<Text>(find.descendant(of: row(9), matching: find.text('Thunder')));
      expect(title.style?.fontWeight, selectedSlotWeight);
    });

    testWidgets('Modern shades no slot row', (tester) async {
      setUpChain(_thunder());
      sidechains.addChain(13, 'Truthcoin');
      await pumpPage(tester, style: SailThemeStyle.bitwindowV2);

      expect(rowColor(tester, 13), isNull);
    });

    testWidgets('the button sits in the slot row between the name and the balance, not in the header', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);

      final open = inRow(action('open'));
      expect(open, findsOneWidget);
      expect(find.descendant(of: find.byType(SidechainHeader), matching: find.byType(SailButton)), findsNothing);
      expect(tester.getTopLeft(open).dx, greaterThan(tester.getTopRight(inRow(find.text('Thunder'))).dx));
      expect(tester.getBottomLeft(open).dy, lessThanOrEqualTo(tester.getBottomLeft(row(9)).dy));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a chain that is not downloaded shows Download', (tester) async {
      final binaries = setUpChain(_thunder(downloaded: false));
      await pumpPage(tester);
      await click(tester, inRow(action('download')));

      expect(binaries.downloaded.single.type, BinaryType.BINARY_TYPE_THUNDER);
    });

    testWidgets('a stopped chain shows Open, which runs the node and opens its window', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);
      await click(tester, inRow(action('open')));

      expect(orchestrator.starts, [('thunder', true)]);
      expect(windows.chains, ['Thunder']);
    });

    testWidgets('a running chain with no window shows Open, which opens the window only', (tester) async {
      setUpChain(_thunder());
      thunderRPC.setConnected(true);
      await pumpPage(tester);
      await click(tester, inRow(action('open')));

      expect(windows.chains, ['Thunder']);
      expect(orchestrator.starts, isEmpty);
    });

    testWidgets('an open chain shows Exit, and Exit stops it', (tester) async {
      final binaries = setUpChain(_thunder());
      thunderRPC.setConnected(true);
      thunderRPC.windowOpen = true;
      await pumpPage(tester);

      expect(inRow(action('open')), findsNothing);
      await click(tester, inRow(action('exit')));
      expect(binaries.stopped.single.type, BinaryType.BINARY_TYPE_THUNDER);
    });
  });

  group('header', () {
    testWidgets('a stopped downloaded chain shows its state', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);

      expect(header('9: Thunder'), findsOneWidget);
      expect(header('Not running'), findsOneWidget);
      expect(header('Downloaded'), findsOneWidget);
    });

    testWidgets('a running chain shows its state', (tester) async {
      setUpChain(_thunder());
      thunderRPC.setConnected(true);
      await pumpPage(tester);

      expect(header('Running'), findsOneWidget);
    });

    testWidgets('a chain that is not downloaded shows Download', (tester) async {
      setUpChain(_thunder(downloaded: false));
      await pumpPage(tester);

      expect(action('download'), findsOneWidget);
      expect(header('Not downloaded'), findsOneWidget);
    });

    testWidgets('a download shows a bar and its percent, and no button', (tester) async {
      setUpChain(_thunder(downloaded: false));
      downloads.progress[BinaryType.BINARY_TYPE_THUNDER] = const DownloadProgress(
        binary: BinaryType.BINARY_TYPE_THUNDER,
        mbDownloaded: 62,
        mbTotal: 100,
      );
      await pumpPage(tester);

      expect(action('downloading'), findsOneWidget);
      expect(action('download'), findsNothing);
      expect(header('Downloading'), findsOneWidget);
      expect(header('62%'), findsOneWidget);
    });

    testWidgets('an update shows Update available, and a click updates the chain', (tester) async {
      final binaries = setUpChain(_thunder(updateAvailable: true));
      await pumpPage(tester);

      expect(tester.widget<SailButton>(action('update')).variant, ButtonVariant.link);
      await click(tester, action('update'));
      expect(binaries.updated.single.type, BinaryType.BINARY_TYPE_THUNDER);
      expect(windows.opened, isEmpty);
    });

    testWidgets('an update in progress shows Updating and its percent', (tester) async {
      setUpChain(_thunder(updateAvailable: true));
      downloads.progress[BinaryType.BINARY_TYPE_THUNDER] = const DownloadProgress(
        binary: BinaryType.BINARY_TYPE_THUNDER,
        mbDownloaded: 45,
        mbTotal: 100,
      );
      await pumpPage(tester);

      expect(action('updating'), findsOneWidget);
      expect(header('45%'), findsOneWidget);
      expect(find.text('Update Available'), findsNothing);
    });

    for (final (phase, label) in [
      (MainchainSyncPhase.MAINCHAIN_SYNC_PHASE_HEADERS, 'Fetching mainchain headers'),
      (MainchainSyncPhase.MAINCHAIN_SYNC_PHASE_WRITING, 'Writing mainchain headers'),
      (MainchainSyncPhase.MAINCHAIN_SYNC_PHASE_STATE, 'Syncing mainchain state'),
    ]) {
      testWidgets('a running chain in a mainchain phase shows "$label" and its percent', (tester) async {
        setUpChain(_thunder());
        thunderRPC.setConnected(true);
        sync.sidechains = {
          SidechainType.SIDECHAIN_TYPE_THUNDER: SyncInfo(
            progressCurrent: 412000,
            progressGoal: 997070,
            lastBlockAt: null,
            mainchainSyncPhase: phase,
            mainchainTipHeight: 997070,
          ),
        };
        await pumpPage(tester);

        expect(header(label), findsOneWidget);
        expect(header('41.3%'), findsOneWidget);
      });
    }

    testWidgets('a running chain without a mainchain phase shows Syncing and the block percent', (tester) async {
      setUpChain(_thunder());
      thunderRPC.setConnected(true);
      sync.sidechains = {
        SidechainType.SIDECHAIN_TYPE_THUNDER: SyncInfo(progressCurrent: 100, progressGoal: 294, lastBlockAt: null),
      };
      await pumpPage(tester);

      expect(header('Syncing'), findsOneWidget);
      expect(header('34%'), findsOneWidget);
    });

    testWidgets('a synced chain shows its block height', (tester) async {
      setUpChain(_thunder());
      thunderRPC.setConnected(true);
      sync.sidechains = {
        SidechainType.SIDECHAIN_TYPE_THUNDER: SyncInfo(progressCurrent: 294, progressGoal: 294, lastBlockAt: null),
      };
      await pumpPage(tester);

      expect(header('Running'), findsOneWidget);
      expect(header('294 blocks'), findsOneWidget);
    });

    testWidgets('a running CoinShift shows the balance of your wallet', (tester) async {
      final coinShift = CoinShift();
      GetIt.I.registerSingleton<BinaryProvider>(
        _Binaries([
          _thunder(),
          coinShift.copyWith(
            metadata: coinShift.metadata.copyWith(
              remoteTimestamp: null,
              downloadedTimestamp: DateTime(2026, 1),
              binaryPath: File('/tmp/coinshift'),
              updateable: true,
            ),
          ),
        ]),
      );
      sidechains.sidechains[15] = SidechainOverview(
        ListSidechainsResponse_Sidechain(title: 'CoinShift', slot: 15, balanceSatoshi: Int64(5000000)),
        [],
        [],
      );
      selectedSidechainSlot.value = 15;
      coinShiftRPC.wallet = (0.25, 0.0);
      coinShiftRPC.setConnected(true);
      await balances.fetch();
      await pumpPage(tester);

      expect(header('Your balance ${GetIt.I<FormatterProvider>().formatBTC(0.25)}'), findsOneWidget);
      // Two spaces each side of a bar, between every item: title, status, block, balance.
      final texts = tester
          .widgetList<Text>(find.descendant(of: find.byType(SidechainHeader), matching: find.byType(Text)))
          .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
          .toList();
      for (var i = 1; i < texts.length; i++) {
        expect(texts[i].trim() == '|' || texts[i - 1].trim() == '|', isTrue, reason: texts.join(','));
      }
      expect(texts.where((t) => t == '  |  ').length, greaterThanOrEqualTo(2), reason: texts.join(','));
    });
  });

  group('chain windows', () {
    testWidgets('a double click on a stopped chain opens its window and starts nothing', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);
      await doubleClick(tester, row(9));

      expect(windows.chains, ['Thunder']);
      expect(orchestrator.starts, isEmpty);
    });

    testWidgets('a double click on a running chain opens its window', (tester) async {
      setUpChain(_thunder());
      thunderRPC.setConnected(true);
      await pumpPage(tester);
      await doubleClick(tester, row(9));

      expect(windows.chains, ['Thunder']);
    });

    testWidgets('a double click on a chain that is not downloaded downloads it', (tester) async {
      final binaries = setUpChain(_thunder(downloaded: false));
      await pumpPage(tester);
      await doubleClick(tester, row(9));

      expect(binaries.downloaded.single.type, BinaryType.BINARY_TYPE_THUNDER);
      expect(windows.opened, isEmpty);
    });

    testWidgets('a single click selects and opens nothing', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);
      await click(tester, find.descendant(of: row(9), matching: find.text('Thunder')));

      expect(windows.opened, isEmpty);
    });
  });

  group('See Withdrawals', () {
    final pending = WithdrawalBundle(m6id: _hash('a1'), status: 'pending', age: 120, maxAge: 26300, blockHeight: 900);
    final paid = WithdrawalBundle(m6id: _hash('b2'), status: 'succeeded', blockHeight: 800, age: 5, maxAge: 26300);
    final failed = WithdrawalBundle(m6id: _hash('c3'), status: 'failed', blockHeight: 850);

    setUp(() {
      sidechains.sidechains[9]!.withdrawals.addAll([paid, failed, pending]);
      withdrawalHistoryFor = (slot) => _History({_hash('a1'): 7000}, 13150);
    });

    tearDown(() => withdrawalHistoryFor = _defaultHistory);

    Future<void> pumpWithdrawals(WidgetTester tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);
      await openSubtab(tester, 'See Withdrawals');
    }

    List<String> cells(WidgetTester tester, WithdrawalBundle bundle) {
      final rowY = tester
          .getCenter(
            find.descendant(
              of: find.byKey(const ValueKey('sidechain_withdrawals')),
              matching: find.textContaining(txidOrder(bundle.m6id).substring(0, 16)),
            ),
          )
          .dy;
      final texts = [
        for (final e
            in find
                .descendant(of: find.byKey(const ValueKey('sidechain_withdrawals')), matching: find.byType(Text))
                .evaluate())
          if ((tester.getCenter(find.byWidget(e.widget)).dy - rowY).abs() < 4) e.widget as Text,
      ]..sort((a, b) => tester.getTopLeft(find.byWidget(a)).dx.compareTo(tester.getTopLeft(find.byWidget(b)).dx));
      return [for (final t in texts) t.data ?? ''];
    }

    testWidgets('lists the bundles of the slot, pending first, with ACKs of the threshold', (tester) async {
      await pumpWithdrawals(tester);

      expect(
        [for (final cell in tester.widgetList<SailTableHeaderCell>(find.byType(SailTableHeaderCell))) cell.name],
        ['Withdrawal Hash', 'Status', 'Age', 'Max Age', 'ACKs', 'Approved', 'Paid Out', 'Block'],
      );
      expect(cells(tester, pending).skip(1), ['Pending', '120', '26300', '7000 / 13150', 'No', '-', '900']);
      expect(cells(tester, paid).skip(1), ['Paid out', '-', '-', '-', 'Yes', '-', '800']);
      expect(cells(tester, failed).skip(1), ['Failed', '-', '-', '-', 'No', '-', '850']);
      double y(WithdrawalBundle b) => tester.getTopLeft(find.textContaining(txidOrder(b.m6id).substring(0, 16))).dy;
      expect(y(pending), lessThan(y(failed)));
      expect(y(failed), lessThan(y(paid)), reason: 'decided bundles go newest first');
    });

    testWidgets('a pending bundle the chain did not build shows in red as an attack', (tester) async {
      withdrawalHistoryFor = (slot) => _History({_hash('a1'): 7000}, 13150, attacks: [txidOrder(_hash('a1'))]);
      await pumpWithdrawals(tester);

      expect(find.byKey(const ValueKey('bundle_attack_card')), findsOneWidget);
      expect(cells(tester, pending)[1], 'ATTACK: not built by Thunder');
      final table = find.byKey(const ValueKey('sidechain_withdrawals'));
      final red = SailTheme.of(tester.element(table)).colors.error;
      final hashCell = tester.widget<SailTableCell>(
        find.descendant(
          of: table,
          matching: find.byWidgetPredicate((w) => w is SailTableCell && w.copyValue == txidOrder(_hash('a1'))),
        ),
      );
      expect(hashCell.textColor, red);
      expect(cells(tester, paid)[1], 'Paid out', reason: 'a decided bundle is history, not an attack');
    });

    testWidgets('a pending bundle the chain gave up shows in red as dropped', (tester) async {
      withdrawalHistoryFor = (slot) => _History({_hash('a1'): 7000}, 13150, abandoned: [txidOrder(_hash('a1'))]);
      await pumpWithdrawals(tester);

      expect(find.byKey(const ValueKey('bundle_abandoned_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('bundle_attack_card')), findsNothing);
      expect(cells(tester, pending)[1], 'DROPPED by Thunder');
    });

    testWidgets('ACK Withdrawals opens the withdrawal admin at the slot', (tester) async {
      await pumpWithdrawals(tester);
      await click(tester, _button('ACK Withdrawals'));

      expect(openedWithdrawals, [9]);
    });

    testWidgets('a double click opens the details of the bundle', (tester) async {
      await pumpWithdrawals(tester);
      await doubleClick(tester, find.textContaining(txidOrder(pending.m6id).substring(0, 16)));

      expect(find.text('Withdrawal Bundle'), findsOneWidget);
      expect(find.text(txidOrder(pending.m6id)), findsOneWidget);
    });

    testWidgets('showSidechainWithdrawals selects the slot, the subtab and the bundle', (tester) async {
      sidechains.addChain(2, 'BitNames');
      setUpChain(_thunder());
      await pumpPage(tester);
      expect(header('2: BitNames'), findsOneWidget);

      await showSidechainWithdrawals(9, txidOrder(pending.m6id));
      await tester.pumpAndSettle();

      expect(header('9: Thunder'), findsOneWidget);
      expect(find.byKey(const ValueKey('sidechain_withdrawals')), findsOneWidget);
      final table = tester.widget<SailTable>(find.byKey(const ValueKey('sidechain_withdrawals')));
      expect(table.selectedRowId, pending.m6id);

      await showSidechainWithdrawals(40, _hash('40'));
      expect(selectedSidechainSlot.value, 9, reason: 'an inactive slot is not selected');
    });

    testWidgets('a pending bundle at the threshold is approved, and a paid bundle shows its payouts', (tester) async {
      sidechains.sidechains[9]!.withdrawals
        ..clear()
        ..addAll([
          pending,
          WithdrawalBundle(m6id: _hash('d4'), status: 'succeeded', blockHeight: 700, transactionHex: _m6Hex),
        ]);
      withdrawalHistoryFor = (slot) => _History({txidOrder(_hash('a1')): 13150}, 13150);
      await pumpWithdrawals(tester);

      expect(cells(tester, pending).skip(1), ['Pending', '120', '26300', '13150 / 13150', 'Yes', '-', '900']);
      final paidOut = sidechains.sidechains[9]!.withdrawals.last;
      expect(cells(tester, paidOut)[6], '2 × ${GetIt.I<FormatterProvider>().formatSats(3000)}');
    });

    testWidgets('a failed vote read shows no ACKs', (tester) async {
      withdrawalHistoryFor = (slot) => _History({_hash('a1'): 7000}, 13150, failure: 'enforcer down');
      await pumpWithdrawals(tester);

      expect(cells(tester, pending).skip(1), ['Pending', '120', '26300', '-', '-', '-', '900']);
    });

    testWidgets('the row menu copies the withdrawal hash and opens the withdrawal admin', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pumpWithdrawals(tester);
      final hash = find.textContaining(txidOrder(pending.m6id).substring(0, 16));

      await rightClick(tester, hash);
      await pickMenuItem(tester, 'Copy Withdrawal Hash');
      expect(copied, txidOrder(pending.m6id));
      await rightClick(tester, hash);
      await pickMenuItem(tester, 'ACK Withdrawals…');
      expect(openedWithdrawals, [9]);
    });
  });

  group('a failed connection', () {
    testWidgets('offers Retry connection and Reconfigure mainchain connection', (tester) async {
      setUpChain(_thunder());
      sidechains.error = 'connection refused';
      await pumpPage(tester);
      sidechains.notifyListeners();
      await tester.pumpAndSettle();

      expect(find.text('connection refused'), findsOneWidget);
      expect(_button('Retry Connection'), findsOneWidget);
      expect(_button('Reconfigure Mainchain Connection'), findsOneWidget);
      expect(row(9), findsOneWidget, reason: 'the list stays under the actions');
    });
  });

  test('progressPercent never reads 100% before the goal', () {
    expect(progressPercent(45, 100), '45%');
    expect(progressPercent(999, 1000), '99%');
    expect(progressPercent(100, 100), '100%');
    expect(progressPercent(5, 0), '—');
  });

  group('homepage list', () {
    Future<void> pumpHomepage(WidgetTester tester) async {
      addTearDown(() => tester.pumpWidget(const SizedBox()));
      await tester.pumpSailPage(
        ViewModelBuilder<SidechainsViewModel>.reactive(
          viewModelBuilder: () => SidechainsViewModel(),
          builder: (context, model, child) => const SizedBox(
            height: 300,
            child: SidechainSlotList(showInactive: false, addRemove: false, selectable: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the active slots only, with no Add / Remove and no selection', (tester) async {
      setUpChain(_thunder());
      sidechains.addChain(2, 'BitNames');
      await pumpHomepage(tester);

      expect(row(9), findsOneWidget);
      expect(find.text('Inactive'), findsNothing);
      expect(_button('Add / Remove'), findsNothing);
      expect(
        tester.widget<Container>(row(2)).color,
        classicMenuBar(BitNames().windowColor!),
        reason: 'its chain colour, not a selection',
      );
      await click(tester, row(9));
      expect(selectedSidechainSlot.value, isNull);
    });

    testWidgets('Make deposit and See withdrawals show the Sidechains tab', (tester) async {
      setUpChain(_thunder());
      await pumpHomepage(tester);
      await rightClick(tester, row(9));
      await pickMenuItem(tester, 'See Withdrawals');

      expect(router.navigated, [SidechainsRoute.name]);
      expect(sidechainSubtabs[sidechainSubtab.value], 'See Withdrawals');
      expect(selectedSidechainSlot.value, 9);
    });
  });

  group('phone', () {
    setUp(() => SailStyleValues.phoneLayoutOverride = true);
    tearDown(() => SailStyleValues.phoneLayoutOverride = null);

    testWidgets('a tap opens the deposit dialog, and the menu has no See withdrawals', (tester) async {
      setUpChain(_thunder());
      await pumpPage(tester);

      expect(find.text('Inactive'), findsNothing);
      await rightClick(tester, row(9));
      expect(find.descendant(of: find.byType(SailMenuItem), matching: find.text('Make Deposit')), findsOneWidget);
      expect(find.text('See Withdrawals'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(row(9));
      await tester.pumpAndSettle();
      expect(find.text('Deposit to Thunder'), findsOneWidget);
    });
  });
}

/// Records the routes the page navigates to.
class _Router implements AppRouter {
  final navigated = <String>[];

  @override
  Future<void> navigate(PageRouteInfo route, {OnNavigationFailure? onFailure}) async => navigated.add(route.routeName);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
