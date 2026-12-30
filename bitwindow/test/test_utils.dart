import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/providers/peers_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/sail_test_page.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sidechain_core/providers/price_provider.dart';

import 'mocks/api_mock.dart';
import 'mocks/store_mock.dart';

Future<void> _setDeviceSize() async {
  final TestWidgetsFlutterBinding binding = TestWidgetsFlutterBinding.ensureInitialized();
  await binding.setSurfaceSize(const Size(1200, 720));
}

extension TestExtension on WidgetTester {
  /// [style] pins the theme style; null takes the default.
  /// Pumps [child] in the Classic look.
  Future<void> pumpClassicPage(Widget child) => pumpSailPage(child, style: SailThemeStyle.classic);

  Future<void> pumpSailPage(
    Widget child, {
    SailThemeStyle? style,
  }) async {
    await _setDeviceSize();
    await registerTestDependencies();

    await pumpWidget(
      SailApp(
        dense: false,
        look: style == null
            ? null
            : SailAppLook(theme: SailThemeValues.light, font: SailFontValues.inter, fontScale: 1, style: style),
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

  if (!GetIt.I.isRegistered<NewsProvider>()) {
    GetIt.I.registerLazySingleton<NewsProvider>(
      () => NewsProvider(),
    );
  }

  if (!GetIt.I.isRegistered<BitcoindConnection>()) {
    GetIt.I.registerLazySingleton<BitcoindConnection>(
      () => MockBitcoindConnection(),
    );
  }

  if (!GetIt.I.isRegistered<EnforcerRPC>()) {
    GetIt.I.registerLazySingleton<EnforcerRPC>(
      () => MockEnforcerRPC(),
    );
  }

  if (!GetIt.I.isRegistered<BinaryProvider>()) {
    GetIt.I.registerLazySingleton<BinaryProvider>(
      () => MockBinaryProvider(),
    );
  }

  if (!GetIt.I.isRegistered<SyncProvider>()) {
    GetIt.I.registerLazySingleton<SyncProvider>(
      () => SyncProvider(),
    );
  }

  if (!GetIt.I.isRegistered<BitwindowRPC>()) {
    GetIt.I.registerLazySingleton<BitwindowRPC>(
      () => MockAPI(
        binaryType: BinaryType.BINARY_TYPE_BITWINDOWD,
      ),
    );
  }

  if (!GetIt.I.isRegistered<BalanceProvider>()) {
    final balanceProvider = BalanceProvider(
      connections: [
        MockAPI(
          binaryType: BinaryType.BINARY_TYPE_BITWINDOWD,
        ),
      ],
    );
    GetIt.I.registerLazySingleton<BalanceProvider>(
      () => balanceProvider,
    );
  }

  if (!GetIt.I.isRegistered<PeersProvider>()) {
    GetIt.I.registerLazySingleton<PeersProvider>(() => PeersProvider());
  }

  if (!GetIt.I.isRegistered<BlockchainProvider>()) {
    GetIt.I.registerLazySingleton<BlockchainProvider>(
      () => BlockchainProvider(),
    );
  }

  if (!GetIt.I.isRegistered<PriceProvider>()) {
    GetIt.I.registerLazySingleton<PriceProvider>(
      () => PriceProvider(client: MockClient((_) async => http.Response('', 404)), source: () => null),
    );
  }
}

/// Loads the sail_ui fonts, so text measures as in the app.
Future<void> loadBundledFonts() async {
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

extension PhoneSizeExtension on WidgetTester {
  /// Gives the test a 390 x 844 phone screen until the test ends.
  Future<void> usePhoneSize() async {
    await binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => binding.setSurfaceSize(null));
    await pump();
  }
}
