import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

const _challenge = '001442016c7be29dcc0f977f93e70fb5acccbb90bd2c';
const _peer = 'node.signet.drivechain.info:38333';

class _Conf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  String getCurrentConfigContent() => 'chain=signet\n\n[signet]\naddnode=$_peer\nsignetchallenge=$_challenge\n';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    GetIt.I.registerSingleton<BitcoinConfProvider>(_Conf());
  });

  tearDown(() async => GetIt.I.reset());

  test('a preset keeps the signet peer and challenge the backend wrote', () async {
    final model = BitcoinConfigEditorViewModel();
    addTearDown(model.dispose);
    await model.loadConfig();

    model.applyPreset(ConfigPreset.performance);

    expect(model.workingConfig!.getSetting('signetchallenge', section: 'signet'), _challenge);
    expect(model.workingConfig!.getSetting('addnode', section: 'signet'), _peer);
  });
}
