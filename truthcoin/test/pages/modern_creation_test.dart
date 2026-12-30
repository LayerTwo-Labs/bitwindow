import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/pages/market_creation_page.dart';

import '../fixtures/test_data.dart';
import '../mocks/mock_truthcoin_rpc.dart';
import '../modern_fakes.dart';
import '../modern_harness.dart';
import '../test_utils.dart';

const _question = 'Will the coin price close above 200,000 dollars on 31 December 2027?';

class _Router extends RootStackRouter {
  @override
  List<AutoRoute> get routes => [];
}

/// Counts the ways back of the page.
class _FakeRouter extends _Router {
  int backs = 0;

  @override
  Future<bool> maybePop<T extends Object?>([T? result]) async {
    backs++;
    return true;
  }
}

void main() {
  late TestTruthcoinRPC rpc;
  late _FakeRouter router;

  setUpAll(loadSailFonts);
  setUp(() async {
    router = _FakeRouter();
    rpc = (await registerTruthcoinFakes()).rpc
      ..slotListResponse = TestData.sampleSlotList
      ..openPeriodsResponse = [
        for (final (index, sats) in [(21, 5000), (23, 18)])
          {
            'period_index': index,
            'cheapest_available_slot_sats': sats,
            'cheapest_available_tier': 0,
            'slots_available_by_tier': [30, 30, 30, 30, 30],
          },
      ];
  });
  tearDown(() => GetIt.I.reset());

  Widget page() => StackRouterScope(controller: router, stateHash: 0, child: const MarketCreationPage());
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder field(String name) => find.descendant(of: key(name), matching: find.byType(EditableText));
  Finder button(String label) => find.widgetWithText(ModernButton, label);
  bool enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label)).onPressed != null;
  String row(WidgetTester tester, String label) =>
      tester.widget<ModernValueRow>(find.byWidgetPredicate((w) => w is ModernValueRow && w.label == label)).value;

  Future<void> pick(WidgetTester tester, String select, String option) async {
    await tapModern(tester, key(select));
    await tapModern(tester, find.textContaining(option).last);
  }

  Future<void> fillQuestion(WidgetTester tester) async {
    await typeModern(tester, field('creation_title'), _question);
    await typeModern(tester, field('creation_text'), 'The daily close on the largest exchange by volume.');
  }

  Future<void> addNew(WidgetTester tester, String header) async {
    await tapModern(tester, key('add_decision'));
    await typeModern(tester, field('decision_Header'), header);
    await tapModern(tester, button('Done'));
  }

  testWidgets('a market with a claimed and a new decision goes to the node', (tester) async {
    await pumpModern(tester, page());
    expect(find.text('Your question shows here'), findsOneWidget);
    expect(find.text('What Happens Next'), findsOneWidget);
    expect(enabled(tester, 'Create Market'), isFalse);
    await modernShot('creation_empty');

    await fillQuestion(tester);
    await tapModern(tester, key('add_decision'));
    await modernShot('creation_decision');
    final slot = (TestData.sampleSlotList.firstWhere((s) => s['decision'] != null))['decision_id_hex'] as String;
    await pick(tester, 'existing_decision', slot);
    expect(find.text('Slot $slot'), findsOneWidget);
    expect(row(tester, 'Decision Listing'), startsWith('0'));

    await addNew(tester, 'Close above 200,000?');
    expect(find.text('Binary · Period 21'), findsOneWidget);
    expect(row(tester, 'Outcomes'), '4');
    expect(row(tester, 'Network Fee'), '1 sat/byte');
    expect(row(tester, 'Decision Listing'), contains('5000'));
    expect(find.text('2 decisions · fee 0.5%'), findsOneWidget);
    await modernShot('creation');

    await tapModern(tester, button('Create Market'));
    expect(find.text('Confirm Create'), findsOneWidget);
    expect(row(tester, 'Trading Fee'), '0.5%');
    await modernShot('creation_confirm');
    expect(rpc.lastMarketCreateDimensions, isNull);
    await tapModern(tester, button('Confirm Create'));

    expect(jsonDecode(rpc.lastMarketCreateDimensions!), [
      {'type': 'existing', 'id': slot},
      {'type': 'new', 'period_index': 21, 'decision_type': 'binary', 'header': 'Close above 200,000?'},
    ]);
    expect(rpc.lastMarketCreateInitialLiquidity, 100000);
    expect(rpc.lastMarketCreateMaxListingFeeSats, 5000);
    expect(router.backs, 1);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a refusal of the node shows in the preview', (tester) async {
    rpc.marketCreateError = 'Listing fee exceeds the limit';
    await pumpModern(tester, page());
    await fillQuestion(tester);
    await addNew(tester, 'Close above 200,000?');
    await tapModern(tester, button('Create Market'));
    await tapModern(tester, button('Confirm Create'));
    expect(find.textContaining('Listing fee exceeds the limit'), findsOneWidget);
    expect(router.backs, 0);
    await modernShot('creation_refused');
  });

  testWidgets('an edit beside the confirm stops the create until the user checks it again', (tester) async {
    await pumpModern(tester, page());
    await fillQuestion(tester);
    await addNew(tester, 'Close above 200,000?');
    await tapModern(tester, button('Create Market'));
    expect(find.text('Confirm Create'), findsOneWidget);

    await typeModern(tester, field('creation_liquidity'), '50000000');
    await tapModern(tester, button('Confirm Create'));
    expect(rpc.lastMarketCreateDimensions, isNull);
    expect(find.text('The market changed. Check it again.'), findsOneWidget);
    expect(router.backs, 0);

    await tapModern(tester, button('Create Market'));
    await tapModern(tester, button('Confirm Create'));
    expect(rpc.lastMarketCreateInitialLiquidity, 50000000);
    expect(router.backs, 1);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('no confirm creates no market', (tester) async {
    await pumpModern(tester, page());
    await fillQuestion(tester);
    await addNew(tester, 'Close above 200,000?');
    await tapModern(tester, button('Create Market'));
    await tapModern(tester, key('modern_panel_back'));
    expect(find.text('Preview'), findsOneWidget);
    expect(rpc.lastMarketCreateDimensions, isNull);
  });

  testWidgets('a market with its own β needs its cost first', (tester) async {
    await pumpModern(tester, page());
    await fillQuestion(tester);
    await pick(tester, 'creation_method', 'Advanced');
    expect(find.text('Press Calculate Cost to read the subsidy.'), findsOneWidget);
    expect(button('Create Market'), findsNothing);
    expect(enabled(tester, 'Calculate Cost'), isFalse);

    await addNew(tester, 'Close above 200,000?');
    expect(row(tester, 'Total Before Network Fee'), '–');
    await modernShot('creation_beta');
    await tapModern(tester, button('Calculate Cost'));
    expect(enabled(tester, 'Create Market'), isTrue);
    expect(row(tester, 'Total Before Network Fee'), isNot('–'));
    await modernShot('creation_beta_cost');

    await typeModern(tester, field('creation_beta'), '9');
    expect(button('Create Market'), findsNothing);
    expect(enabled(tester, 'Calculate Cost'), isTrue);
  });

  testWidgets('a fee preset fills in the trading fee', (tester) async {
    await pumpModern(tester, page());
    await pick(tester, 'creation_presets', '2.0%');
    expect(tester.widget<EditableText>(field('creation_fee')).controller.text, '2.0');
  });

  testWidgets('a new decision shows its fault, takes a range and options, and leaves', (tester) async {
    await pumpModern(tester, page());
    await tapModern(tester, key('add_decision'));
    expect(enabled(tester, 'Done'), isFalse);
    await pick(tester, 'decision_type', 'Scaled');
    await typeModern(tester, field('decision_Header'), 'Coin price');
    await typeModern(tester, field('decision_Max'), '0');
    expect(find.text('Max must be more than min.'), findsNWidgets(2));
    expect(enabled(tester, 'Done'), isFalse);
    await modernShot('creation_range');

    await pick(tester, 'decision_type', 'Category');
    await typeModern(tester, find.widgetWithText(ModernField, 'Option 1'), 'Red');
    await modernShot('creation_options');
    await tapModern(tester, find.text('Add Option'));
    expect(key('remove_option_3'), findsOneWidget);
    await tapModern(tester, key('remove_option_3'));

    await tapModern(
      tester,
      find.byWidgetPredicate((w) => w is ModernFieldButton && w.tooltip == 'Remove').hitTestable(),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Coin price'), findsNothing);
    expect(find.text('Preview'), findsOneWidget);
  });

  testWidgets('a period failure shows', (tester) async {
    rpc.openPeriodsError = 'connection refused';
    await pumpModern(tester, page());
    await modernShot('creation_periods');
    expect(find.textContaining('The open periods did not load'), findsOneWidget);
  });

  testWidgets('a phone shows the liquidity method in full', (tester) async {
    await pumpModern(tester, page(), size: phoneSize, phone: true);
    final method = find.descendant(of: key('creation_method'), matching: find.text(LiquidityMethod.values.first.label));
    await tester.ensureVisible(method);
    expect(textLinesModern(tester, method).$2, isFalse);
  });

  testWidgets('a phone closes the preview, then leaves the page', (tester) async {
    await pumpModern(tester, page(), size: phoneSize, phone: true);
    await fillQuestion(tester);
    await addNew(tester, 'Close above 200,000?');
    expect(key('decision_panel'), findsNothing);
    await tapModern(tester, button('Preview'));
    await tapModern(tester, button('Create Market'));
    await tapModern(tester, button('Confirm Create'));
    expect(key('preview_panel'), findsNothing);
    expect(router.backs, 1);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('pictures', (tester) async {
    await modernShots(
      tester,
      'creation_page',
      page,
      open: () async {
        if (key('preview_panel').evaluate().isEmpty) await tapModern(tester, key('creation_preview'));
      },
    );
  });
}
