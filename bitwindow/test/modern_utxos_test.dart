import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_utxos.dart';
import 'package:bitwindow/widgets/modern_wallet_panels.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

class _Consolidation extends ChangeNotifier implements ConsolidationProvider {
  @override
  Set<String> get reservedOutpoints => {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Coins extends FakeCoinSelection {
  String? failure;

  @override
  String? get error => null;

  @override
  bool isFrozen(String outpoint) => frozenOutpoints.contains(outpoint);

  @override
  Future<void> setFrozen(String outpoint, bool frozen) async {
    frozen ? frozenOutpoints.add(outpoint) : frozenOutpoints.remove(outpoint);
    notifyListeners();
  }

  @override
  Future<void> setLabel(String outpoint, String label) async {
    if (failure case final failure?) {
      throw Exception(failure);
    }
    labels[outpoint] = label;
    notifyListeners();
  }
}

class _Router extends AppRouter {
  @override
  Future<void> navigate(PageRouteInfo route, {OnNavigationFailure? onFailure}) async {}
}

void main() {
  late WalletFakes fakes;
  late _Coins coins;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    fakes = registerWalletFakes();
    coins = _Coins();
    GetIt.I
      ..unregister<CoinSelectionProvider>()
      ..registerSingleton<CoinSelectionProvider>(coins)
      ..registerSingleton<ConsolidationProvider>(_Consolidation());
    for (final (i, utxo) in fakes.transactions.utxos.indexed) {
      utxo.confirmations = i * 6;
    }
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> show(WidgetTester tester, {Size size = const Size(1256, 900), bool phone = false, bool dark = false}) =>
      pumpModern(
        tester,
        QtPageInsets(
          insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
          child: ModernBack(
            onBack: () async {},
            child: const QtPage(child: UtxosView()),
          ),
        ),
        size: size,
        phone: phone,
        dark: dark,
      );

  String output(int i) => fakes.transactions.utxos[i].output;
  Finder row(int i) => find.byKey(ValueKey('utxo_${output(i)}'));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('a row opens the coin beside the list', (tester) async {
    await show(tester);
    await tap(tester, row(0));

    expect(find.byKey(const ValueKey('utxo_panel')), findsOneWidget);
    expect(find.text('Pending · 0 confirmations'), findsOneWidget);
    expect(find.text('Send This UTXO'), findsOneWidget);
    await modernShot('utxos');
  });

  testWidgets('Send this UTXO closes the page of the coin on a phone', (tester) async {
    addTearDown(() => walletPanelRequest.value = null);
    GetIt.I
      ..registerSingleton<ChainRail>(ChainRail())
      ..registerSingleton<AppRouter>(_Router());
    await show(tester, size: const Size(390, 844), phone: true);
    await tap(tester, row(1));
    expect(find.byKey(const ValueKey('utxo_panel')), findsOneWidget);
    await tap(tester, find.text('Send This UTXO'));

    expect(find.byKey(const ValueKey('utxo_panel')), findsNothing);
    expect(walletPanelRequest.value, WalletPanel.send);
  });

  testWidgets('a frozen coin cannot pay, and the filter hides it', (tester) async {
    await show(tester);
    await tap(tester, row(0));
    await tap(tester, find.byKey(const ValueKey('utxo_freeze')));

    expect(coins.frozenOutpoints, {output(0)});
    expect(tester.widget<ModernButton>(find.byType(ModernButton)).onPressed, isNull);

    await tap(tester, find.byKey(const ValueKey('tool_filter')));
    await tap(tester, find.text('Hide Frozen (1)'));
    expect(row(0), findsNothing);
    expect(row(1), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('filter_No Frozen')));
    expect(row(0), findsOneWidget);
  });

  testWidgets('the panel saves a label, and shows why it could not', (tester) async {
    await show(tester);
    await tap(tester, row(1));
    final field = find.descendant(of: find.byKey(const ValueKey('utxo_label')), matching: find.byType(TextField));
    coins.failure = 'disk full';
    await tester.enterText(field, 'Rent');
    await settle(tester);
    await tap(tester, find.text('Save'));
    expect(find.textContaining('disk full'), findsOneWidget);

    coins.failure = null;
    await tap(tester, find.text('Save'));
    expect(coins.labels, {output(1): 'Rent'});
    expect(find.text('Save'), findsNothing);
    expect(find.text('Rent'), findsNWidgets(3));
  });

  testWidgets('Edit Label of a row opens the panel of the coin, not a dialog', (tester) async {
    await show(tester);
    await tester.tap(row(1), buttons: kSecondaryButton);
    await settle(tester);
    await tap(tester, find.text('Edit Label'));

    expect(find.byKey(const ValueKey('utxo_label')), findsOneWidget);
    expect(find.text('Edit UTXO Label'), findsNothing);
  });

  testWidgets('the menu of the page explains the distribution in a panel', (tester) async {
    await show(tester);
    await tap(tester, find.byKey(const ValueKey('tool_filter')));
    await tap(tester, find.text('About UTXO Distribution'));

    expect(find.byKey(const ValueKey('utxo_distribution_help_panel')), findsOneWidget);
    expect(find.textContaining('Click any bar'), findsOneWidget);
    await modernShot('utxos_help');
    expect(tester.takeException(), isNull);
  });

  testWidgets('search and sort select the rows', (tester) async {
    await show(tester);
    await tap(tester, find.byKey(const ValueKey('tool_search')));
    await tester.enterText(find.byType(TextField), 'salary');
    await settle(tester);
    expect(row(0), findsOneWidget);
    expect(row(1), findsNothing);
    await tester.enterText(find.byType(TextField), 'nothing here');
    await settle(tester);
    expect(find.text('No UTXOs match'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('tool_search')));

    await tap(tester, find.byKey(const ValueKey('tool_filter')));
    await tap(tester, find.text('Sort by Amount'));
    expect(tester.getTopLeft(row(2)).dy, lessThan(tester.getTopLeft(row(0)).dy));
  });

  testWidgets('the panel leaves with a coin that the wallet spent', (tester) async {
    await show(tester);
    await tap(tester, row(0));
    fakes.transactions.utxos = fakes.transactions.utxos.sublist(1);
    fakes.transactions.notifyListeners();
    await settle(tester);
    expect(find.text('Not in this wallet'), findsOneWidget);
  });

  testWidgets('a small bar stands out from the dark card', (tester) async {
    await show(tester, dark: true);
    final bar = find.descendant(of: find.byKey(const ValueKey('utxo_bar_4')), matching: find.byType(Container));
    final barColor = (tester.widget<Container>(bar).decoration! as BoxDecoration).color!;
    final card = SailTheme.of(tester.element(bar)).colors.backgroundSecondary;
    final shown = Color.alphaBlend(barColor, card);
    expect((shown.computeLuminance() + 0.05) / (card.computeLuminance() + 0.05), greaterThan(1.5));
  });

  testWidgets('a failed read shows its error and no count', (tester) async {
    fakes.transactions.error = 'node is down';
    await show(tester);
    expect(find.text('Node is down'), findsOneWidget);
    expect(find.text('-'), findsNWidgets(9));
  });

  testWidgets('five thousand coins build only the rows on screen', (tester) async {
    final coin = fakes.transactions.utxos.first;
    fakes.transactions.utxos = [
      for (var i = 0; i < 5000; i++)
        coin.deepCopy()
          ..output = '${'ab' * 32}:$i'
          ..valueSats = Int64(i),
    ];
    await show(tester);
    expect(find.byType(ModernRow).evaluate().length, lessThan(30));
  });

  for (final (name, size, phone) in [
    ('wide', const Size(1920, 1080), false),
    ('narrow', const Size(760, 900), false),
    ('phone', const Size(390, 844), true),
  ]) {
    testWidgets('$name shows the list and the coin with no overflow', (tester) async {
      await show(tester, size: size, phone: phone, dark: name == 'narrow');
      await settle(tester);
      await modernShot('utxos_$name');
      await tap(tester, row(0));
      expect(find.byKey(const ValueKey('utxo_panel')), findsOneWidget);
      await modernShot('utxos_${name}_panel');
      expect(tester.takeException(), isNull);
    });
  }
}
