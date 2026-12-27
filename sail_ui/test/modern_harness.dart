import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';

/// Loads the fonts of the app, so that a picture and its widths are real.
Future<void> loadModernFonts() async {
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

/// The windows of the pictures: their names, sizes, and whether they show a phone or the dark colours.
const modernWindows = {
  'desktop': (size: Size(1256, 900), phone: false, dark: false),
  'wide': (size: Size(1920, 1080), phone: false, dark: false),
  'narrow_dark': (size: Size(760, 900), phone: false, dark: true),
  'phone': (size: Size(390, 844), phone: true, dark: false),
};

/// Pumps [child] in the Modern look. [shell] gives it the space and the [onBack] of the shell. [wrap] puts a widget over
/// the app.
Future<void> pumpModern(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(1256, 900),
  bool phone = false,
  bool dark = false,
  bool shell = false,
  Future<void> Function()? onBack,
  Widget Function(Widget app)? wrap,
}) async {
  if (!GetIt.I.isRegistered<FormatterProvider>()) {
    GetIt.I.registerSingleton<FormatterProvider>(BtcFormatter());
    addTearDown(() => GetIt.I.unregister<FormatterProvider>());
  }
  SailStyleValues.phoneLayoutOverride = phone;
  addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  const style = SailThemeStyle.bitwindowV2;
  final theme = dark
      ? SailThemeData.darkTheme(SailColorScheme.orange, true, SailFontValues.inter, style)
      : SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style);
  final app = SailTheme(
    data: theme,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: theme.colors.background,
        body: shell
            ? QtPageInsets(
                insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
                child: ModernBack(onBack: onBack, child: child),
              )
            : child,
      ),
    ),
  );
  await tester.pumpWidget(wrap == null ? app : wrap(app));
  await tester.pump();
}

/// Writes a picture of the app when MODERN_SHOT_DIR is set.
Future<void> modernShot(String name) async {
  if (Platform.environment['MODERN_SHOT_DIR'] case final dir?) {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$dir/$name.png'));
  }
}

/// The texts that the app copies.
List<String> watchClipboard(WidgetTester tester) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      copied.add((call.arguments as Map)['text'] as String);
    }
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return copied;
}

/// A node on the eCash network, whose coin is ECX.
class FakeEcashConf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork network = BitcoinNetwork.BITCOIN_NETWORK_ECASH;

  @override
  String? get detectedDataDir => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The wallets of the app, with [select] to make another one active.
class FakeWalletReader extends WalletReaderProvider {
  FakeWalletReader() : super(Directory.systemTemp) {
    activeWalletId = 'w1';
  }

  void select(String id) {
    activeWalletId = id;
    notifyListeners();
  }
}

/// Keeps the names of the tabs that a page opens.
class FakeChainNavigator implements ChainNavigator {
  final tabs = <String>[];

  @override
  Future<void> openTab(PageRouteInfo tab) async => tabs.add(tab.routeName);

  @override
  Future<void> push(PageRouteInfo route) async => throw UnimplementedError();

  @override
  Future<void> pop() async => throw UnimplementedError();
}

/// Shows each amount in the large unit, for a page with no settings.
class BtcFormatter extends ChangeNotifier implements FormatterProvider {
  @override
  BitcoinUnit get currentUnit => BitcoinUnit.btc;

  @override
  String formatSats(int sats) => formatBTC(satoshiToBTC(sats));

  @override
  String formatBTC(double btc) => formatBitcoinWithUnit(btc, currentUnit);
}

/// Settings that live in memory.
class MemoryStore implements KeyValueStore {
  final _values = <String, String>{};

  @override
  Future<String?> getString(String key) async => _values[key];

  @override
  Future<void> setString(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<void> update(String key, String Function(String? current) change) async {
    await setString(key, change(await getString(key)));
  }
}
