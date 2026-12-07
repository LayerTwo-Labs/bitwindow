import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:flutter/foundation.dart';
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

  test('the rail holds the running chains, the chains with a problem, and the open chain', () {
    binaries.up.add(BinaryType.BINARY_TYPE_THUNDER);
    binaries.failed[BinaryType.BINARY_TYPE_TRUTHCOIN] = 'port 6000 in use';

    final model = ChainRailViewModel();
    final entries = {for (final entry in model.entries(open: module('BitNames'))) entry.module.appName: entry};

    expect(entries.keys, unorderedEquals(['Thunder', 'Truthcoin', 'BitNames']));
    expect(entries['Thunder']!.state, ChainRailState.running);
    expect(entries['Truthcoin']!.state, ChainRailState.problem);
    expect(entries['Truthcoin']!.problem, 'port 6000 in use');
    expect(entries['BitNames']!.state, ChainRailState.stopped);
    model.dispose();
  });

  test('a running chain shows no problem, also with an old startup error', () {
    binaries.up.add(BinaryType.BINARY_TYPE_THUNDER);
    binaries.failed[BinaryType.BINARY_TYPE_THUNDER] = 'old error';

    final model = ChainRailViewModel();
    expect(model.entries().single.state, ChainRailState.running);
    model.dispose();
  });
}
