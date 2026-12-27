import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

class _Connection extends RPCConnection {
  _Connection(BinaryType type) : super(binaryType: type);

  @override
  bool get connected => true;

  @override
  Future<List<String>> binaryArgs() async => ['-signet', '-rpcpassword=secret', '-txindex=1'];

  @override
  Future<void> stopRPC() async {}

  @override
  Future<(double, double)> balance() async => (0.0, 0.0);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Orchestrator implements OrchestratorRPC {
  final targets = <String>[];
  StreamController<ResetToBlockResponse> resets = StreamController();
  String enforcerError = '';

  @override
  Future<GetBinaryVersionResponse> getBinaryVersion(String name, {bool forceBackend = false}) async =>
      GetBinaryVersionResponse(version: 'v30.2.0', binaryPath: '/Users/me/Library/BitWindow/assets/bin/bitcoind');

  @override
  Future<GetSyncStatusResponse> getSyncStatus() async => GetSyncStatusResponse(
    mainchain: ChainSync(blocks: 979500),
    enforcer: ChainSync(blocks: 979480, error: enforcerError),
  );

  @override
  Stream<ResetToBlockResponse> resetToBlock({required String target, int enforcerWaitSeconds = 0}) {
    targets.add(target);
    return resets.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_SIGNET;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _EnforcerConf extends ChangeNotifier implements EnforcerConfProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late _Orchestrator orchestrator;

  setUpAll(loadModernFonts);

  setUp(() async {
    final getIt = GetIt.instance;
    await getIt.reset();
    orchestrator = _Orchestrator();
    getIt.registerSingleton<Logger>(Logger(level: Level.off));
    getIt.registerSingleton<BitcoinConfProvider>(_Conf());
    getIt.registerSingleton<EnforcerConfProvider>(_EnforcerConf());
    getIt.registerSingleton<OrchestratorRPC>(orchestrator);
    getIt.registerSingleton<BinaryProvider>(
      BinaryProvider.test(appDir: Directory.systemTemp, binaries: [BitcoinCore(), Enforcer()]),
    );
  });

  tearDown(() async => GetIt.instance.reset());

  Future<void> open(
    WidgetTester tester, {
    BinaryType type = BinaryType.BINARY_TYPE_BITCOIND,
    bool remote = false,
    VoidCallback? onConf,
    String window = 'desktop',
  }) async {
    final (:size, :phone, :dark) = modernWindows[window]!;
    await pumpModern(
      tester,
      size: size,
      phone: phone,
      dark: dark,
      shell: true,
      ModernColumns(
        child: Builder(
          builder: (context) => Align(
            alignment: Alignment.topLeft,
            child: ModernLink(
              'open',
              onTap: () => showChainSettings(
                context,
                connection: _Connection(type),
                onOpenConfConfigurator: onConf,
                remote: remote,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> openReset(WidgetTester tester) async {
    await tester.tap(find.text('Reset to Block'));
    await tester.pumpAndSettle();
  }

  Future<void> startReset(WidgetTester tester, String target) async {
    await openReset(tester);
    await tester.enterText(find.byType(TextField), target);
    await tester.tap(find.widgetWithText(ModernButton, 'Reset to Block'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm_action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  for (final window in modernWindows.keys) {
    testWidgets('Bitcoin Core on $window', (tester) async {
      await open(tester, window: window, onConf: () {});
      await modernShot('chain-settings-$window');
      expect(tester.takeException(), isNull);
      expect(find.byType(ChainSettingsModal), findsNothing);
      expect(find.text('v30.2.0'), findsOneWidget);
      expect(find.text('979 500'), findsOneWidget);
      expect(find.text('979 480'), findsOneWidget);
      expect(find.textContaining('secret'), findsNothing);
      await openReset(tester);
      await modernShot('chain-reset-$window');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tap copies a path', (tester) async {
    final copied = watchClipboard(tester);
    await open(tester);
    await tester.ensureVisible(find.text('Binary Asset Path'));
    await tester.tap(find.text('Binary Asset Path'));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(copied, ['/Users/me/Library/BitWindow/assets/bin/bitcoind']);
  });

  testWidgets('the "…" menu closes the panel and opens the configurator', (tester) async {
    var opened = 0;
    await open(tester, onConf: () => opened++);
    await tester.tap(find.byKey(const ValueKey('modern_panel_menu')));
    await tester.pumpAndSettle();
    expect(find.text('Wipe and Reinstall'), findsOneWidget);
    await tester.tap(find.text('Open Configurator'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.byType(ChainSettingsPanel), findsNothing);
  });

  testWidgets('a remote enforcer shows no local binary, no reset and no menu', (tester) async {
    await open(tester, type: BinaryType.BINARY_TYPE_ENFORCER, remote: true);
    await modernShot('chain-settings-remote');
    expect(find.text('Remote validator'), findsOneWidget);
    expect(find.text('Repository'), findsOneWidget);
    for (final text in ['Version', 'Paths', 'Installed At', 'Reset to Block', 'Hash verification']) {
      expect(find.text(text), findsNothing);
    }
    expect(find.byKey(const ValueKey('modern_panel_menu')), findsNothing);
  });

  testWidgets('a local enforcer has no reset', (tester) async {
    await open(tester, type: BinaryType.BINARY_TYPE_ENFORCER);
    expect(find.text('Version'), findsOneWidget);
    expect(find.text('Reset to Block'), findsNothing);
  });

  testWidgets('a stopped enforcer has no height', (tester) async {
    orchestrator.enforcerError = 'not running';
    await open(tester);
    expect(find.text('Unavailable'), findsOneWidget);
  });

  testWidgets('a reset with no target marks the field and asks nothing', (tester) async {
    await open(tester);
    await openReset(tester);
    await tester.tap(find.widgetWithText(ModernButton, 'Reset to Block'));
    await tester.pumpAndSettle();
    expect(find.text('Give a height or a block hash.'), findsOneWidget);
    expect(find.byKey(const ValueKey('confirm_panel')), findsNothing);
    await tester.enterText(find.byType(TextField), '979400');
    await tester.pump();
    expect(find.text('Give a height or a block hash.'), findsNothing);
  });

  testWidgets('Back on the confirm starts no reset', (tester) async {
    await open(tester);
    await openReset(tester);
    await tester.enterText(find.byType(TextField), '979400');
    await tester.tap(find.widgetWithText(ModernButton, 'Reset to Block'));
    await tester.pumpAndSettle();
    await modernShot('chain-reset-confirm');
    expect(find.text('Reset to Block 979 400?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('modern_panel_back')));
    await tester.pumpAndSettle();
    expect(orchestrator.targets, isEmpty);
    expect(find.text('979400'), findsOneWidget);
  });

  testWidgets('a reset shows its steps, then the result and the new heights', (tester) async {
    await open(tester);
    await startReset(tester, ' 979400 ');
    expect(orchestrator.targets, ['979400']);
    expect(tester.widget<ModernField>(find.byType(ModernField)).enabled, isFalse);

    orchestrator.resets.add(
      ResetToBlockResponse(
        phase: ResetPhase.RESET_PHASE_SYNC_FORWARD,
        message: 'Core is at 979 420 of 979 500.',
        blocksDone: 20,
        blocksTotal: 100,
        coreHeight: 979420,
      ),
    );
    await tester.pump();
    await tester.pump();
    await modernShot('chain-reset-run');
    expect(find.text('Moves Back'), findsOneWidget);
    expect(find.byType(ProgressBar), findsOneWidget);
    expect(find.text('Core is at 979 420 of 979 500.'), findsOneWidget);

    orchestrator.resets.add(
      ResetToBlockResponse(
        phase: ResetPhase.RESET_PHASE_DONE,
        done: true,
        message: 'The chain is back at 979 500.',
        coreHeight: 979500,
        enforcerChecked: true,
        enforcerHeight: 979500,
      ),
    );
    await orchestrator.resets.close();
    await tester.pumpAndSettle();
    await modernShot('chain-reset-done');
    expect(find.text('The chain is back at 979 500.'), findsOneWidget);
    expect(find.text("The enforcer sits on Core's chain at 979 500."), findsOneWidget);
    expect(tester.widget<ModernField>(find.byType(ModernField)).controller.text, isEmpty);
  });

  testWidgets('a failed reset shows why and keeps the target', (tester) async {
    await open(tester, window: 'phone');
    await startReset(tester, '99999999');
    orchestrator.resets.addError('no block at height 99999999');
    await tester.pump();
    await tester.pumpAndSettle();
    await modernShot('chain-reset-error');
    expect(find.text('No block at height 99999999'), findsOneWidget);
    expect(find.text('99999999'), findsOneWidget);
    expect(tester.widget<ModernField>(find.byType(ModernField)).enabled, isTrue);
  });
}
