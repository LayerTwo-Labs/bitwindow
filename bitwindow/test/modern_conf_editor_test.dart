import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';
import 'modern_tool_harness.dart';
import 'test_utils.dart';

const _bitcoinConf = '''
chain=signet
server=1
rpcuser=user
rpcpassword=password
txindex=1

[signet]
rpcport=38332
''';

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  String content = _bitcoinConf;
  Object? loadError;
  Object? writeError;
  final written = <String>[];

  @override
  BitcoinNetwork get network => BitcoinNetwork.BITCOIN_NETWORK_SIGNET;
  @override
  String getCurrentConfigContent() => loadError != null ? throw loadError! : content;
  @override
  String getDefaultConfig() => 'chain=signet\nserver=1\n';
  @override
  Future<void> writeConfig(String content) async {
    if (writeError != null) {
      throw writeError!;
    }
    written.add(content);
    this.content = content;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EnforcerConf extends ChangeNotifier implements EnforcerConfProvider {
  String content = 'node-rpc-user=user\nnode-rpc-pass=topsecret\nenable-mempool=true\n';
  final written = <String>[];
  int syncs = 0;

  @override
  bool nodeRpcDiffers = false;
  @override
  String get defaultEsploraUrl => 'https://explorer.example/api';
  @override
  String getCurrentConfigContent() => content;
  @override
  String getDefaultConfig() => 'enable-mempool=true\n';
  @override
  List<String> getCliArgs(BitcoinNetwork network) => ['--node-rpc-user=user', '--node-rpc-pass=topsecret'];
  @override
  Future<void> syncNodeRpcFromBitcoinConf() async {
    syncs++;
    nodeRpcDiffers = false;
  }

  @override
  Future<void> writeConfig(String content) async {
    written.add(content);
    this.content = content;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Conf conf;
  late _EnforcerConf enforcer;

  setUp(() async {
    await loadBundledFonts();
    await GetIt.I.reset();
    conf = _Conf();
    enforcer = _EnforcerConf();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<BitcoinConfProvider>(conf);
    GetIt.I.registerSingleton<EnforcerConfProvider>(enforcer);
  });
  tearDown(() => GetIt.I.reset());

  Future<void> open(WidgetTester tester, Widget page, {Size size = const Size(1920, 1080), bool phone = false}) =>
      pumpTool(tester, page, pushed: true, size: size, phone: phone);

  Finder option(String key) => find.byKey(ValueKey('conf_$key'));
  Finder field(String key) => find.descendant(of: option(key), matching: find.byType(TextField));
  Finder button(String label) => find.widgetWithText(ModernButton, label);
  bool enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label)).onPressed != null;
  String text(WidgetTester tester) => tester.widget<TextField>(toolField('conf_text')).controller!.text;

  Future<void> search(WidgetTester tester, String query) async {
    await tapTool(tester, find.byKey(const ValueKey('tool_search')));
    await tester.enterText(toolField('tool_query'), query);
    await settleTool(tester);
  }

  group('bitcoin conf', () {
    testWidgets('a toggle changes the file, and Save writes it', (tester) async {
      await open(tester, const BitcoinConfEditorPage());
      expect(find.text('Saved'), findsOneWidget);
      expect(enabled(tester, 'Save'), isFalse);
      expect(enabled(tester, 'Apply'), isFalse);

      await tapTool(tester, find.descendant(of: option('txindex'), matching: find.byType(SailToggle)));
      expect(find.text('Modified'), findsOneWidget);
      expect(text(tester), contains('txindex=0'));

      await tapTool(tester, button('Save'));
      expect(conf.written.single, contains('txindex=0'));
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('a network setting goes to the section of the network', (tester) async {
      await open(tester, const BitcoinConfEditorPage());
      await search(tester, 'rpcport');
      expect(tester.widget<TextField>(field('rpcport')).controller!.text, '38332');
      await tester.enterText(field('rpcport'), '1234');
      await settleTool(tester);
      final lines = text(tester).split('\n');
      expect(lines.indexOf('rpcport=1234'), greaterThan(lines.indexOf('[signet]')));

      await tester.enterText(field('rpcport'), '');
      await settleTool(tester);
      expect(text(tester), isNot(contains('rpcport')));
    });

    testWidgets('a port has no digit groups', (tester) async {
      await open(tester, const BitcoinConfEditorPage());
      await search(tester, 'Listen Port');
      expect(tester.widget<TextField>(field('port')).decoration!.hintText, 'Default: 8333');
    });

    testWidgets('a number field takes a decimal point and a minus sign', (tester) async {
      await open(tester, const BitcoinConfEditorPage());
      await search(tester, 'fallbackfee');
      expect(
        tester.widget<TextField>(field('fallbackfee')).keyboardType,
        const TextInputType.numberWithOptions(decimal: true, signed: true),
      );
    });

    testWidgets('the raw text changes the controls, and Reset takes it back', (tester) async {
      await open(tester, const BitcoinConfEditorPage());
      await tester.enterText(toolField('conf_text'), 'chain=signet\ntxindex=0\n');
      await settleTool(tester);
      final toggle = find.descendant(of: option('txindex'), matching: find.byType(SailToggle));
      expect(tester.widget<SailToggle>(toggle).value, isFalse);
      await tapTool(tester, button('Reset'));
      expect(tester.widget<SailToggle>(toggle).value, isTrue);
      expect(text(tester), contains('rpcuser=user'));
    });

    testWidgets('the diff shows the old and the new line', (tester) async {
      await open(tester, const BitcoinConfEditorPage());
      await tapTool(tester, find.descendant(of: option('txindex'), matching: find.byType(SailToggle)));
      await tapTool(tester, find.text('Diff'));
      final diff = find.byKey(const ValueKey('conf_diff'));
      expect(find.descendant(of: diff, matching: find.textContaining('txindex=1')), findsOneWidget);
      expect(find.descendant(of: diff, matching: find.textContaining('txindex=0')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('conf_bitcoin_diff');
    });

    testWidgets('a preset replaces the settings', (tester) async {
      await open(tester, const BitcoinConfEditorPage());
      await tapTool(tester, find.byKey(const ValueKey('conf_preset')));
      await tapTool(tester, find.text(ConfigPresets.getPresetName(ConfigPreset.defaultPreset)).last);
      expect(text(tester), isNot(contains('txindex')));
      expect(find.text('Modified'), findsOneWidget);
    });

    testWidgets('the search and the help panel', (tester) async {
      await open(tester, const BitcoinConfEditorPage());
      await search(tester, 'nothing has this name');
      expect(find.text('No options match your search'), findsOneWidget);
      await tester.enterText(toolField('tool_query'), 'txindex');
      await settleTool(tester);
      await tapTool(tester, find.byKey(const ValueKey('conf_help_txindex')));
      final help = BitcoinConfigOptions.allOptions.firstWhere((option) => option.key == 'txindex').tooltip;
      expect(find.text(help), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('conf_bitcoin_help');
    });

    testWidgets('a load error has Retry', (tester) async {
      conf.loadError = Exception('no file');
      await open(tester, const BitcoinConfEditorPage());
      expect(find.textContaining('no file'), findsOneWidget);
      expect(find.text('No config loaded'), findsOneWidget);
      expect(find.text('Saved'), findsNothing);
      expect(tester.takeException(), isNull);
      await modernShot('conf_bitcoin_error');
      conf.loadError = null;
      await tapTool(tester, button('Retry'));
      expect(find.textContaining('no file'), findsNothing);
      expect(option('txindex'), findsOneWidget);
    });

    testWidgets('a save error keeps the change', (tester) async {
      conf.writeError = Exception('disk full');
      await open(tester, const BitcoinConfEditorPage());
      await tapTool(tester, find.descendant(of: option('txindex'), matching: find.byType(SailToggle)));
      await tapTool(tester, button('Save'));
      expect(find.textContaining('disk full'), findsOneWidget);
      expect(find.text('Modified'), findsOneWidget);
      expect(text(tester), contains('txindex=0'));
    });
  });

  group('enforcer conf', () {
    testWidgets('a toggle writes true and false', (tester) async {
      await open(tester, const EnforcerConfEditorPage());
      await tapTool(tester, find.descendant(of: option('enable-mempool'), matching: find.byType(SailToggle)));
      expect(text(tester), contains('enable-mempool=false'));
      await tapTool(tester, button('Save'));
      expect(enforcer.written.single, contains('enable-mempool=false'));
      expect(button('Apply'), findsNothing);
    });

    testWidgets('the command hides the password', (tester) async {
      await open(tester, const EnforcerConfEditorPage());
      await tester.scrollUntilVisible(
        find.text('CLI Preview'),
        300,
        scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
      );
      expect(find.textContaining('--node-rpc-pass=****'), findsOneWidget);
      expect(find.textContaining('--node-rpc-pass=topsecret'), findsNothing);
    });

    testWidgets('the warning syncs the node settings', (tester) async {
      enforcer.nodeRpcDiffers = true;
      await open(tester, const EnforcerConfEditorPage());
      expect(tester.takeException(), isNull);
      await modernShot('conf_enforcer_sync');
      await tapTool(tester, button('Sync from Bitcoin Core'));
      expect(enforcer.syncs, 1);
      expect(button('Sync from Bitcoin Core'), findsNothing);
    });
  });

  for (final MapEntry(key: name, value: (size, phone, dark)) in modernSizes.entries) {
    testWidgets('pictures $name', (tester) async {
      await pumpTool(tester, const BitcoinConfEditorPage(), pushed: true, size: size, phone: phone, dark: dark);
      expect(tester.takeException(), isNull);
      await modernShot('conf_bitcoin_$name');
      await tester.pumpWidget(const SizedBox());
      await pumpTool(tester, const EnforcerConfEditorPage(), pushed: true, size: size, phone: phone, dark: dark);
      expect(tester.takeException(), isNull);
      await modernShot('conf_enforcer_$name');
    });
  }
}
