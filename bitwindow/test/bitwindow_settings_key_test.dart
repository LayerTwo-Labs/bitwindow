import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/store_mock.dart';

void _register() {
  final store = MockStore();
  final log = Logger();
  GetIt.I.registerLazySingleton<Logger>(() => log);
  GetIt.I.registerLazySingleton<ClientSettings>(() => ClientSettings(store: store, log: log));
  GetIt.I.registerLazySingleton<BitwindowClientSettings>(() => BitwindowClientSettings(store: store, log: log));
}

void main() {
  setUp(_register);
  tearDown(() => GetIt.I.reset());

  test('the global settings round-trip', () async {
    final settingsProvider = await SettingsProvider.create();
    await settingsProvider.updateParanoidMode(true);

    final global = await GetIt.I.get<BitwindowClientSettings>().getValue(BitwindowSettingValue());
    expect(global.value.paranoidMode, isTrue);
    expect((await SettingsProvider.create()).bitwindowSettings.paranoidMode, isTrue);
  });

  test('a stored key that BitWindow no longer reads leaves the others', () {
    final settings = BitwindowSettings.fromJson('{"paranoidMode":true,"openSidechainsInWindow":true}');
    expect(settings.paranoidMode, isTrue);
    expect(settings.toMap().keys, ['paranoidMode', 'themeStyle']);
  });
}
