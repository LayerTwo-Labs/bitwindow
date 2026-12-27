import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/sidechain_module.dart';
import 'package:sail_ui/shell/sidechain_settings_page.dart';

import 'modern_harness.dart';

class _Module implements SidechainModule {
  @override
  Sidechain get chain => Thunder();

  @override
  String get appName => 'Thunder';

  @override
  String get fullName => 'Thunder';

  @override
  SidechainAppVersion get version => const SidechainAppVersion(
    version: '1.2.3',
    versionString: 'v1.2.3 (3e1b687a)',
    buildDate: '2026-08-07T03:13:16Z',
    commitFull: '3e1b687a699ad798a0d8eda04536bf1b806cb72e',
    appName: 'thunder',
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Update extends ChangeNotifier implements UpdateProvider {
  @override
  bool updateAvailable = false;
  @override
  bool checking = false;
  @override
  bool updating = false;
  @override
  String? errorMessage;
  @override
  String? latestVersion;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(loadModernFonts);

  setUp(() async {
    await GetIt.I.reset();
    final log = Logger(level: Level.off);
    final bitwindow = BitwindowClientSettings(store: MemoryStore(), log: log);
    await bitwindow.setValue(BitwindowSettingValue(newValue: BitwindowSettings(themeStyle: 'bitwindowV2')));
    GetIt.I
      ..registerSingleton<Logger>(log)
      ..registerSingleton<SidechainModule>(_Module())
      ..registerSingleton<UpdateProvider>(_Update())
      ..registerSingleton<ClientSettings>(ClientSettings(store: MemoryStore(), log: log))
      ..registerSingleton<BitwindowClientSettings>(bitwindow)
      ..registerSingleton<BitcoinConfProvider>(FakeEcashConf());
    GetIt.I.registerSingleton<SettingsProvider>(await SettingsProvider.create());
  });

  tearDown(() => GetIt.I.reset());

  for (final MapEntry(key: name, value: window) in modernWindows.entries) {
    testWidgets('each section of the chain settings opens in a panel, $name', (tester) async {
      await pumpModern(
        tester,
        const SidechainSettingsPage(),
        size: window.size,
        phone: window.phone,
        dark: window.dark,
        shell: true,
      );
      await tester.pumpAndSettle();
      await modernShot('chain-settings-$name');
      for (final (label, text) in [
        ('Appearance', 'How the app shows amounts'),
        ('Reset', 'Wallet Files'),
        ('About', 'Commit'),
      ]) {
        if (find.text(text).evaluate().isEmpty) {
          await tester.tap(find.byKey(ValueKey('settings_$label')).hitTestable());
          await tester.pumpAndSettle();
        }
        await modernShot('chain-settings-$name-$label');
        expect(tester.takeException(), isNull, reason: label);
        expect(find.text(text), findsOneWidget);
        if (label == 'Appearance') {
          expect(find.text('Modern'), findsOneWidget, reason: 'the Style menu shows the style the app uses');
        }
        for (final old in [SailButton, SailCard, SailSegments, SailCheckbox]) {
          expect(find.byType(old), findsNothing, reason: '$label $old');
        }
        if (find.byKey(ValueKey('settings_$label')).hitTestable().evaluate().isEmpty) {
          await tester.tap(find.byKey(const ValueKey('modern_panel_close')));
          await tester.pumpAndSettle();
        }
      }
    });
  }

  testWidgets('Reset stays off until the user selects data, and a request opens the section', (tester) async {
    await pumpModern(tester, const SidechainSettingsPage(), shell: true);
    SidechainSettingsPage.setSection(1);
    await tester.pumpAndSettle();
    ModernButton button() => tester.widget(find.widgetWithText(ModernButton, 'Reset Selected'));
    expect(button().onPressed, isNull);

    await tester.tap(find.text('Obliterate Everything'));
    await tester.pumpAndSettle();
    expect(button().onPressed, isNotNull);
    expect(tester.widgetList<ModernSwitchRow>(find.byType(ModernSwitchRow)).every((row) => row.value), isTrue);
  });
}
