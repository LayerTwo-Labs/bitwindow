import 'package:bitwindow/pages/settings/settings_soft_forks.dart';
import 'package:bitwindow/pages/settings_page.dart';
import 'package:bitwindow/soft_forks/soft_forks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

class _Binaries extends ChangeNotifier implements BinaryProvider {
  bool up = false;
  bool starting = false;
  bool stopping = false;
  String? crashed;

  @override
  List<Binary> binaries = [Enforcer()];

  @override
  bool isConnected(Binary binary) => up;

  @override
  bool isInitializing(Binary binary) => starting;

  @override
  bool isStopping(Binary binary) => stopping;

  @override
  String? connectionError(Binary binary) => crashed;

  @override
  String? startupError(Binary binary) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NodeMode extends ChangeNotifier implements NodeModeProvider {
  @override
  wmpb.NodeMode mode = wmpb.NodeMode.NODE_MODE_FULL;

  @override
  bool remoteEnforcerAvailable = false;

  @override
  bool get isFull => mode == wmpb.NodeMode.NODE_MODE_FULL;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sync extends ChangeNotifier implements SyncProvider {
  @override
  SyncInfo? enforcerSyncInfo;

  @override
  String? enforcerError;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Binaries binaries;
  late _NodeMode nodeMode;
  late _Sync sync;

  setUp(() async {
    await GetIt.I.reset();
    binaries = _Binaries();
    nodeMode = _NodeMode();
    GetIt.I.registerSingleton<BinaryProvider>(binaries);
    GetIt.I.registerSingleton<NodeModeProvider>(nodeMode);
    sync = _Sync();
    GetIt.I.registerSingleton<SyncProvider>(sync);
  });

  tearDown(() => GetIt.I.reset());

  group('softForkStatus', () {
    test('BIP360+ is coming soon, whatever the enforcer does', () {
      binaries.up = true;
      expect(softForkStatus(bip360).label, 'Coming soon');
      expect(softForkStatus(bip360).tone, SailStatusTone.neutral);
    });

    test('a connected enforcer enforces BIP300301', () {
      binaries.up = true;
      final status = softForkStatus(bip300301);
      expect(status.label, 'Enforcing');
      expect(status.tone, SailStatusTone.success);
    });

    test('an enforcer that starts or stops shows a warning', () {
      binaries.starting = true;
      expect(softForkStatus(bip300301).label, 'Starting');
      binaries.stopping = true;
      expect(softForkStatus(bip300301).label, 'Stopping');
      expect(softForkStatus(bip300301).tone, SailStatusTone.warning);
    });

    test('a crashed enforcer shows its error', () {
      binaries.crashed = 'exit status 1';
      final status = softForkStatus(bip300301);
      expect(status.label, 'Not running');
      expect(status.detail, 'exit status 1');
      expect(status.tone, SailStatusTone.error);
    });

    test('light mode with no remote enforcer is off', () {
      nodeMode.mode = wmpb.NodeMode.NODE_MODE_LIGHT;
      expect(softForkStatus(bip300301).label, 'Off');
    });

    test('light mode shows enforcing only when the remote enforcer answers at the tip', () {
      nodeMode
        ..mode = wmpb.NodeMode.NODE_MODE_LIGHT
        ..remoteEnforcerAvailable = true;
      expect(softForkStatus(bip300301).label, 'Connecting');
      expect(softForkStatus(bip300301).tone, SailStatusTone.warning);

      sync.enforcerSyncInfo = SyncInfo(progressCurrent: 100, progressGoal: 200, lastBlockAt: null);
      expect(softForkStatus(bip300301).label, 'Syncing');

      sync.enforcerSyncInfo = SyncInfo(progressCurrent: 200, progressGoal: 200, lastBlockAt: null);
      final status = softForkStatus(bip300301);
      expect(status.label, 'Enforcing');
      expect(status.detail, startsWith('Remote Enforcer'));
      expect(status.tone, SailStatusTone.success);

      sync.enforcerError = 'connection refused';
      expect(softForkStatus(bip300301).label, 'Not reachable');
      expect(softForkStatus(bip300301).tone, SailStatusTone.error);
    });
  });

  test('BIP300301 is the one default, and BIP360+ cannot turn on yet', () {
    expect(softForks.where((f) => f.byDefault), [bip300301]);
    expect(bip360.comingSoon, isTrue);
    expect(bip300301.comingSoon, isFalse);
  });

  test('Soft forks sits after Network in the settings, and a label finds its section', () {
    final labels = SettingsPage.sections.map((s) => s.label).toList();
    expect(labels.indexOf('Soft Forks'), labels.indexOf('Network') + 1);
    expect(SettingsPage.sectionIndex('Soft Forks'), labels.indexOf('Soft Forks'));
    expect(SettingsPage.sectionIndex('Reset'), labels.indexOf('Reset'));
  });

  testWidgets('the settings show a card per soft fork: BIP300301 on by default, BIP360+ coming soon', (tester) async {
    binaries.up = true;
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.bitwindowV2,
          ),
          child: const Scaffold(body: SingleChildScrollView(child: SettingsSoftForks())),
        ),
      ),
    );

    final bip300301Card = find.byKey(const ValueKey('soft_fork_BIP300301'));
    final bip360Card = find.byKey(const ValueKey('soft_fork_BIP360+'));
    expect(bip300301Card, findsOneWidget);
    expect(bip360Card, findsOneWidget);

    expect(find.descendant(of: bip300301Card, matching: find.text('Default')), findsOneWidget);
    expect(find.descendant(of: bip300301Card, matching: find.textContaining('Enforcing')), findsOneWidget);
    expect(find.descendant(of: bip300301Card, matching: find.byType(SailToggle)), findsOneWidget);

    expect(find.descendant(of: bip360Card, matching: find.byType(SailToggle)), findsNothing);
    expect(find.descendant(of: bip360Card, matching: find.text('Coming soon')), findsOneWidget);
    for (final scheme in ['ML-DSA-65', 'ML-DSA-87', 'SLH-DSA-SHA2-192s', 'SLH-DSA-SHAKE-256s']) {
      expect(find.descendant(of: bip360Card, matching: find.textContaining(scheme)), findsOneWidget);
    }
  });
}
