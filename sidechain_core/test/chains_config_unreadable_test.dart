import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/config/chains_config_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late File file;

  Future<ChainsConfigProvider> unparsable() async {
    final dir = await Directory.systemTemp.createTemp('chains_config_');
    addTearDown(() => dir.delete(recursive: true));
    file = File('${dir.path}/chains_config.json');
    await file.writeAsString('{"version": 36, "binaries": {"zside": "" // note}}');
    final provider = await ChainsConfigProvider.create(appDir: dir, paranoidMode: true);
    addTearDown(provider.dispose);
    return provider;
  }

  test('an unparsable config reports why and yields no binaries', () async {
    final provider = await unparsable();

    expect(provider.loadError, contains('FormatException'));
    expect(provider.getConfig('zside'), isNull);
    expect(provider.buildBinaries(), isEmpty);
  });

  test('a fixed file loads on retry', () async {
    final provider = await unparsable();
    expect(await provider.retryLoad(), isFalse);

    await file.writeAsString('{"version": 36, "binaries": {"zside": {"name": "zSide"}}}');

    expect(await provider.retryLoad(), isTrue);
    expect(provider.loadError, isNull);
    expect(provider.getConfig('zside'), {'name': 'zSide'});
  });

  test('restoring defaults writes the bundled config', () async {
    final provider = await unparsable();

    await provider.restoreDefaults();

    expect(provider.loadError, isNull);
    expect(provider.getConfig('zside'), isNotNull);
    expect(file.readAsStringSync(), File('assets/chains_config.json').readAsStringSync());
  });
}
