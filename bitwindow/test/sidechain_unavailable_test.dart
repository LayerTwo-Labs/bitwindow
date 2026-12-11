import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

class _Binaries extends ChangeNotifier implements BinaryProvider {
  @override
  bool isStopping(Binary binary) => false;

  @override
  bool isSidechainUp(Binary binary) => false;

  @override
  bool isInitializing(Binary binary) => false;

  @override
  String? connectionError(Binary binary) => 'start bitassets: BitAssets has no build for eCash yet.';

  @override
  String? startupError(Binary binary) => null;

  @override
  String? orchestratorName(Binary binary) => 'bitassets';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Backend extends ChangeNotifier implements BackendStateProvider {
  @override
  Map<String, BinaryStatusMsg> binaries = {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Backend backend;

  setUp(() async {
    await GetIt.I.reset();
    backend = _Backend();
    GetIt.I.registerSingleton<BinaryProvider>(_Binaries());
    GetIt.I.registerSingleton<BackendStateProvider>(backend);
  });

  tearDown(() => GetIt.I.reset());

  test('a build without the network of the node is not available, and cannot start', () {
    backend.binaries['bitassets'] = BinaryStatusMsg(
      name: 'bitassets',
      unavailable: 'BitAssets has no build for eCash yet.',
    );

    final status = sidechainNodeStatus(BitAssets());

    expect(status.label, 'Not available');
    expect(status.detail, 'BitAssets has no build for eCash yet.');
    expect(status.tone, SailStatusTone.neutral);
    expect(sidechainStartable(BitAssets()), isFalse);
  });

  test('a build that lists the network of the node can start', () {
    backend.binaries['bitassets'] = BinaryStatusMsg(name: 'bitassets');

    expect(sidechainUnavailable(BitAssets()), isNull);
    expect(sidechainStartable(BitAssets()), isTrue);
    expect(sidechainNodeStatus(BitAssets()).label, 'Not running');
  });
}
