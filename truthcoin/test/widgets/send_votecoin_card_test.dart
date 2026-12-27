import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart' show SailButton;
import 'package:sidechain_core/rpcs/truthcoin_rpc.dart';
import 'package:truthcoin/widgets/send_votecoin_card.dart';

import '../mocks/mock_truthcoin_rpc.dart';
import '../test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestTruthcoinRPC rpc;
  var reloads = 0;

  setUp(() async {
    await GetIt.I.reset();
    rpc = TestTruthcoinRPC();
    reloads = 0;
    GetIt.I.registerLazySingleton<TruthcoinRPC>(() => rpc);
  });

  Widget card(List<(String, int)> holders) => SingleChildScrollView(
    child: SendVotecoinCard(holders: holders, onSent: () async => reloads++),
  );

  bool sendDisabled(WidgetTester tester) =>
      tester.widget<SailButton>(find.widgetWithText(SailButton, 'Send Votecoin')).disabled;

  testWidgets('sends a whole-unit amount after the confirm step', (tester) async {
    await tester.pumpSailPage(card([('tb1qfirst', 250000)]));
    expect(sendDisabled(tester), true);

    await tester.enterText(find.byType(EditableText).first, ' tb1qdest ');
    await tester.enterText(find.byType(EditableText).last, '5000');
    await tester.pump();
    expect(sendDisabled(tester), false);

    await tester.tap(find.widgetWithText(SailButton, 'Send Votecoin'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('245,000 Votecoin'), findsOneWidget);
    expect(find.text('Check the transfer before it goes to the chain.'), findsOneWidget);
    await tester.tap(find.text('Confirm send'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(rpc.lastVotecoinDest, 'tb1qdest');
    expect(rpc.lastVotecoinAmount, 5000);
    expect(reloads, 1);
    // The success toast closes on a timer.
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('an amount above the balance cannot be sent', (tester) async {
    await tester.pumpSailPage(card([('tb1qfirst', 250000), ('tb1qsecond', 100)]));
    expect(find.text('From'), findsOneWidget);

    await tester.enterText(find.byType(EditableText).first, 'tb1qdest');
    await tester.enterText(find.byType(EditableText).last, '250001');
    await tester.pump();

    expect(find.text('The address holds 250,000 Votecoin.'), findsOneWidget);
    expect(sendDisabled(tester), true);
  });

  testWidgets('a wallet without Votecoin gets no form', (tester) async {
    await tester.pumpSailPage(card(const []));
    expect(find.text('This wallet holds no Votecoin.'), findsOneWidget);
  });
}
