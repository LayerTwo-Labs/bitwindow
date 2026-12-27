import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/modern_sidechain_shell.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:sidechain_core/providers/price_provider.dart';

import '../modern_harness.dart';

class _Module extends SidechainModule {
  @override
  Sidechain get chain => Thunder();

  @override
  String get appName => 'Thunder';

  @override
  List<ShellTab> get tabs => const [
    ShellTab(label: 'Swaps', route: NamedRoute('SwapsTabRoute'), modernIcon: SailSVGAsset.shuffle),
    ShellTab(label: 'Markets', route: NamedRoute('MarketsTabRoute')),
  ];

  @override
  List<ChainAction> get homeActions => const [
    ChainAction(label: 'Markets', icon: SailSVGAsset.scatterChart, chainTab: 1),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Connection extends ChangeNotifier implements RPCConnection {
  _Connection(this.binary);

  @override
  Binary binary;

  @override
  bool connected = true;

  @override
  bool initializingBinary = false;

  @override
  bool stoppingBinary = false;

  @override
  String? connectionError;

  @override
  String? startupError;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Core extends _Connection implements BitcoindConnection {
  _Core() : super(BitcoinCore());
}

class _Enforcer extends _Connection implements EnforcerRPC {
  _Enforcer() : super(Enforcer());
}

class _EnforcerConf extends ChangeNotifier implements EnforcerConfProvider {
  @override
  EnforcerConfig? currentConfig;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallet extends ChangeNotifier implements WalletReaderProvider {
  @override
  bool get hasNoWallet => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Balance extends ChangeNotifier implements BalanceProvider {
  @override
  String? get error => null;

  @override
  double get balance => 1.5;

  @override
  double get pendingBalance => 0;

  @override
  double get maturingBalance => 0;

  @override
  bool get initialized => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Price extends ChangeNotifier implements PriceProvider {
  @override
  double toUsd(double amount) => amount * 100;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Update extends ChangeNotifier implements UpdateProvider {
  @override
  bool get updateAvailable => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final module = _Module();
  final index = ShellTabIndex.of(module);
  final thunder = _Connection(Thunder());

  setUpAll(loadModernFonts);

  setUp(() async {
    final log = Logger(level: Level.off);
    GetIt.I.registerSingleton<Logger>(log);
    GetIt.I.registerSingleton<ClientSettings>(ClientSettings(store: MemoryStore(), log: log));
    GetIt.I.registerSingleton<BitwindowClientSettings>(BitwindowClientSettings(store: MemoryStore(), log: log));
    GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
    GetIt.I.registerSingleton<BinaryProvider>(
      BinaryProvider.test(appDir: Directory.systemTemp, binaries: [BitcoinCore(), Enforcer(), Thunder()]),
    );
    GetIt.I.registerSingleton<LogProvider>(LogProvider());
    GetIt.I.registerSingleton<BitcoinConfProvider>(FakeEcashConf());
    GetIt.I.registerSingleton<EnforcerConfProvider>(_EnforcerConf());
    GetIt.I.registerSingleton<WalletReaderProvider>(_Wallet());
    GetIt.I.registerSingleton<BitcoindConnection>(_Core());
    GetIt.I.registerSingleton<EnforcerRPC>(_Enforcer());
    GetIt.I.registerSingleton<SyncProvider>(
      SyncProvider(
        startTimer: false,
        additionalConnection: SyncConnection(rpc: thunder, name: 'Thunder'),
      ),
    );
    GetIt.I.registerSingleton<BalanceProvider>(_Balance());
    GetIt.I.registerSingleton<PriceProvider>(_Price());
    GetIt.I.registerSingleton<UpdateProvider>(_Update());
    GetIt.I.registerSingleton<FormatterProvider>(FormatterProvider(GetIt.I.get<SettingsProvider>()));
    GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
  });

  tearDown(() => GetIt.I.reset());

  Widget shell({int? active, void Function(int index)? onSelect, bool locked = false}) => ModernSidechainShell(
    module: module,
    activeIndex: active ?? index.homepage,
    onSelect: onSelect ?? (_) {},
    status: [
      BottomNav(
        endWidgets: const [],
        additionalConnection: ConnectionMonitor(rpc: thunder, name: 'Thunder'),
        mainchainInfo: false,
        onlyShowAdditional: true,
        navigateToLogs: (_, _, _) {},
      ).modernStatus(),
    ],
    onSearch: () {},
    locked: locked,
    child: const QtPage(
      child: ModernCard(child: SizedBox(height: 300, width: double.infinity)),
    ),
  );

  for (final MapEntry(:key, value: window) in modernWindows.entries) {
    testWidgets('the shell fits: $key', (tester) async {
      await pumpModern(tester, shell(), size: window.size, phone: window.phone, dark: window.dark);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final status = find.descendant(of: find.byType(ModernStatusPill), matching: find.byType(RichText));
      expect(tester.renderObject<RenderParagraph>(status).didExceedMaxLines, isFalse);
      await modernShot('sidechain_shell_$key');
    });
  }

  testWidgets('the side nav opens every page', (tester) async {
    final opened = <int>[];
    await pumpModern(tester, shell(onSelect: opened.add));
    for (final label in ['Overview', 'Explorer', 'Swaps', 'Markets', 'Parent Chain', 'Console', 'Settings']) {
      await tester.tap(find.text(label));
    }
    expect(opened, [
      index.homepage,
      index.explorer,
      index.chainTab(0),
      index.chainTab(1),
      index.parentChain,
      index.console,
      index.settings,
    ]);
  });

  testWidgets('a tab has its Modern icon, else the icon of its home button', (tester) async {
    await pumpModern(tester, shell());
    final icons = {
      for (final page in tester.widgetList<ModernNavPage>(find.byType(ModernNavPage))) page.label: page.icon,
    };
    expect(icons['Markets'], SailSVGAsset.scatterChart);
    expect(icons['Swaps'], SailSVGAsset.shuffle);
  });

  testWidgets('Parent Chain stays selected on BMM', (tester) async {
    await pumpModern(tester, shell(active: index.bmm));
    final selected = tester.widgetList<ModernNavPage>(find.byType(ModernNavPage)).where((page) => page.selected);
    expect(selected.map((page) => page.label), ['Parent Chain']);
  });

  testWidgets('a narrow window lists the other pages under More', (tester) async {
    final opened = <int>[];
    await pumpModern(tester, shell(onSelect: opened.add), size: const Size(390, 844), phone: true);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await modernShot('sidechain_shell_more');
    await tester.tap(find.text('Markets'));
    await tester.pumpAndSettle();
    expect(opened, [index.chainTab(1)]);
  });

  testWidgets('the status pill opens the daemon status in a panel', (tester) async {
    await pumpModern(tester, shell());
    await tester.tap(find.byType(ModernStatusPill));
    await tester.pumpAndSettle();
    expect(find.text('Daemon Status'), findsOneWidget);
    expect(find.byType(DaemonConnectionCard), findsWidgets);
    await modernShot('sidechain_shell_status');
  });

  testWidgets('the edit of the home page hides the bar and locks the nav', (tester) async {
    final opened = <int>[];
    await pumpModern(tester, shell(onSelect: opened.add, locked: true));
    expect(find.byType(ModernStatusPill), findsNothing);
    await tester.tap(find.text('Console'), warnIfMissed: false);
    expect(opened, isEmpty);
  });
}
