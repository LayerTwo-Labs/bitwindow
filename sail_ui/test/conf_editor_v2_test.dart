import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/sidechain_conf_editor_page.dart';
import 'package:sail_ui/shell/sidechain_conf_editor_viewmodel.dart';
import 'package:sail_ui/shell/sidechain_module.dart';

import 'modern_harness.dart';

const _conf =
    'headless=true\nlog-level=DEBUG\nrpc-addr=127.0.0.1:6009\nnet-addr=0.0.0.0:4009\n'
    'mainchain-grpc-url=http://localhost:50051\n';

class _Module implements SidechainModule {
  @override
  Sidechain get chain => Thunder();

  @override
  String get appName => 'Thunder';

  @override
  String get fullName => 'Thunder';

  @override
  String defaultConf(String network) => _conf;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conf extends ChangeNotifier implements GenericSidechainConfProvider {
  String content = _conf;
  bool fail = false;

  @override
  String get network => 'signet';

  @override
  String getCurrentConfigContent() {
    if (fail) {
      throw const FormatException('Unexpected character (at line 3)');
    }
    return content;
  }

  @override
  String getDefaultConfig() => 'headless=true\n';

  @override
  Future<void> writeConfig(String configContent) async => content = configContent;

  @override
  List<String> getCliArgs() => ['--headless', '--log-level', 'DEBUG'];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Conf conf;

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<SidechainModule>(_Module());
    conf = _Conf();
    GetIt.I.registerSingleton<GenericSidechainConfProvider>(conf);
    SailStyleValues.phoneLayoutOverride = false;
  });

  tearDown(() async {
    SailStyleValues.phoneLayoutOverride = null;
    await GetIt.I.reset();
  });

  Future<SidechainConfEditorViewModel> pumpBody(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1416, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = SidechainConfEditorViewModel();
    addTearDown(model.dispose);
    await model.loadConfig();
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.classic,
          ),
          child: Scaffold(
            body: ListenableBuilder(
              listenable: model,
              builder: (context, _) => ConfEditorV2Body(viewModel: model),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return model;
  }

  testWidgets('the head has one Save button, Reset and Reset to Default sit in its "…"', (tester) async {
    await pumpBody(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Thunder Conf Configurator'), findsOneWidget);
    expect(find.widgetWithText(SailButton, 'Save'), findsOneWidget);
    expect(find.widgetWithText(SailButton, 'Reset'), findsNothing);
    expect(find.widgetWithText(SailButton, 'Reset to Default'), findsNothing);

    await tester.tap(find.byType(SailRowMenuButton));
    await tester.pumpAndSettle();
    expect(find.text('Reset'), findsOneWidget);
    expect(find.text('Reset to Default'), findsOneWidget);
  });

  testWidgets('the settings card lists each setting as a row with its control at the right', (tester) async {
    await pumpBody(tester);

    final config = tester.getRect(find.text('Configuration'));
    final settings = tester.getRect(find.text('Settings'));
    expect(settings.left, greaterThan(config.right));
    final headless = tester.getRect(find.text('Headless Mode'));
    expect(tester.getRect(find.byType(SailSwitch)).center.dy, closeTo(headless.center.dy, 2));
    expect(tester.getRect(find.byType(SailSwitch)).left, greaterThan(settings.left + 300));
    expect(find.text('CLI Preview:'), findsOneWidget);
  });

  testWidgets('a load error shows in the Configuration card with Retry, the settings stay', (tester) async {
    final model = await pumpBody(tester);
    conf.fail = true;
    await model.loadConfig();
    await tester.pump();

    expect(find.text('Error loading configuration'), findsOneWidget);
    expect(find.widgetWithText(SailButton, 'Retry'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    conf.fail = false;
    await tester.tap(find.widgetWithText(SailButton, 'Retry'));
    await tester.pump();
    expect(find.text('Error loading configuration'), findsNothing);
  });

  group('Modern', () {
    Finder key(String key) => find.byKey(ValueKey(key));

    setUpAll(loadModernFonts);

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    for (final MapEntry(key: name, value: window) in modernWindows.entries) {
      testWidgets('the configurator fits \$name', (tester) async {
        await pumpModern(
          tester,
          const SidechainConfEditorPage(),
          size: window.size,
          phone: window.phone,
          dark: window.dark,
          shell: true,
        );
        await tester.pumpAndSettle();
        expect(find.text('Thunder Conf Configurator'), findsOneWidget);
        expect(find.text('Preset'), findsNothing);
        expect(tester.takeException(), isNull);
        await modernShot('sidechain_conf_$name');
      });
    }

    testWidgets('a control changes the file, and Save writes it', (tester) async {
      await pumpModern(tester, const SidechainConfEditorPage(), shell: true);
      await tester.pumpAndSettle();
      expect(find.text('signet'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);

      await tap(tester, find.descendant(of: key('conf_headless'), matching: find.byType(SailToggle)));
      expect(find.text('Modified'), findsOneWidget);
      await tester.enterText(
        find.descendant(of: key('conf_rpc-addr'), matching: find.byType(EditableText)),
        '127.0.0.1:7000',
      );
      await tester.pump();
      await tap(tester, find.text('Save'));
      expect(conf.content, contains('headless=false'));
      expect(conf.content, contains('rpc-addr=127.0.0.1:7000'));
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('a cleared address stays empty and shows the default as its hint', (tester) async {
      await pumpModern(tester, const SidechainConfEditorPage(), shell: true);
      await tester.pumpAndSettle();
      final field = find.descendant(of: key('conf_rpc-addr'), matching: find.byType(EditableText));
      await tester.enterText(field, '');
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).controller.text, isEmpty);
      final modern = find.descendant(of: key('conf_rpc-addr'), matching: find.byType(ModernField));
      expect(tester.widget<ModernField>(modern).hint, '127.0.0.1:6009');
      expect(find.text('Modified'), findsOneWidget);
    });

    testWidgets('Reset returns to the saved file, and the menu loads the default', (tester) async {
      await pumpModern(tester, const SidechainConfEditorPage(), shell: true);
      await tester.pumpAndSettle();
      await tap(tester, key('conf_menu'));
      await tap(tester, find.text('Reset to Default'));
      expect(find.text('Modified'), findsOneWidget);
      await tap(tester, find.text('Reset'));
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('a load error shows with Retry', (tester) async {
      conf.fail = true;
      await pumpModern(tester, const SidechainConfEditorPage(), shell: true);
      await tester.pumpAndSettle();
      expect(find.textContaining('Unexpected character'), findsOneWidget);
      conf.fail = false;
      await tap(tester, find.text('Retry'));
      expect(find.textContaining('Unexpected character'), findsNothing);
      expect(find.text('Headless Mode'), findsOneWidget);
    });
  });
}
