import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

class _Binaries extends ChangeNotifier implements BinaryProvider {
  final Set<BinaryType> up = {};
  final Map<BinaryType, String> failed = {};

  @override
  List<Binary> binaries = [];

  @override
  bool isConnected(Binary binary) => up.contains(binary.type);

  @override
  bool isInitializing(Binary binary) => false;

  @override
  String? startupError(Binary binary) => failed[binary.type];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Binaries binaries;

  setUp(() async {
    await GetIt.I.reset();
    binaries = _Binaries();
    GetIt.I.registerSingleton<BinaryProvider>(binaries);
  });

  tearDown(() => GetIt.I.reset());

  SidechainModule module(String name) => hostedModules.firstWhere((m) => m.appName == name);

  test('the entries hold the running chains, the chains with a problem, and the open chain', () {
    binaries.up.add(BinaryType.BINARY_TYPE_THUNDER);
    binaries.failed[BinaryType.BINARY_TYPE_TRUTHCOIN] = 'port 6000 in use';

    final model = ChainEntriesViewModel();
    final entries = {for (final entry in model.entries(open: module('BitNames II'))) entry.module.appName: entry};

    expect(entries.keys, unorderedEquals(['Thunder', 'Truthcoin', 'BitNames II']));
    expect(entries['Thunder']!.state, ChainEntryState.running);
    expect(entries['Truthcoin']!.state, ChainEntryState.problem);
    expect(entries['Truthcoin']!.problem, 'port 6000 in use');
    expect(entries['BitNames II']!.state, ChainEntryState.stopped);
    model.dispose();
  });

  test('a running chain shows no problem, also with an old startup error', () {
    binaries.up.add(BinaryType.BINARY_TYPE_THUNDER);
    binaries.failed[BinaryType.BINARY_TYPE_THUNDER] = 'old error';

    final model = ChainEntriesViewModel();
    expect(model.entries().single.state, ChainEntryState.running);
    model.dispose();
  });

  Future<SailThemeData> pumpDark(WidgetTester tester, Widget child) async {
    final theme = SailThemeData.darkTheme(SailColorScheme.orange, false, SailFontValues.inter);
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: theme,
          child: Center(child: child),
        ),
      ),
    );
    return theme;
  }

  ColorFilter? iconFilter(WidgetTester tester, Finder of) {
    final svg = find.byWidgetPredicate((widget) => widget.runtimeType.toString() == 'SvgPicture');
    return (tester.widget(find.descendant(of: of, matching: svg).first) as dynamic).colorFilter as ColorFilter?;
  }

  testWidgets('a phone tab draws its icon in the color of its label', (tester) async {
    final theme = await pumpDark(
      tester,
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ChainTab(key: const ValueKey('on'), label: 'Explorer', icon: SailSVGAsset.search, active: true, onTap: () {}),
          ChainTab(
            key: const ValueKey('off'),
            label: 'Console',
            icon: SailSVGAsset.iconTerminal,
            active: false,
            onTap: () {},
          ),
        ],
      ),
    );

    expect(
      iconFilter(tester, find.byKey(const ValueKey('on'))),
      ColorFilter.mode(theme.colors.activeNavText, BlendMode.srcIn),
    );
    expect(
      iconFilter(tester, find.byKey(const ValueKey('off'))),
      ColorFilter.mode(theme.colors.inactiveNavText, BlendMode.srcIn),
    );
  });
}
