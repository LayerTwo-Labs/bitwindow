import 'dart:async';
import 'dart:io';

import 'package:bitwindow/widgets/modern_node_mode.dart';
import 'package:bitwindow/widgets/node_mode_chip.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/orchestrator/v1/orchestrator.pb.dart' as orch_pb;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import '../../sail_ui/test/modern_harness.dart';

class _FakeConf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_ECASH;

  @override
  bool hasPrivateBitcoinConf = false;

  bool dataDir = false;
  Completer<void>? saveGate;

  @override
  Future<void> updateDataDir(String? dataDir, {required BitcoinNetwork forNetwork}) async {
    await saveGate?.future;
    this.dataDir = dataDir != null;
  }

  @override
  Future<void> commitNetworkChange(BitcoinNetwork newNetwork) async {}

  @override
  bool get mustSelectDatadir => !dataDir;

  @override
  bool hasDataDirFor(BitcoinNetwork network) => dataDir;

  @override
  Future<void> loadConfig({bool isFirst = false, bool userInitiated = false}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePicker extends FilePickerPlatform {
  _FakePicker(this.path);

  final String path;

  @override
  Future<Uri?> pickDirectory({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => Uri.directory(path);
}

class _FakeWallet implements OrchestratorWalletRPC {
  final List<wmpb.NodeMode> selections = [];

  @override
  Future<void> setNodeMode(wmpb.NodeMode next) async => selections.add(next);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrchestrator implements OrchestratorRPC {
  @override
  final _FakeWallet wallet = _FakeWallet();

  final List<String> starts = [];

  @override
  Future<orch_pb.StartWithL1Response> startWithL1(
    String target, {
    List<String>? targetArgs,
    Map<String, String>? targetEnv,
    List<String>? coreArgs,
    List<String>? enforcerArgs,
    bool immediate = false,
    bool forceBackend = false,
  }) async {
    starts.add(target);
    return orch_pb.StartWithL1Response();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CoreWallet extends ChangeNotifier implements WalletReaderProvider {
  @override
  WalletData? get activeWallet => _CoreWalletData();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CoreWalletData implements WalletData {
  @override
  bool get isElectrum => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _host(Widget child, {SailThemeStyle style = SailThemeStyle.classic}) => SailTheme(
  data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style),
  child: MaterialApp(
    home: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  late _FakeConf conf;
  late _FakeOrchestrator orchestrator;
  late NodeModeProvider nodeMode;

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    conf = _FakeConf();
    GetIt.I.registerSingleton<BitcoinConfProvider>(conf);
    orchestrator = _FakeOrchestrator();
    GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator);
    nodeMode = NodeModeProvider()
      ..mode = wmpb.NodeMode.NODE_MODE_LIGHT
      ..localBuildsAvailable = true;
    GetIt.I.registerSingleton<NodeModeProvider>(nodeMode);
  });

  tearDown(() async => GetIt.I.reset());

  Future<void> pump(WidgetTester tester, Widget child, {SailThemeStyle style = SailThemeStyle.classic}) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(child, style: style));
    await tester.pump();
  }

  /// Taps [browse], and waits until the write test of the directory ends.
  Future<void> pickDirectory(WidgetTester tester, Finder browse, String path) async {
    await tester.runAsync(() async {
      await tester.tap(browse);
      for (var i = 0; i < 100 && find.text(path).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
  }

  testWidgets('the chip names the mode and follows a switch', (tester) async {
    await pump(tester, const NodeModeChip());
    expect(find.text('Light'), findsOneWidget);

    nodeMode.mode = wmpb.NodeMode.NODE_MODE_FULL;
    nodeMode.notifyListeners();
    await tester.pump();
    expect(find.text('Full Node'), findsOneWidget);
  });

  testWidgets('a click opens the popover with both mode cards', (tester) async {
    await pump(tester, const NodeModeChip());

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    expect(find.text('Node Mode'), findsOneWidget);
    expect(find.byType(NodeModeCard), findsNWidgets(2));

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Node Mode'), findsNothing);
  });

  testWidgets('full mode with no data directory asks for one first', (tester) async {
    await pump(tester, NodeModePopover(onDone: () {}));

    await tester.tap(find.text('Full Node'));
    await tester.pump();
    expect(find.widgetWithText(SailButton, 'Confirm Node Mode'), findsWidgets);

    await tester.tap(find.widgetWithText(SailButton, 'Confirm Node Mode').first);
    await tester.pump();
    await tester.pump();

    expect(find.text('Configure Data Directory'), findsOneWidget);
    expect(find.text('No directory selected'), findsOneWidget);
    final next = tester.widgetList<SailButton>(find.widgetWithText(SailButton, 'Continue')).first;
    expect(next.disabled, isTrue);
    expect(orchestrator.wallet.selections, isEmpty);

    await tester.tap(find.byType(SailIconBoxButton));
    await tester.pump();
    expect(find.text('Node Mode'), findsOneWidget);
  });

  testWidgets('full mode with a data directory switches at once', (tester) async {
    conf.dataDir = true;
    var done = 0;
    await pump(tester, NodeModePopover(onDone: () => done++));

    await tester.tap(find.text('Full Node'));
    await tester.pump();
    await tester.tap(find.widgetWithText(SailButton, 'Switch to Full Node').first);
    await tester.pump();
    await tester.pump();

    expect(orchestrator.wallet.selections, [wmpb.NodeMode.NODE_MODE_FULL]);
    expect(nodeMode.isFull, isTrue);
    expect(done, 1);
  });

  testWidgets('a full mode install with no directory opens on the data directory page', (tester) async {
    nodeMode.mode = wmpb.NodeMode.NODE_MODE_FULL;
    await pump(tester, NodeModePopover(onDone: () {}, dataDirFirst: true));

    expect(find.text('Configure Data Directory'), findsOneWidget);
  });

  testWidgets('a boot request opens the mounted chip on the data directory page', (tester) async {
    nodeMode.mode = wmpb.NodeMode.NODE_MODE_FULL;
    await pump(tester, const NodeModeChip());

    NodeModeChip.open(dataDir: true);
    await tester.pumpAndSettle();
    expect(find.text('Configure Data Directory'), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Configure Data Directory'), findsNothing);

    await tester.tap(find.text('Full Node'));
    await tester.pumpAndSettle();
    expect(find.text('Node Mode'), findsOneWidget, reason: 'a plain click opens the mode cards');

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
  });

  testWidgets('a full mode install with no directory can still reach the directory page', (tester) async {
    nodeMode.mode = wmpb.NodeMode.NODE_MODE_FULL;
    await pump(tester, NodeModePopover(onDone: () {}));

    final confirm = tester.widgetList<SailButton>(find.widgetWithText(SailButton, 'Confirm Node Mode')).first;
    expect(confirm.disabled, isFalse);

    await tester.tap(find.widgetWithText(SailButton, 'Confirm Node Mode').first);
    await tester.pump();
    expect(find.text('Configure Data Directory'), findsOneWidget);
  });

  testWidgets('the popover stays inside the window at the right edge', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _host(const Align(alignment: Alignment.bottomRight, child: NodeModeChip())),
    );
    await tester.pump();

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    final popover = tester.getRect(find.byType(NodeModePopover));
    expect(popover.right, lessThanOrEqualTo(800));
    expect(popover.left, greaterThanOrEqualTo(0));

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
  });

  testWidgets('a click outside does not drop a switch that saves the directory', (tester) async {
    final dir = Directory.systemTemp.createTempSync('node-mode-dir');
    addTearDown(() => dir.deleteSync(recursive: true));
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _FakePicker(dir.path);
    addTearDown(() => FilePickerPlatform.instance = previous);

    nodeMode.mode = wmpb.NodeMode.NODE_MODE_FULL;
    await pump(tester, const NodeModeChip());
    NodeModeChip.open(dataDir: true);
    await tester.pumpAndSettle();

    await pickDirectory(tester, find.widgetWithText(SailButton, 'Browse').first, dir.path);
    expect(find.text(dir.path), findsOneWidget);

    conf.saveGate = Completer<void>();
    await tester.tap(find.widgetWithText(SailButton, 'Continue').first);
    await tester.pump();

    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    expect(find.text('Configure Data Directory'), findsOneWidget, reason: 'the save holds the popover open');

    await tester.tap(find.text('Full Node').first, warnIfMissed: false);
    await tester.pump();
    expect(find.text('Configure Data Directory'), findsOneWidget, reason: 'the chip does not close it either');

    conf.saveGate!.complete();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(orchestrator.wallet.selections, [wmpb.NodeMode.NODE_MODE_FULL]);
    expect(find.text('Configure Data Directory'), findsNothing);
  });

  for (final alignment in [Alignment.bottomLeft, Alignment.bottomCenter, Alignment.bottomRight]) {
    testWidgets('a narrow window keeps the popover inside both edges at $alignment', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_host(Align(alignment: alignment, child: const NodeModeChip())));
      await tester.pump();

      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();

      final popover = tester.getRect(find.byType(NodeModePopover));
      expect(popover.left, greaterThanOrEqualTo(0));
      expect(popover.right, lessThanOrEqualTo(360));

      await tester.tapAt(const Offset(180, 5));
      await tester.pumpAndSettle();
    });
  }

  test('a full mode that loads late still asks for its data directory once', () {
    var opens = 0;
    final watch = FullModeDataDirWatch(mode: nodeMode, conf: conf, open: () => opens++)..start();
    addTearDown(watch.dispose);
    expect(opens, 0, reason: 'light mode needs no directory');

    nodeMode.mode = wmpb.NodeMode.NODE_MODE_FULL;
    nodeMode.notifyListeners();
    expect(opens, 1);

    nodeMode.notifyListeners();
    expect(opens, 1, reason: 'one prompt for one missing directory');

    conf.dataDir = true;
    conf.notifyListeners();
    conf.dataDir = false;
    conf.notifyListeners();
    expect(opens, 2, reason: 'a directory that goes away asks again');
  });

  group('Modern', () {
    Finder key(String key) => find.byKey(ValueKey(key));

    setUpAll(loadModernFonts);

    Future<void> openPanel(WidgetTester tester, {String window = 'desktop', bool dataDir = false}) async {
      final (:size, :phone, :dark) = modernWindows[window]!;
      await pumpModern(
        tester,
        ModernColumns(
          child: Builder(
            builder: (context) => GestureDetector(
              onTap: () => showNodeModePanel(context, dataDir: dataDir),
              child: const ModernText('Open'),
            ),
          ),
        ),
        size: size,
        phone: phone,
        dark: dark,
        shell: true,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    for (final window in modernWindows.keys) {
      testWidgets('the node mode panel fits $window', (tester) async {
        await openPanel(tester, window: window);
        expect(key('node_mode_light'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await modernShot('node_mode_$window');

        await tap(tester, key('node_mode_full'));
        await tap(tester, find.text('Confirm Node Mode'));
        expect(find.text('No directory selected'), findsOneWidget);
        expect(tester.widget<ModernButton>(find.widgetWithText(ModernButton, 'Continue')).onPressed, isNull);
        expect(orchestrator.wallet.selections, isEmpty);
        expect(tester.takeException(), isNull);
        await modernShot('node_mode_datadir_$window');

        await tap(tester, key('modern_panel_back'));
        expect(key('node_mode_light'), findsOneWidget);
      });
    }

    testWidgets('full mode with a data directory switches at once and closes the panel', (tester) async {
      conf.dataDir = true;
      await openPanel(tester);
      await tap(tester, key('node_mode_full'));
      await tap(tester, find.text('Switch to Full Node'));
      expect(orchestrator.wallet.selections, [wmpb.NodeMode.NODE_MODE_FULL]);
      expect(key('node_mode_panel'), findsNothing);
    });

    testWidgets('a Bitcoin Core wallet refuses light mode', (tester) async {
      nodeMode.mode = wmpb.NodeMode.NODE_MODE_FULL;
      conf.dataDir = true;
      GetIt.I.registerSingleton<WalletReaderProvider>(_CoreWallet());
      await openPanel(tester);
      await tap(tester, key('node_mode_light'));
      await tap(tester, find.text('Switch to Light Mode'));
      expect(find.textContaining('Switch to an Electrum wallet first.'), findsOneWidget);
      expect(orchestrator.wallet.selections, isEmpty);
      await modernShot('node_mode_refused');
    });

    testWidgets('a save holds the panel open until the switch is done', (tester) async {
      final dir = Directory.systemTemp.createTempSync('node-mode-modern-dir');
      addTearDown(() => dir.deleteSync(recursive: true));
      final previous = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _FakePicker(dir.path);
      addTearDown(() => FilePickerPlatform.instance = previous);

      nodeMode.mode = wmpb.NodeMode.NODE_MODE_FULL;
      await openPanel(tester, dataDir: true);
      await pickDirectory(tester, find.text('Data Directory'), dir.path);
      expect(find.text(dir.path), findsOneWidget);

      conf.saveGate = Completer<void>();
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.tap(key('modern_panel_back'), warnIfMissed: false);
      await tester.tap(find.text('Open'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(key('node_mode_datadir'), findsOneWidget);

      conf.saveGate!.complete();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(orchestrator.wallet.selections, [wmpb.NodeMode.NODE_MODE_FULL]);
      expect(key('node_mode_datadir'), findsNothing);
    });
  });
}
