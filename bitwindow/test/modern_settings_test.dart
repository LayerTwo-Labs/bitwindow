import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/settings/network_swap_page.dart';
import 'package:bitwindow/pages/settings_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/daemon_panel.dart';
import 'package:bitwindow/widgets/modern_wallet_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'modern_harness.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

class _Router extends AppRouter {
  final pushed = <String>[];

  @override
  Future<T?> push<T extends Object?>(PageRouteInfo route, {OnNavigationFailure? onFailure}) async {
    pushed.add(route.routeName);
    return null;
  }
}

class _Conf extends FakeConf {
  @override
  bool get hasPrivateBitcoinConf => false;
  @override
  String? get detectedDataDir => '/Volumes/Blocks/bitcoin';
  @override
  List<NetworkOption> networkOptions = [
    NetworkOption(id: 'ecash', displayName: 'eCash'),
    NetworkOption(id: 'signet', displayName: 'Signet'),
  ];
  @override
  String get currentNetworkOptionId => networkOptions.firstOrNull?.id ?? '';
  @override
  NetworkOption? optionById(String id) => networkOptions.firstWhere((o) => o.id == id);
  @override
  BitcoinNetwork networkFromOption(NetworkOption option) => BitcoinNetwork.BITCOIN_NETWORK_SIGNET;
  @override
  Future<NetworkChangePlan> prepareNetworkChange({
    BitcoinNetwork? targetNetwork,
    String walletId = '',
    String networkId = '',
  }) async => NetworkChangePlan();
  @override
  Future<String?> resolveNetworkChangePlan(
    BuildContext context,
    NetworkChangePlan plan,
    BitcoinNetwork targetNetwork,
  ) async => '';
}

