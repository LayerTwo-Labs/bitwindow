import 'package:bitwindow/pages/wallet/denability_page.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart' hide DetailRow;
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

import 'test_utils.dart';

class _FakeTransactionProvider extends ChangeNotifier implements TransactionProvider {
  @override
  bool coinsRead = false;

  @override
  String? error;

  @override
  List<UnspentOutput> utxos = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

UnspentOutput _coin(String c, {bool denied = false}) => UnspentOutput(
  output: '${c * 64}:0',
  valueSats: Int64(1000),
  denialInfo: denied
      ? DenialInfo(id: Int64(1), numHops: 3, nextExecutionTime: Timestamp.fromDateTime(DateTime.utc(2030)))
      : null,
);

void main() {
  late _FakeTransactionProvider provider;

  setUp(() async {
    await GetIt.I.reset();
    await registerTestDependencies();
    provider = _FakeTransactionProvider();
    GetIt.I.registerSingleton<TransactionProvider>(provider);
  });

  tearDown(() => GetIt.I.reset());

  DenyAllState stateOf() {
    final model = DeniabilityViewModel();
    addTearDown(model.dispose);
    return model.denyAllState;
  }

  test('a wallet with no UTXOs does not say they all have deniability', () {
    provider.coinsRead = true;

    final state = stateOf();

    expect(state.text, 'This wallet has no UTXOs to deny');
    expect(state.canDeny, isFalse);
  });

  test('a failed coin read hides the old count and stops Deny All', () {
    provider
      ..coinsRead = true
      ..utxos = [_coin('a'), _coin('b')]
      ..error = 'Bitcoin Core does not answer. Make sure it runs, then try again.';

    final state = stateOf();

    expect(state.text, 'Could not read the UTXOs');
    expect(state.canDeny, isFalse);
  });

  test('no count shows before the first coin read', () {
    final state = stateOf();

    expect(state.text, 'Reading the UTXOs');
    expect(state.canDeny, isFalse);
  });

  test('all UTXOs with deniability keep their text', () {
    provider
      ..coinsRead = true
      ..utxos = [_coin('a', denied: true)];

    final state = stateOf();

    expect(state.text, 'All UTXOs already have active deniability');
    expect(state.canDeny, isFalse);
  });

  test('UTXOs with no deniability can start Deny All', () {
    provider
      ..coinsRead = true
      ..utxos = [_coin('a'), _coin('b', denied: true), _coin('c')];

    final state = stateOf();

    expect(state.text, 'Click here to start deniability on all 2 UTXOs');
    expect(state.canDeny, isTrue);
  });

  testWidgets('the strip shows the state text and turns Deny All off', (tester) async {
    var pressed = 0;
    await tester.pumpSailPage(
      SizedBox(
        width: 1200,
        child: DenyAllButton(onPressed: () => pressed++, state: const DenyAllReadFailed()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not read the UTXOs'), findsOneWidget);
    await tester.tap(find.text('Deny All'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(pressed, 0);
  });
}
