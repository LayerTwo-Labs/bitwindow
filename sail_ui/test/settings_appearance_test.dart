import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

class _Store implements KeyValueStore {
  final Map<String, String> _db = {};

  @override
  Future<String?> getString(String key) async => _db[key];

  @override
  Future<void> setString(String key, String value) async {
    _db[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _db.remove(key);
  }

  @override
  Future<void> update(String key, String Function(String? current) change) async {
    await setString(key, change(await getString(key)));
  }
}

void main() {
  tearDown(() => GetIt.I.reset());

  testWidgets('Mode follows a theme change from outside the page', (tester) async {
    tester.view
      ..physicalSize = const Size(1400, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = Logger(level: Level.off);
    final store = _Store();
    final settings = ClientSettings(store: store, log: log);
    final bitwindow = BitwindowClientSettings(store: store, log: log);
    GetIt.I
      ..registerSingleton<Logger>(log)
      ..registerSingleton<ClientSettings>(settings)
      ..registerSingleton<BitwindowClientSettings>(bitwindow);
    await bitwindow.setValue(BitwindowSettingValue(newValue: BitwindowSettings(themeStyle: 'bitwindowV2')));
    await settings.setValue(ThemeSetting(newValue: SailThemeValues.light));
    GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());

    await tester.pumpWidget(
      SailApp(
        log: log,
        dense: false,
        accentColor: SailColorScheme.orange,
        look: const SailAppLook(
          theme: SailThemeValues.light,
          font: SailFontValues.inter,
          fontScale: 1,
          style: SailThemeStyle.bitwindowV2,
        ),
        builder: (_) => const MaterialApp(home: Scaffold(body: SettingsAppearance())),
      ),
    );
    await tester.pumpAndSettle();
    SailThemeValues? mode() =>
        tester.widget<SailSettingsSelect<SailThemeValues>>(find.byType(SailSettingsSelect<SailThemeValues>)).value;
    expect(mode(), SailThemeValues.light);

    await settings.setValue(ThemeSetting(newValue: SailThemeValues.dark));
    await tester.state<SailAppState>(find.byType(SailApp)).loadTheme(SailThemeValues.dark);
    await tester.pumpAndSettle();
    expect(mode(), SailThemeValues.dark);
  });
}
