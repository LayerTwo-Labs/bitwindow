import 'dart:io';
import 'dart:ui' as ui;

import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/sidechain_homepage_provider.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'test_utils.dart';

class _Binaries extends ChangeNotifier implements BinaryProvider {
  final List<Binary> downloads = [];
  final List<String> starts = [];
  Object? failure;

  @override
  List<Binary> binaries = [];

  @override
  bool isConnected(Binary binary) => false;

  @override
  bool isInitializing(Binary binary) => false;

  @override
  String? connectionError(Binary binary) => null;

  @override
  String? startupError(Binary binary) => null;

  @override
  bool isStopping(Binary binary) => false;

  @override
  bool isSidechainUp(Binary binary) => false;

  @override
  bool hasWindow(Binary binary) => false;

  @override
  Future<void> start(Binary binary, {bool background = false}) async => starts.add('${binary.name} $background');

  @override
  Future<void> download(Binary binary, {bool shouldUpdate = false}) async {
    if (failure != null) {
      throw failure!;
    }
    downloads.add(binary);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Balance extends ChangeNotifier implements SidechainBalanceProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Phone extends ChangeNotifier implements NodeModeProvider {
  @override
  bool get localBuildsAvailable => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Slots extends ChangeNotifier implements SidechainProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// The button spins while it waits on the dialog, so pumpAndSettle never ends.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

const _screenKey = ValueKey('chain-stopped-screen');

Future<void> _capture(WidgetTester tester, String name) async {
  const directory = String.fromEnvironment('QA_SCREEN_DIR');
  if (directory.isEmpty) {
    return;
  }
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_screenKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await Directory(directory).create(recursive: true);
      await File('$directory/$name.png').writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  late _Binaries binaries;

  setUpAll(() async {
    if (const String.fromEnvironment('QA_SCREEN_DIR').isNotEmpty) {
      await loadBundledFonts();
    }
  });

  setUp(() async {
    await GetIt.I.reset();
    binaries = _Binaries();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<BinaryProvider>(binaries);
    GetIt.I.registerSingleton<SidechainBalanceProvider>(_Balance());
    GetIt.I.registerSingleton<SidechainProvider>(_Slots());
    GetIt.I.registerSingleton<SidechainRPC>(MockThunderRPC());
    await registerTestDependencies();
    GetIt.I.registerSingleton<SidechainHomepageProvider>(SidechainHomepageProvider(hostedModules.first));
  });

  tearDown(() => GetIt.I.reset());

  Future<HostedChainViewModel> pumpCard(
    WidgetTester tester,
    String appName, {
    SailThemeStyle style = SailThemeStyle.classic,
  }) async {
    await tester.binding.setSurfaceSize(const Size(900, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = HostedChainViewModel(hostedModules.firstWhere((m) => m.appName == appName));
    addTearDown(model.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _screenKey,
        child: SailApp(
          dense: false,
          builder: (context) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(fontFamily: SailFonts.inter),
            builder: (context, child) => Scaffold(body: child),
            home: Builder(
              builder: (context) => SailTheme(
                data: SailThemeData.lightTheme(SailColorScheme.black, false, SailFontValues.inter, style),
                child: QtPageInsets(
                  insets: const EdgeInsets.all(20),
                  child: ChainStoppedCard(model: model),
                ),
              ),
            ),
          ),
          initMethod: (_) async => (),
          accentColor: SailColorScheme.black,
          log: GetIt.I.get<Logger>(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return model;
  }

  testWidgets('Download of a third-party chain asks first, and a cancel downloads nothing', (tester) async {
    await pumpCard(tester, 'Sidepot');

    await tester.tap(find.byKey(const ValueKey('chain_stopped_download')));
    await settle(tester);
    await _capture(tester, 'third-party-download');

    expect(find.text('Download Anyway'), findsOneWidget);
    expect(binaries.downloads, isEmpty);

    await tester.tapAt(const Offset(10, 10));
    await settle(tester);
    expect(binaries.downloads, isEmpty);

    await tester.tap(find.byKey(const ValueKey('chain_stopped_download')));
    await settle(tester);
    await tester.tap(find.text('Download Anyway'));
    await settle(tester);
    expect(binaries.downloads.map((b) => b.name), ['Sidepot']);
  });

  testWidgets('a failed Download shows the error', (tester) async {
    binaries.failure = StateError('the orchestrator is down');
    await pumpCard(tester, 'Thunder');

    await tester.tap(find.byKey(const ValueKey('chain_stopped_download')));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 500));
    await _capture(tester, 'stopped-card-error');

    expect(find.text('Could not download Thunder: Bad state: the orchestrator is down'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a downloaded chain that does not run offers Start, which starts it in the background', (tester) async {
    final thunder = Thunder();
    binaries.binaries = [
      thunder.copyWith(
        metadata: thunder.metadata.copyWith(
          remoteTimestamp: null,
          downloadedTimestamp: DateTime(2026),
          binaryPath: File('/tmp/thunder'),
          updateable: true,
        ),
      ),
    ];
    await pumpCard(tester, 'Thunder');

    await tester.tap(find.byKey(const ValueKey('chain_stopped_start')));
    await settle(tester);

    expect(binaries.starts, ['Thunder true']);
  });

  testWidgets('a device with no build of the chain offers no download in the Modern style', (tester) async {
    GetIt.I.registerSingleton<NodeModeProvider>(_Phone());
    await pumpCard(tester, 'BitAssets');
    expect(find.byKey(const ValueKey('chain_stopped_download')), findsOneWidget, reason: 'Classic does not change');
    await pumpCard(tester, 'BitAssets', style: SailThemeStyle.bitwindowV2);
    expect(find.byKey(const ValueKey('chain_stopped_download')), findsNothing);
    expect(find.text('BitAssets does not run on this device.'), findsOneWidget);
  });

  testWidgets('the card has the inset of the other pages in the Modern style', (tester) async {
    await pumpCard(tester, 'Thunder');
    expect(tester.getTopLeft(find.byType(SailCard)), const Offset(12, 12), reason: 'Classic does not change');
    await pumpCard(tester, 'Thunder', style: SailThemeStyle.bitwindowV2);
    expect(tester.getTopLeft(find.byType(ModernCard)), const Offset(20, 20));
    await _capture(tester, 'stopped-card-modern');
  });

  testWidgets('the card names the tabs as the big tab row does', (tester) async {
    await pumpCard(tester, 'BitAssets');

    expect(
      find.text(
        'Download BitAssets to use Home, Explorer, Console, Settings, BitAssets, Messaging, Dutch Auction, AMM, '
        'Asset Explorer and Auctions.',
      ),
      findsOneWidget,
    );
  });
}
