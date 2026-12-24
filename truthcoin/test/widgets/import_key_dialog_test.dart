import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart' show SailButton;
import 'package:sidechain_core/rpcs/truthcoin_rpc.dart';
import 'package:truthcoin/widgets/import_key_dialog.dart';

import '../mocks/mock_truthcoin_rpc.dart';
import '../test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final key = 'ab' * 32;
  late _Rpc rpc;

  setUp(() async {
    await GetIt.I.reset();
    rpc = _Rpc();
    GetIt.I.registerLazySingleton<TruthcoinRPC>(() => rpc);
  });

  bool importDisabled(WidgetTester tester) =>
      tester.widget<SailButton>(find.widgetWithText(SailButton, 'Import key')).disabled;

  test('names what is wrong with a key', () {
    expect(privateKeyProblem(''), isNull);
    expect(privateKeyProblem(key), isNull);
    expect(privateKeyProblem('xyz'), contains('0-9 and a-f'));
    expect(privateKeyProblem('abcd'), contains('64 characters'));
  });

  testWidgets('imports a valid key and shows its address', (tester) async {
    await tester.pumpSailPage(const ImportKeyDialog());
    expect(find.textContaining('does not back up this key'), findsOneWidget);
    expect(importDisabled(tester), true);

    await tester.enterText(find.byType(EditableText), key);
    await tester.pump();
    expect(importDisabled(tester), false);

    await tester.tap(find.text('Import key'));
    await tester.pumpAndSettle();
    expect(rpc.lastImportedKey, key);
    expect(find.text('Key imported'), findsOneWidget);
    expect(find.text('tb1qimportedaddress'), findsOneWidget);
  });

  testWidgets('a failed wallet refresh shows its error beside the address', (tester) async {
    rpc.failRefresh = true;
    await tester.pumpSailPage(const ImportKeyDialog());
    await tester.enterText(find.byType(EditableText), key);
    await tester.pump();
    await tester.tap(find.text('Import key'));
    await tester.pumpAndSettle();

    expect(find.text('Key imported'), findsOneWidget);
    expect(find.text('tb1qimportedaddress'), findsOneWidget);
    expect(find.textContaining('Failed to refresh the wallet'), findsOneWidget);
  });

  testWidgets('a short key cannot be sent', (tester) async {
    await tester.pumpSailPage(const ImportKeyDialog());
    await tester.enterText(find.byType(EditableText), 'abcd');
    await tester.pump();

    expect(find.textContaining('64 characters long'), findsOneWidget);
    expect(importDisabled(tester), true);
  });

  testWidgets('a refusal of the node stays on the form', (tester) async {
    rpc.shouldThrowOnImportKey = true;
    await tester.pumpSailPage(const ImportKeyDialog());
    await tester.enterText(find.byType(EditableText), key);
    await tester.pump();
    await tester.tap(find.text('Import key'));
    await tester.pumpAndSettle();

    expect(find.textContaining('The node refused the key'), findsOneWidget);
    expect(find.text('Key imported'), findsNothing);
  });
}

class _Rpc extends TestTruthcoinRPC {
  bool failRefresh = false;

  @override
  Future<void> refreshWallet() async {
    if (failRefresh) {
      throw Exception('wallet is busy');
    }
  }
}
