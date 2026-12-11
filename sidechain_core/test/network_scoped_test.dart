import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/sidechain_core.dart';

class _Scoped implements NetworkScoped {
  int resets = 0;

  @override
  Future<void> onNetworkChanged() async => resets++;
}

void main() {
  tearDown(NetworkScopedRegistry.clearRegistrations);

  test('clearAll skips the providers it is told to keep', () async {
    final kept = NetworkScopedRegistry.enrol(_Scoped());
    final cleared = NetworkScopedRegistry.enrol(_Scoped());

    await NetworkScopedRegistry.clearAll(except: [kept]);

    expect(kept.resets, 0);
    expect(cleared.resets, 1);
  });
}
