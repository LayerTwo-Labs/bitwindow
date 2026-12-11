import 'package:flutter/widgets.dart';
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

  testWidgets('a given look draws the first frame', (tester) async {
    SailThemeData? first;
    await tester.pumpWidget(
      SailApp(
        log: Logger(level: Level.off),
        dense: true,
        accentColor: SailColorScheme.orange,
        look: const SailAppLook(
          theme: SailThemeValues.light,
          font: SailFontValues.ibmMono,
          fontScale: 1.25,
          style: SailThemeStyle.bitwindowV2,
        ),
        builder: (context) {
          first ??= SailTheme.of(context);
          return const SizedBox();
        },
      ),
    );

    expect(first!.type, SailThemeValues.light);
    expect(first!.font, SailFontValues.ibmMono);
    expect(first!.style, SailThemeStyle.bitwindowV2);
  });

  testWidgets('a SailApp inside another SailApp draws with its own look', (tester) async {
    const look = SailAppLook(
      theme: SailThemeValues.dark,
      font: SailFontValues.inter,
      fontScale: 1,
      style: SailThemeStyle.bitwindowV2,
    );
    SailThemeData? inner;
    await tester.pumpWidget(
      SailApp(
        log: Logger(level: Level.off),
        dense: true,
        accentColor: SailColorScheme.orange,
        look: look,
        builder: (context) => SailApp(
          log: Logger(level: Level.off),
          dense: true,
          accentColor: SailColorScheme.blue,
          look: look,
          builder: (context) {
            inner = SailTheme.of(context);
            return const SizedBox();
          },
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(inner!.type, SailThemeValues.dark);
  });

  testWidgets('a look change inside an inner SailApp goes to the outer app, and the inner app follows', (tester) async {
    late BuildContext innerContext;
    late SailAppState outer;
    SailThemeData? inner;
    await tester.pumpWidget(
      SailApp(
        log: Logger(level: Level.off),
        dense: true,
        accentColor: SailColorScheme.orange,
        look: const SailAppLook(
          theme: SailThemeValues.light,
          font: SailFontValues.inter,
          fontScale: 1,
          style: SailThemeStyle.bitwindowV2,
        ),
        builder: (context) => SailApp(
          log: Logger(level: Level.off),
          dense: true,
          accentColor: SailColorScheme.blue,
          look: (outer = SailApp.of(context)).look,
          builder: (context) {
            innerContext = context;
            inner = SailTheme.of(context);
            return const SizedBox();
          },
        ),
      ),
    );

    await SailApp.of(innerContext).loadStyle(SailThemeStyle.classic);
    await tester.pump();

    expect(SailApp.of(innerContext), same(outer));
    expect(outer.look.style, SailThemeStyle.classic);
    expect(inner!.style, SailThemeStyle.classic);
  });

  Future<SailThemeStyle> loadSaved(String id) async {
    final log = Logger(level: Level.off);
    final store = _Store();
    GetIt.I.registerSingleton<ClientSettings>(ClientSettings(store: store, log: log));
    final bitwindow = BitwindowClientSettings(store: store, log: log);
    GetIt.I.registerSingleton<BitwindowClientSettings>(bitwindow);
    await bitwindow.setValue(BitwindowSettingValue(newValue: BitwindowSettings(themeStyle: id)));
    return (await SailAppLook.load(theme: SailThemeValues.light)).style;
  }

  test('a saved Modern style loads as Modern', () async {
    expect(await loadSaved('bitwindowV2'), SailThemeStyle.bitwindowV2);
  });

  for (final id in ['sail', 'win95', 'ecash']) {
    test('a saved "$id" style loads as Classic', () async {
      expect(await loadSaved(id), SailThemeStyle.classic);
    });
  }
}