class _Variants extends ChangeNotifier implements CoreVariantProvider {
  final selected = <String>[];
  @override
  List<wmpb.CoreVariant> variants = [];
  @override
  bool get isVisible => variants.isNotEmpty;
  @override
  String get activeId => 'core';
  @override
  bool get busy => false;
  @override
  String? get lastError => null;
  @override
  Future<void> setVariant(String id) async => selected.add(id);
  @override
  Future<void> refresh() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Electrum extends ChangeNotifier implements ElectrumServerProvider {
  @override
  String url = 'https://old.example';
  @override
  String? lastError;

  /// Fails each read of the server.
  String? readFault;

  @override
  Future<int?> setServer(String url) async => null;
  @override
  String get defaultUrl => '';
  @override
  bool get isOverride => false;
  @override
  bool get busy => false;
  @override
  Future<void> refresh() async {
    lastError = readFault;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Tor extends ChangeNotifier implements TorConfigProvider {
  @override
  String get proxy => '';
  @override
  String get defaultProxy => '';
  @override
  bool get enabled => false;
  @override
  bool get busy => false;
  @override
  Future<void> refresh() async => notifyListeners();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EnforcerConf extends ChangeNotifier implements EnforcerConfProvider {
  @override
  Null get currentConfig => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Binaries extends FakeBinaries {
  final calls = <String>[];
  Object? stopError;

  _Binaries() {
    binaries = [BitcoinCore(), Enforcer(), BitWindow()];
  }

  @override
  bool isConnected(Binary binary) => true;

  @override
  Future<GetSnapshotStatusResponse> getSnapshotStatus() async => GetSnapshotStatusResponse();

  @override
  Future<void> stop(Binary binary, {bool skipDownstream = false}) async {
    if (stopError case final error?) {
      throw error;
    }
    calls.add('stop ${binary.name}');
  }

  @override
  Future<void> restart(Binary binary) async => calls.add('restart ${binary.name}');
}

void main() {
  late WalletFakes fakes;
  late _Router router;
  late _Binaries binaries;
  late FakeCore core;
  late SyncProvider sync;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    core = node.core;
    sync = node.sync;
    addTearDown(sync.dispose);
    fakes = registerWalletFakes();
    router = _Router();
    binaries = _Binaries();
    GetIt.I
      ..unregister<BinaryProvider>()
      ..unregister<BitcoinConfProvider>()
      ..unregister<AccountsProvider>()
      ..registerSingleton<BinaryProvider>(binaries)
      ..registerSingleton<BitcoinConfProvider>(_Conf())
      ..registerSingleton<AppRouter>(router)
      ..registerSingleton<CoreVariantProvider>(_Variants())
      ..registerSingleton<ElectrumServerProvider>(_Electrum())
      ..registerSingleton<TorConfigProvider>(_Tor())
      ..registerSingleton<EnforcerConfProvider>(_EnforcerConf())
      ..registerSingleton<AccountsProvider>(
        AccountsProvider.fixed(
          accounts: const [],
          walletTotals: const {
            'w1': WalletTotal(sidechains: 1, totalSats: 211000000),
            'w2': WalletTotal(sidechains: 0, totalSats: 1240000000),
          },
        ),
      );
    fakes.wallets.add('w2', 'Savings');
  });

  tearDown(() async {
    SailApp.activeStyle = null;
    await GetIt.I.reset();
  });

  Finder key(String name) => find.byKey(ValueKey(name));
  Finder panelTitle(String text) => find.descendant(of: find.byType(ModernPanel), matching: find.text(text));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1160, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    await GetIt.I.get<SettingsProvider>().updateThemeStyle(SailThemeStyle.bitwindowV2);
    await GetIt.I.get<ClientSettings>().setValue(
      ThemeSetting().withValue(dark ? SailThemeValues.dark : SailThemeValues.light),
    );
    await pumpModern(
      tester,
      const SettingsPage(),
      size: size,
      phone: phone,
      dark: dark,
      wrap: (app) => SailApp(
        dense: true,
        accentColor: SailColorScheme.orange,
        log: GetIt.I.get<Logger>(),
        look: const SailAppLook(
          theme: SailThemeValues.light,
          font: SailFontValues.inter,
          fontScale: 1,
          style: SailThemeStyle.bitwindowV2,
        ),
        builder: (_) => app,
      ),
    );
    await settle(tester);
  }

  testWidgets('the settings list each section with its value, and open the first one', (tester) async {
    await show(tester);

    for (final section in SettingsPage.sections) {
      expect(key('settings_${section.label}'), findsOneWidget);
    }
    for (final value in ['Full node', 'eCash', 'Wallets, encryption and backup', 'Developer options']) {
      expect(
        find.descendant(of: find.byType(ModernCard), matching: find.text(value)),
        findsOneWidget,
        reason: value,
      );
    }
    expect(panelTitle('Node Mode'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(ModernCard).first).dx, greaterThan(0), reason: 'the page has a margin');
  });

  for (final dark in [false, true]) {
    testWidgets('each section fits its panel, ${dark ? 'dark' : 'light'}', (tester) async {
      await show(tester, dark: dark);
      for (final section in SettingsPage.sections) {
        if (section.label != 'Node Mode') {
          await tester.tap(key('settings_${section.label}'));
          await settle(tester);
        }
        expect(tester.takeException(), isNull, reason: section.label);
        expect(panelTitle(section.label), findsWidgets, reason: section.label);
        for (final old in [SailButton, SailTextField, SailBadge, ToggleThemeButton]) {
          expect(find.byType(old), findsNothing, reason: '${section.label} $old');
        }
        expect(find.byWidgetPredicate((w) => w is SailDropdownButton), findsNothing, reason: section.label);
        if (section.label == 'Appearance') {
          for (final value in ['Modern', dark ? 'Dark' : 'Light']) {
            expect(
              find.descendant(of: find.byType(ModernPanel), matching: find.text(value)),
              findsWidgets,
              reason: value,
            );
          }
        }
        if (section.label == 'Network') {
          expect(find.descendant(of: find.byType(ModernPanel), matching: find.text('eCash')), findsWidgets);
        }
        await modernShot('settings-${section.label.replaceAll(' ', '')}${dark ? '-dark' : ''}');
      }
    });
  }

  testWidgets('each section fits a phone page', (tester) async {
    for (final width in [390.0, 320.0]) {
      for (final section in SettingsPage.sections) {
        await show(tester, size: Size(width, 844), phone: true);
        expect(find.byType(ModernPanel), findsNothing);
        await tester.tap(key('settings_${section.label}'));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '${section.label} $width');
        await modernShot('settings-phone-${width.toInt()}-${section.label.replaceAll(' ', '')}');
        await tester.tap(key('modern_panel_close'));
        await settle(tester);
      }
    }
    await modernShot('settings-phone');
  });

  testWidgets('the settings fit each window', (tester) async {
    for (final width in [600.0, 780.0, 1200.0, 1584.0]) {
      await tester.pumpWidget(const SizedBox());
      await show(tester, size: Size(width, 900));
      expect(tester.takeException(), isNull, reason: '$width');
      expect(find.byType(ModernPanel), width < ModernColumns.twoColumnWidth ? findsNothing : findsOneWidget);
      await modernShot('settings-${width.toInt()}');
    }
  });

  for (final edit in ['', 'https://mine.example']) {
    testWidgets('a new network brings its own Esplora server, edit: $edit', (tester) async {
      fakes.wallets.wallets = [
        WalletData(
          version: 1,
          master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
          l1: L1Wallet(mnemonic: ''),
          sidechains: const [],
          id: 'w1',
          name: 'wallet1',
          gradient: WalletGradient.fromWalletId('w1'),
          createdAt: DateTime(2026),
          walletType: BinaryType.BINARY_TYPE_ENFORCER,
          isElectrum: true,
        ),
      ];
      final conf = GetIt.I.get<BitcoinConfProvider>() as _Conf
        ..networkOptions = [
          NetworkOption(id: 'ecash', displayName: 'eCash'),
          NetworkOption(id: 'signet', displayName: 'Signet'),
        ];
      await show(tester);
      await tester.tap(key('settings_Network'));
      await settle(tester);
      expect(find.text('https://old.example'), findsOneWidget);
      (GetIt.I.get<ElectrumServerProvider>() as _Electrum).lastError = 'ftp is not supported';
      final apply = find.widgetWithText(ModernButton, 'Apply');
      await tester.ensureVisible(apply.first);
      await tester.tap(apply.first);
      await settle(tester);
      expect(find.textContaining('ftp is not supported'), findsOneWidget);
      if (edit.isNotEmpty) {
        await tester.enterText(find.widgetWithText(TextField, 'https://old.example'), edit);
        await settle(tester);
      }

      tester
          .widget<ModernSelect<String>>(
            find.byWidgetPredicate((w) => w is ModernSelect<String> && w.selected == 'ecash'),
          )
          .onChanged!('signet');
      await settle(tester);
      expect(find.byType(NetworkSwapPage), findsOneWidget);
      conf.network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;
      (GetIt.I.get<ElectrumServerProvider>() as _Electrum).url = 'https://new.example';
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await settle(tester);
      expect(find.text(edit.isEmpty ? 'https://new.example' : edit), findsOneWidget);
      expect(find.text('https://old.example'), findsNothing);
      expect(find.textContaining('ftp is not supported'), findsNothing);
    });
  }

  testWidgets('a failed read of the server of a new network shows why', (tester) async {
    fakes.wallets.wallets = [
      WalletData(
        version: 1,
        master: MasterWallet(mnemonic: '', seedHex: '', masterKey: '', chainCode: ''),
        l1: L1Wallet(mnemonic: ''),
        sidechains: const [],
        id: 'w1',
        name: 'wallet1',
        gradient: WalletGradient.fromWalletId('w1'),
        createdAt: DateTime(2026),
        walletType: BinaryType.BINARY_TYPE_ENFORCER,
        isElectrum: true,
      ),
    ];
    final conf = GetIt.I.get<BitcoinConfProvider>() as _Conf
      ..networkOptions = [
        NetworkOption(id: 'ecash', displayName: 'eCash'),
        NetworkOption(id: 'signet', displayName: 'Signet'),
      ];
    await show(tester);
    await tester.tap(key('settings_Network'));
    await settle(tester);
    tester
        .widget<ModernSelect<String>>(find.byWidgetPredicate((w) => w is ModernSelect<String> && w.selected == 'ecash'))
        .onChanged!('signet');
    await settle(tester);
    conf.network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;
    (GetIt.I.get<ElectrumServerProvider>() as _Electrum).readFault = 'orchestrator is down';
    tester.state<NavigatorState>(find.byType(Navigator).last).pop();
    await settle(tester);
    expect(find.textContaining('orchestrator is down'), findsOneWidget);
  });

  testWidgets('a requested section opens, and a second request keeps it open', (tester) async {
    await show(tester);
    for (var i = 0; i < 2; i++) {
      SettingsPage.setSection(SettingsPage.sectionIndex('Reset'));
      await settle(tester);
      expect(panelTitle('Reset Selected'), findsOneWidget);
    }
  });

  testWidgets('a requested section opens on a phone', (tester) async {
    SettingsPage.setSection(SettingsPage.sectionIndex('Appearance'));
    await show(tester, size: const Size(390, 844), phone: true);
    expect(panelTitle('Appearance'), findsOneWidget);
  });

  testWidgets('another Bitcoin Core build asks first', (tester) async {
    final variants = GetIt.I.get<CoreVariantProvider>() as _Variants
      ..variants = [
        wmpb.CoreVariant(id: 'core', displayName: 'Bitcoin Core', installed: true),
        wmpb.CoreVariant(id: 'knots', displayName: 'Knots', installed: true),
      ];
    await show(tester);
    await tester.tap(key('settings_Network'));
    await settle(tester);
    Future<void> select() async {
      final builds = find.byWidgetPredicate(
        (w) => w is ModernSelect<String> && w.options.containsKey('knots'),
      );
      tester.widget<ModernSelect<String>>(builds).onChanged!('knots');
      await settle(tester);
      expect(find.text('Switch Bitcoin Core Variant?'), findsOneWidget);
    }

    await select();
    await modernShot('settings_variant');
    await tester.tap(find.byKey(const ValueKey('modern_panel_back')).hitTestable());
    await settle(tester);
    expect(find.text('Switch Bitcoin Core Variant?'), findsNothing);
    expect(variants.selected, isEmpty);
    await select();
    await tester.tap(key('confirm_action'));
    await settle(tester);
    expect(variants.selected, ['knots']);
  });

  testWidgets('the mode select stores the mode', (tester) async {
    await show(tester);
    await tester.tap(key('settings_Appearance'));
    await settle(tester);
    ModernSelect<SailThemeValues> mode() => tester.widget(find.byType(ModernSelect<SailThemeValues>));
    mode().onChanged!(SailThemeValues.dark);
    await settle(tester);
    expect(mode().selected, SailThemeValues.dark);
    expect((await GetIt.I.get<ClientSettings>().getValue(ThemeSetting())).value, SailThemeValues.dark);
  });

  testWidgets('the data directory has Browse and Clear', (tester) async {
    await show(tester);
    await tester.tap(key('settings_Network'));
    await settle(tester);
    expect(find.text('/Volumes/Blocks/bitcoin'), findsOneWidget);
    for (final button in ['Browse', 'Clear']) {
      expect(find.bySemanticsLabel(button), findsOneWidget, reason: button);
    }
  });

  testWidgets('Reset stays off until the user selects data', (tester) async {
    await show(tester);
    await tester.tap(key('settings_Reset'));
    await settle(tester);
    ModernButton button() => tester.widget(find.widgetWithText(ModernButton, 'Reset Selected'));
    expect(button().onPressed, isNull);

    await tester.tap(find.text('Log Files'));
    await settle(tester);
    expect(button().onPressed, isNotNull);
  });

  testWidgets('the Wallet section opens each wallet flow', (tester) async {
    fakes.wallets
      ..walletStateKnown = true
      ..encrypted = true;
    await show(tester, size: const Size(1160, 1100));
    await tester.tap(key('settings_Wallet'));
    await settle(tester);

    expect(find.text('Savings'), findsOneWidget);
    expect(find.textContaining('Active · '), findsOneWidget);
    for (final title in ['New Wallet', 'Remove Encryption', 'Create Backup', 'Restore from Backup']) {
      await tester.ensureVisible(find.text(title));
      await tester.tap(find.text(title));
      await settle(tester);
    }
    expect(router.pushed, [
      'CreateAnotherWalletRoute',
      'RemoveEncryptionRoute',
      'BackupWalletRoute',
      'RestoreWalletRoute',
    ]);
    await tester.ensureVisible(find.text('Lock Wallet'));
    await tester.tap(find.text('Lock Wallet'));
    await settle(tester);
    expect(fakes.wallets.locks, 1);
  });

  testWidgets('a wallet with no password offers to encrypt it', (tester) async {
    fakes.wallets.walletStateKnown = true;
    await show(tester, size: const Size(1160, 1100));
    await tester.tap(key('settings_Wallet'));
    await settle(tester);

    expect(find.text('Encrypt Wallet'), findsOneWidget);
    expect(find.text('Change Password'), findsNothing);
    expect(find.text('Lock Wallet'), findsNothing);
  });

  group('the wallet menu', () {
    late List<String> selected;

    Future<void> open(WidgetTester tester, {bool phone = false, bool dark = false, double height = 900}) async {
      selected = [];
      Future<void> select(String id) async => selected.add(id);
      final wallet = fakes.wallets.availableWallets.firstOrNull;
      await pumpModern(
        tester,
        Builder(
          builder: (context) => Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: phone
                  ? ModernLink('open', onTap: () => showWalletMenu(context, onSelect: select))
                  : ModernWalletPicker(wallet: wallet, onSelect: select),
            ),
          ),
        ),
        size: Size(phone ? 390 : 1000, height),
        phone: phone,
        dark: dark,
      );
      await tester.tap(phone ? find.text('open') : key('top_bar_wallet'));
      await settle(tester);
    }

    for (final dark in [false, true]) {
      testWidgets('lists the wallets and the actions, ${dark ? 'dark' : 'light'}', (tester) async {
        fakes.wallets
          ..walletStateKnown = true
          ..encrypted = true;
        (GetIt.I.get<ForkProvider>() as FakeFork).walletsWithClaims = {'w2'};
        await open(tester, dark: dark);
        await modernShot('wallet-menu${dark ? '-dark' : ''}');

        expect(tester.takeException(), isNull);
        expect(key('wallet_attention_w2'), findsOneWidget);
        expect(key('wallet_attention_w1'), findsNothing);
        for (final title in ['Savings', 'Edit Wallet', 'Create New Wallet', 'Lock Wallet']) {
          expect(find.text(title), findsOneWidget, reason: title);
        }
        await open(tester, phone: true, dark: dark);
        expect(tester.takeException(), isNull);
        await modernShot('wallet-menu-phone${dark ? '-dark' : ''}');
      });
    }

    testWidgets('selects another wallet and closes', (tester) async {
      for (final phone in [false, true]) {
        await open(tester, phone: phone);
        await tester.tap(key('wallet_menu_w2'));
        await settle(tester);
        expect(selected, ['w2']);
        expect(key('wallet_menu_w2'), findsNothing);
      }
    });

    testWidgets('a tap on the open wallet only closes the menu', (tester) async {
      await open(tester);
      await tester.tap(key('wallet_menu_w1'));
      await settle(tester);
      expect(selected, isEmpty);
      expect(key('wallet_menu_w1'), findsNothing);
    });

    testWidgets('a tap on the picker closes the open menu', (tester) async {
      await open(tester);
      await tester.tap(key('top_bar_wallet'), warnIfMissed: false);
      await settle(tester);
      expect(key('wallet_menu_w1'), findsNothing);
    });

    testWidgets('runs an action, and hides Lock with no password', (tester) async {
      fakes.wallets.walletStateKnown = true;
      await open(tester);
      expect(find.text('Lock Wallet'), findsNothing);
      await tester.tap(find.text('Create New Wallet'));
      await settle(tester);
      expect(router.pushed, ['CreateAnotherWalletRoute']);
    });

    testWidgets('scrolls in a short window', (tester) async {
      for (var i = 3; i < 14; i++) {
        fakes.wallets.add('w$i', 'Wallet $i');
      }
      await open(tester, height: 500);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Create New Wallet'));
      await tester.tap(find.text('Create New Wallet'));
      await settle(tester);
      expect(router.pushed, ['CreateAnotherWalletRoute']);
    });

    testWidgets('with no wallet it offers the three ways to get one', (tester) async {
      fakes.wallets
        ..wallets = []
        ..walletStateKnown = true;
      await open(tester);
      for (final title in ['Generate Wallet', 'Paste Seed Phrase', 'Import Descriptor']) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
    });
  });

  group('the program panel', () {
    Future<void> open(WidgetTester tester, NodeProgram program, {bool dark = false}) async {
      await pumpModern(
        tester,
        Align(
          alignment: Alignment.topRight,
          child: DaemonPanel(program: program, close: () async {}),
        ),
        size: const Size(420, 800),
        dark: dark,
      );
      await settle(tester);
    }

    testWidgets('shows a synced Bitcoin Core, its config, and stops it', (tester) async {
      await open(tester, NodeProgram.core);
      await modernShot('daemon-core');
      expect(find.text('Synced'), findsOneWidget);
      expect(find.text('Block 902 118'), findsOneWidget);

      await tester.tap(find.text('Edit bitcoin.conf'));
      await tester.tap(find.text('Stop'));
      await settle(tester);
      expect(router.pushed, ['BitcoinConfEditorRoute']);
      expect(binaries.calls, ['stop ${BitcoinCore().name}']);
    });

    testWidgets('a failed stop shows the reason', (tester) async {
      binaries.stopError = const FileSystemException('busy');
      await open(tester, NodeProgram.core);
      await tester.tap(find.text('Stop'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Could not stop Bitcoin Core'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 10));
    });

    testWidgets('shows the sync progress', (tester) async {
      sync.mainchainSyncInfo = SyncInfo(progressCurrent: 451059, progressGoal: 902118, lastBlockAt: null);
      await open(tester, NodeProgram.core, dark: true);
      await modernShot('daemon-core-sync-dark');
      expect(find.text('Syncing'), findsOneWidget);
      expect(find.text('Block 451 059 of 902 118'), findsOneWidget);
      expect(find.textContaining('451 059'), findsOneWidget, reason: 'the height shows one time');
      expect(tester.widget<ProgressBar>(find.byType(ProgressBar)).hideProgressInside, isTrue);
    });

    testWidgets('shows a failure in full, and starts the program again', (tester) async {
      core.fail('Error: the disk is full. Free some space, then start Bitcoin Core again.');
      await open(tester, NodeProgram.core);
      await modernShot('daemon-core-error');
      expect(find.textContaining('the disk is full'), findsOneWidget);
      await tester.tap(find.text('Start'));
      await settle(tester);
      expect(binaries.calls, ['restart ${BitcoinCore().name}']);
    });

    testWidgets('a remote enforcer offers no local configurator', (tester) async {
      for (final (mode, count) in [(wmpb.NodeMode.NODE_MODE_FULL, 1), (wmpb.NodeMode.NODE_MODE_LIGHT, 0)]) {
        GetIt.I.get<NodeModeProvider>().mode = mode;
        await open(tester, NodeProgram.enforcer);
        final row = find.text(count == 1 ? 'Version, paths and reinstall' : 'Repository');
        await tester.ensureVisible(row);
        await tester.tap(row);
        await settle(tester);
        final panel = tester.widget<ChainSettingsPanel>(find.byType(ChainSettingsPanel));
        expect(panel.onOpenConfConfigurator == null ? 0 : 1, count, reason: '$mode');
        await panel.close();
        await settle(tester);
      }
    });

    testWidgets('BitWindow waits for Bitcoin Core with no progress bar', (tester) async {
      sync.bitwindowdSyncInfo = SyncInfo(progressCurrent: 10, progressGoal: 20, lastBlockAt: null, waitsForCore: true);
      await open(tester, NodeProgram.bitwindow);
      expect(find.text('Waiting'), findsOneWidget);
      expect(find.text('Waits for Bitcoin Core'), findsOneWidget);
      expect(find.byType(ProgressBar), findsNothing);
    });

    testWidgets('the enforcer and BitWindow fit', (tester) async {
      for (final program in [NodeProgram.enforcer, NodeProgram.bitwindow]) {
        await open(tester, program);
        expect(tester.takeException(), isNull);
        expect(find.text('Stop'), findsOneWidget);
        await modernShot('daemon-${program.name}');
      }
    });
  });
}
