import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/sail_test_page.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:truthcoin/providers/market_provider.dart';
import 'package:truthcoin/providers/price_history_provider.dart';
import 'package:truthcoin/providers/voting_provider.dart';

import 'mocks/mock_truthcoin_rpc.dart';
import 'mocks/storage_mock.dart';

/// Loads the real sail_ui fonts, so text widths match the app and not the Ahem test font.
Future<void> loadSailFonts() async {
  for (final (family, file) in [
    (SailFonts.inter, 'Inter'),
    (SailFonts.specialGothic, 'SpecialGothic'),
    (SailFonts.mono, 'IBMPlexMono'),
  ]) {
    final loader = FontLoader(family);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(rootBundle.load('packages/sail_ui/assets/fonts/$file-$weight.ttf'));
    }
    await loader.load();
  }
}

Future<void> _setDeviceSize() async {
  final TestWidgetsFlutterBinding binding = TestWidgetsFlutterBinding.ensureInitialized();
  await binding.setSurfaceSize(const Size(1200, 720));
}

extension TestExtension on WidgetTester {
  /// Pumps [child] in the Classic look. See modern_harness.dart for the Modern one.
  Future<void> pumpSailPage(
    Widget child,
  ) async {
    await _setDeviceSize();
    await registerTestDependencies();

    await pumpWidget(
      SailApp(
        dense: false,
        look: const SailAppLook(
          theme: SailThemeValues.light,
          font: SailFontValues.inter,
          fontScale: 1,
          style: SailThemeStyle.classic,
        ),
        builder: (context) {
          return MaterialApp(home: SailTestPage(child: child));
        },
        initMethod: (_) async => (),
        accentColor: SailColorScheme.black,
        log: GetIt.I.get<Logger>(),
      ),
      duration: const Duration(seconds: 10),
    );
    await pump();
  }
}

Future<void> registerTestDependencies() async {
  final log = Logger();
  if (!GetIt.I.isRegistered<Logger>()) {
    GetIt.I.registerLazySingleton<Logger>(() => log);
  }

  if (!GetIt.I.isRegistered<ClientSettings>()) {
    GetIt.I.registerLazySingleton<ClientSettings>(
      () => ClientSettings(store: MockStore(), log: log),
    );
  }

  if (!GetIt.I.isRegistered<BitwindowClientSettings>()) {
    GetIt.I.registerLazySingleton<BitwindowClientSettings>(
      () => BitwindowClientSettings(store: MockStore(), log: log),
    );
  }

  if (!GetIt.I.isRegistered<SettingsProvider>()) {
    final settingsProvider = await SettingsProvider.create();
    GetIt.I.registerLazySingleton<SettingsProvider>(
      () => settingsProvider,
    );
  }

  if (!GetIt.I.isRegistered<FormatterProvider>()) {
    GetIt.I.registerLazySingleton<FormatterProvider>(
      () => FormatterProvider(GetIt.I.get<SettingsProvider>()),
    );
  }

  if (!GetIt.I.isRegistered<BinaryProvider>()) {
    GetIt.I.registerLazySingleton<BinaryProvider>(
      () => MockBinaryProvider(),
    );
  }
}

/// Setup for market and voting tests with controllable mock RPC.
/// Returns the mock RPC so tests can configure responses.
Future<TestTruthcoinRPC> setupMarketVotingTests() async {
  await resetGetIt();

  // Register Logger first - many providers depend on it
  final log = Logger(level: Level.off);
  GetIt.I.registerLazySingleton<Logger>(() => log);

  final mockRpc = TestTruthcoinRPC();

  GetIt.I.registerLazySingleton<TruthcoinRPC>(() => mockRpc);
  GetIt.I.registerLazySingleton<SidechainRPC>(() => mockRpc);

  // Register ClientSettings before SettingsProvider
  GetIt.I.registerLazySingleton<ClientSettings>(
    () => ClientSettings(store: MockStore(), log: log),
  );

  GetIt.I.registerLazySingleton<BitwindowClientSettings>(
    () => BitwindowClientSettings(store: MockStore(), log: log),
  );

  // Create settings provider
  final settingsProvider = await SettingsProvider.create();
  GetIt.I.registerLazySingleton<SettingsProvider>(() => settingsProvider);

  final formatter = FormatterProvider(settingsProvider);
  GetIt.I.registerLazySingleton<FormatterProvider>(() => formatter);

  // Now register providers that depend on RPC and Logger
  final marketProvider = MarketProvider();
  GetIt.I.registerLazySingleton<MarketProvider>(() => marketProvider);
  GetIt.I.registerLazySingleton<PriceHistoryProvider>(() => PriceHistoryProvider());

  final votingProvider = VotingProvider();
  GetIt.I.registerLazySingleton<VotingProvider>(() => votingProvider);

  return mockRpc;
}

/// Reset GetIt for clean test state
Future<void> resetGetIt() async {
  await GetIt.I.reset();
}

/// Helper to wait for provider to finish loading
Future<void> waitForProvider(ChangeNotifier provider, {Duration timeout = const Duration(seconds: 5)}) async {
  final stopwatch = Stopwatch()..start();
  while (stopwatch.elapsed < timeout) {
    await Future.delayed(const Duration(milliseconds: 50));
    // Check if the provider has stopped loading (implementation specific)
    // For now, just a small delay
    if (stopwatch.elapsed > const Duration(milliseconds: 100)) {
      break;
    }
  }
}
