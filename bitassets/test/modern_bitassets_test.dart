import 'dart:async';

import 'package:bitassets/pages/tabs/amm_page.dart';
import 'package:bitassets/pages/tabs/asset_explorer_page.dart';
import 'package:bitassets/pages/tabs/auction_browser_page.dart';
import 'package:bitassets/pages/tabs/dutch_auction_page.dart';
import 'package:bitassets/pages/tabs/reserve_register_page.dart';
import 'package:bitassets/providers/asset_analytics_provider.dart';
import 'package:bitassets/providers/bitassets_provider.dart';
import 'package:bitassets/providers/favorites_provider.dart';
import 'package:bitassets/providers/price_alert_provider.dart';
import 'package:bitassets/routing/router.dart';
import 'package:bitassets/widgets/modern_swap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';
import 'package:sail_ui/shell/publish_key_panel.dart';

import '../../sail_ui/test/modern_harness.dart';
import 'mocks/rpc_mock_bitassets.dart';
import 'test_utils.dart';

BitAssetEntry _asset(String name, String start, {BitAssetDetails? details}) => BitAssetEntry(
  sequenceID: 14,
  hash: start.padRight(64, 'b'),
  plaintextName: name,
  details: details ?? BitAssetDetails(),
);

final _gold = _asset(
  'gold',
  '7d3e91a0c4',
  details: BitAssetDetails(
    commitment: 'c' * 64,
    socketAddrV4: '203.0.113.7:6004',
    encryptionPubkey: 'enc1${'w' * 58}',
  ),
);
final _coffee = _asset('coffee', 'c05b2e8f71');
final _silver = _asset('silver', '51a0ff2c18');
final _tickets = _asset('tickets', '99c0d1e2f3');
final _vault = _asset('vault gold', '44aa0b1c2d');

DutchAuctionEntry _auction(
  String id,
  BitAssetEntry base, {
  int start = 80,
  int duration = 100,
  String? baseId,
  String quoteId = 'btc',
}) => DutchAuctionEntry(
  id: id * 64,
  baseAsset: baseId ?? base.hash,
  quoteAsset: quoteId,
  baseAmount: 500,
  initialPrice: 200000,
  finalPrice: 100000,
  startBlock: start,
  duration: duration,
  status: 'Unknown',
);

class _RPC extends MockBitAssetsRPC {
  Object? listError;
  Object? auctionsError;
  Object? heightError;
  Object? bidError;
  Object? createError;
  Object? swapError;
  Object? transferError;
  bool pool = true;
  bool assetPool = false;
  Completer<void>? pendingPrice;
  Completer<int>? pendingBid;
  Completer<void>? pendingTransfer;
  Completer<void>? pendingSwap;
  final bids = <(String, int)>[];
  final created = <DutchAuctionParams>[];
  final swaps = <(String, String, int)>[];
  final transfers = <(String, String, int, int)>[];
  final reserved = <String>[];
  final registered = <(String, BitAssetRequest?)>[];

  static void _check(Object? error) {
    if (error != null) {
      throw Exception(error);
    }
  }

  @override
  Future<int> getBlockCount() async {
    _check(heightError);
    return 100;
  }

  @override
  Future<List<BitAssetEntry>> listBitAssets() async {
    _check(listError);
    return [_gold, _coffee, _silver, _tickets, if (moreAuctions.isNotEmpty) _vault];
  }

  @override
  Future<List<SidechainUTXO>> listUTXOs() async => [
    for (final (asset, amount) in [(_gold, 1200), (_coffee, 40)])
      BitAssetsUTXO.fromJson({
        'outpoint': {
          'Regular': {'txid': asset.hash, 'vout': 0},
        },
        'output': {
          'address': '3xWk7dEoLfqPbR9h',
          'content': {
            'BitAsset': [asset.hash, amount],
          },
        },
      }),
  ];

  List<DutchAuctionEntry> moreAuctions = [];

  @override
  Future<List<DutchAuctionEntry>> dutchAuctions() async => [
    if (auctionsError case final error?) throw Exception(error),
    ...moreAuctions,
    _auction('a', _gold),
    _auction('b', _silver, start: 150),
    _auction('c', _coffee, start: 10, duration: 20),
  ];

  @override
  Future<int> dutchAuctionBid({required String dutchAuctionId, required int bidSize}) async {
    _check(bidError);
    bids.add((dutchAuctionId, bidSize));
    return pendingBid?.future ?? 25;
  }

  @override
  Future<String> dutchAuctionCreate(DutchAuctionParams params) async {
    _check(createError);
    created.add(params);
    return 'd' * 64;
  }

  @override
  Future<double?> getAmmPrice({required String base, required String quote}) async {
    await pendingPrice?.future;
    if (!pool) return null;
    return base == 'btc' ? 2500 / 5000000 : 5000000 / 2500;
  }

  @override
  Future<AmmPoolState?> getAmmPoolState({required String asset0, required String asset1}) async =>
      pool && {asset0, asset1}.contains(_gold.hash) && {asset0, asset1}.contains('btc')
      ? AmmPoolState(reserve0: 5000000, reserve1: 2500, outstandingLpTokens: 111803, creationTxid: 'e' * 64)
      : assetPool && {asset0, asset1}.containsAll({_gold.hash, _silver.hash})
      ? AmmPoolState(reserve0: 50000000, reserve1: 500, outstandingLpTokens: 500, creationTxid: 'd' * 64)
      : null;

  @override
  Future<int> ammSwap({required String assetSpend, required String assetReceive, required int amountSpend}) async {
    await pendingSwap?.future;
    _check(swapError);
    swaps.add((assetSpend, assetReceive, amountSpend));
    return amountSpend * 2;
  }

  @override
  Future<String> transferBitAsset({
    required String assetId,
    required String dest,
    required int amount,
    required int feeSats,
  }) async {
    await pendingTransfer?.future;
    _check(transferError);
    transfers.add((assetId, dest, amount, feeSats));
    return 'f' * 64;
  }

  @override
  Future<String> getSideAddress() async => '3xWk7dEoLfqPbR9h2vNc';

  @override
  Future<String> reserveBitAsset(String name) async {
    reserved.add(name);
    return 'f' * 64;
  }

  @override
  Future<String> registerBitAsset(String plaintextName, BitAssetRequest? data) async {
    registered.add((plaintextName, data));
    return 'e' * 64;
  }
}

void main() {
  late _RPC rpc;
  late FakeChainNavigator navigator;
  late FakeWalletReader wallets;

  setUpAll(loadModernFonts);

  setUp(() async {
    await GetIt.I.reset();
    await registerTestDependencies();
    rpc = _RPC();
    navigator = FakeChainNavigator();
    GetIt.I.registerSingleton<BitAssetsRPC>(rpc);
    GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
    GetIt.I.registerSingleton<ChainNavigator>(navigator);
    wallets = FakeWalletReader();
    GetIt.I.registerSingleton<WalletReaderProvider>(wallets);
    GetIt.I.registerLazySingleton<SidechainBalanceProvider>(() => SidechainBalanceProvider(sidechain: rpc));
    GetIt.I.registerLazySingleton<BitAssetsProvider>(BitAssetsProvider.new, dispose: (p) => p.dispose());
    GetIt.I.registerLazySingleton<AssetAnalyticsProvider>(AssetAnalyticsProvider.new, dispose: (p) => p.dispose());
    GetIt.I.registerLazySingleton<FavoritesProvider>(FavoritesProvider.new, dispose: (p) => p.dispose());
    GetIt.I.registerLazySingleton<PriceAlertProvider>(PriceAlertProvider.new, dispose: (p) => p.dispose());
  });

  tearDown(() => GetIt.I.reset());

  /// Opens [page], and closes it with its timers after [body].
  Future<void> run(
    WidgetTester tester,
    Widget page,
    Future<void> Function() body, {
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModern(tester, page, size: size, phone: phone, dark: dark, shell: true);
    await tester.pumpAndSettle();
    await body();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
    await GetIt.I.reset();
  }

  Finder field(String label) =>
      find.descendant(of: find.widgetWithText(ModernField, label), matching: find.byType(EditableText));

  Finder round(String tooltip) =>
      find.byWidgetPredicate((widget) => widget is ModernRoundButton && widget.tooltip == tooltip, skipOffstage: false);

  Finder button(String label) => find.widgetWithText(ModernButton, label);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.pump();
    await tester.tap(finder.first);
    await tester.pumpAndSettle();
  }

  Future<void> action(WidgetTester tester, String label) => tap(
    tester,
    find.descendant(of: find.widgetWithText(ModernAction, label), matching: find.byType(SailTappable)),
  );

  Future<void> row(WidgetTester tester, String title) => tap(tester, find.widgetWithText(ModernRow, title));

  Future<void> enter(WidgetTester tester, String label, String text) async {
    await tester.enterText(field(label), text);
    await tester.pumpAndSettle();
  }

  Future<void> openSwap(WidgetTester tester) async {
    await action(tester, 'Swap');
    await tap(tester, find.textContaining('You Receive'));
    await tap(tester, find.descendant(of: find.byType(SailMenuItem), matching: find.text('gold')));
    await tester.enterText(find.byKey(const ValueKey('swap_amount')), '100000');
    await tester.pumpAndSettle();
  }

  String notice() => GetIt.I.get<NotificationProvider>().history.first.content;

  group('BitAssets', () {
    testWidgets('shows the assets of the wallet, the open auctions and the other assets', (tester) async {
      await run(tester, const BitAssetsTabPage(), () async {
        expect(find.widgetWithText(ModernRow, 'gold'), findsOneWidget);
        expect(find.text('1 200'), findsOneWidget);
        expect(find.widgetWithText(ModernRow, 'silver'), findsOneWidget);
        expect(find.text('Ends in 80 blocks'), findsOneWidget);
        expect(find.text('Starts in 50 blocks'), findsOneWidget);
        expect(find.text('Ended'), findsNothing);

        await action(tester, 'Messaging');
        await tap(tester, find.text('See All ›').first);
        await tap(tester, find.text('See All ›').last);
        expect(navigator.tabs, ['BitAssetsMessagingRoute', 'AuctionBrowserTabRoute', 'AssetExplorerTabRoute']);
      });
    });

    testWidgets('one search filters the three lists', (tester) async {
      await run(tester, const BitAssetsTabPage(), () async {
        await tap(tester, find.byKey(const ValueKey('tool_search')));
        await tester.enterText(find.byType(EditableText), 'silver');
        await tester.pumpAndSettle();
        expect(find.widgetWithText(ModernRow, 'silver'), findsOneWidget);
        expect(find.widgetWithText(ModernRow, 'silver for ${activeTicker.symbol}'), findsOneWidget);
        expect(find.widgetWithText(ModernRow, 'gold'), findsNothing);
        expect(find.text('No assets match your search'), findsOneWidget);
      });
    });

    testWidgets('shows a read error', (tester) async {
      rpc.listError = 'offline';
      await run(tester, const BitAssetsTabPage(), () async {
        expect(find.textContaining('Could not load BitAssets: offline'), findsWidgets);
        expect(find.text('No other BitAssets registered yet'), findsNothing);
        expect(find.text('Your wallet holds no BitAssets.'), findsNothing);
      });
    });

    testWidgets('a failed auction read shows only on the auctions', (tester) async {
      rpc.auctionsError = 'down';
      await run(tester, const BitAssetsTabPage(), () async {
        expect(find.textContaining('Could not load auctions: down'), findsOneWidget);
        expect(find.textContaining('Could not load BitAssets'), findsNothing);
      });
    });

    testWidgets('an asset shows its fields, and becomes a favorite', (tester) async {
      final copied = watchClipboard(tester);
      await run(tester, const BitAssetsTabPage(), () async {
        await row(tester, 'gold');
        expect(find.text('In your wallet'), findsOneWidget);
        await tap(tester, find.text('203.0.113.7:6004'));
        expect(copied, ['203.0.113.7:6004']);
        await action(tester, 'Favorite');
        expect(GetIt.I.get<FavoritesProvider>().isFavorite(_gold.hash), isTrue);
        expect(find.widgetWithText(ModernAction, 'Remove Favorite'), findsOneWidget);
      });
    });

    testWidgets('sends an asset, and keeps the error in the panel', (tester) async {
      await run(tester, const BitAssetsTabPage(), () async {
        await row(tester, 'gold');
        await action(tester, 'Send');
        await tap(tester, button('Send'));
        expect(find.byType(ModernFormError), findsOneWidget);

        await enter(tester, 'Destination Address', '3abc');
        await enter(tester, 'Amount', '5');
        rpc.transferError = 'no funds';
        await tap(tester, button('Send'));
        expect(find.textContaining('No funds'), findsOneWidget);

        rpc.transferError = null;
        await tap(tester, button('Send'));
        expect(rpc.transfers, [(_gold.hash, '3abc', 5, 1000)]);
        expect(find.byType(ModernFormError), findsNothing);
      });
    });

    testWidgets('the panel holds while a send runs, and then shows its error', (tester) async {
      rpc.pendingTransfer = Completer();
      await run(tester, const BitAssetsTabPage(), () async {
        await row(tester, 'gold');
        await action(tester, 'Send');
        await enter(tester, 'Destination Address', '3abc');
        await enter(tester, 'Amount', '5');
        rpc.transferError = 'no funds';
        await tester.tap(button('Send'));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('modern_panel_back')), warnIfMissed: false);
        await tester.pump();
        expect(find.text('Send BitAsset'), findsOneWidget);
        rpc.pendingTransfer!.complete();
        await tester.pumpAndSettle();
        expect(find.text('Send BitAsset'), findsOneWidget);
        expect(find.textContaining('No funds'), findsOneWidget);
      });
    });

    testWidgets('the error of one asset does not show in the form of the next asset', (tester) async {
      await run(tester, const BitAssetsTabPage(), () async {
        await row(tester, 'gold');
        await action(tester, 'Send');
        await tap(tester, button('Send'));
        expect(find.byType(ModernFormError), findsOneWidget);
        await tap(tester, round('Back'));
        await tap(tester, find.byKey(const ValueKey('modern_panel_close')));
        await row(tester, 'coffee');
        await action(tester, 'Send');
        expect(find.byType(ModernFormError), findsNothing);
      });
    });

    testWidgets('an asset with no amount has no send', (tester) async {
      await run(tester, const BitAssetsTabPage(), () async {
        await row(tester, 'silver');
        await action(tester, 'Send');
        expect(find.text('Destination Address'), findsNothing);
        expect(find.text('No additional metadata configured'), findsOneWidget);
      });
    });

    testWidgets('shows and copies the receive address', (tester) async {
      final copied = watchClipboard(tester);
      await run(tester, const BitAssetsTabPage(), () async {
        await tap(tester, find.text('Receive'));
        await tap(tester, button('Copy'));
        expect(copied, ['3xWk7dEoLfqPbR9h2vNc']);
      });
    });

    testWidgets('the receive panel closes when the wallet changes', (tester) async {
      await run(tester, const BitAssetsTabPage(), () async {
        await tap(tester, find.text('Receive'));
        expect(button('Copy'), findsOneWidget);
        wallets.select('w2');
        await tester.pump(const Duration(milliseconds: 500));
        expect(button('Copy'), findsNothing);
      });
    });

    testWidgets('reserves a name', (tester) async {
      await run(tester, const BitAssetsTabPage(), () async {
        await action(tester, 'Register');
        await tap(tester, find.byKey(const ValueKey('pill_Reserve')));
        await tap(tester, button('Reserve'));
        expect(rpc.reserved, isEmpty);
        await enter(tester, 'Plaintext Name', 'platinum');
        await tap(tester, button('Reserve'));
        expect(rpc.reserved, ['platinum']);
      });
    });

    testWidgets('registers an asset with its keys', (tester) async {
      await run(tester, const BitAssetsTabPage(), () async {
        await action(tester, 'Register');
        await enter(tester, 'Plaintext Name', 'platinum');
        await enter(tester, 'Initial Supply', '900');
        await row(tester, 'Encryption Pubkey');
        expect(find.byType(PublishKeyPanel), findsOneWidget);
        await tap(tester, find.byType(ModernSwitchRow));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tap(tester, button('Register'));
        expect(rpc.registered.single.$1, 'platinum');
        expect(rpc.registered.single.$2?.initialSupply, 900);
      });
    });

    testWidgets('the guide reserves, then registers', (tester) async {
      await run(tester, const BitAssetsTabPage(), () async {
        await action(tester, 'Register');
        await tap(tester, find.byKey(const ValueKey('modern_panel_menu')));
        await tap(tester, find.text('Create BitAsset Step by Step'));
        await enter(tester, 'Asset Name', 'platinum');
        await tap(tester, button('Reserve Name'));
        expect(rpc.reserved, ['platinum']);
        await enter(tester, 'Initial Supply', '900');
        await tap(tester, button('Register Asset'));
        expect(rpc.registered.single.$2?.initialSupply, 900);
        expect(find.text('Asset Created!'), findsOneWidget);
      });
    });
  });

  group('swap', () {
    testWidgets('shows the terms, and swaps', (tester) async {
      await run(tester, const BitAssetsTabPage(), () async {
        await action(tester, 'Swap');
        expect(tester.widget<ModernButton>(button('Swap')).onPressed, isNull);
        await tap(tester, find.byKey(const ValueKey('modern_panel_close')));

        await openSwap(tester);
        expect(find.text('~50'), findsOneWidget);
        expect(find.text('1 sat = 0.000500 gold'), findsOneWidget);
        expect(find.text('~50 gold'), findsOneWidget);
        await tap(tester, button('Swap'));
        expect(rpc.swaps, [('btc', _gold.hash, 100000)]);
        expect(notice(), 'Received 200000 gold');
      });
    });

    testWidgets('shows the error of a swap and of a pair with no pool', (tester) async {
      rpc.swapError = 'no funds';
      await run(tester, const BitAssetsTabPage(), () async {
        await openSwap(tester);
        await tap(tester, button('Swap'));
        expect(find.textContaining('No funds'), findsOneWidget);
      });
    });

    testWidgets('the panel stays open while a swap runs, and shows its error', (tester) async {
      rpc
        ..swapError = 'no funds'
        ..pendingSwap = Completer();
      await run(tester, const BitAssetsTabPage(), () async {
        await openSwap(tester);
        await tester.tap(button('Swap'));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('modern_panel_close')), warnIfMissed: false);
        await tester.pump();
        rpc.pendingSwap!.complete();
        await tester.pumpAndSettle();
        expect(find.textContaining('No funds'), findsOneWidget);
      });
    });

    testWidgets('a pair with no pool shows that over the error of the last swap', (tester) async {
      rpc.swapError = 'no funds';
      await run(tester, const BitAssetsTabPage(), () async {
        await openSwap(tester);
        await tap(tester, button('Swap'));
        expect(find.textContaining('No funds'), findsOneWidget);
        rpc.pool = false;
        await tap(tester, find.textContaining('You Receive'));
        await tap(tester, find.descendant(of: find.byType(SailMenuItem), matching: find.text('gold')));
        expect(find.text('No liquidity pool exists for this pair'), findsOneWidget);
      });
    });

    testWidgets('shows that a pair has no pool', (tester) async {
      rpc.pool = false;
      await run(tester, const BitAssetsTabPage(), () async {
        await openSwap(tester);
        expect(find.text('No liquidity pool exists for this pair'), findsOneWidget);
      });
    });
  });

  group('auctions', () {
    final native = activeTicker.symbol;

    testWidgets('bids, checks the amount and shows the error', (tester) async {
      await run(tester, const AuctionBrowserTabPage(), () async {
        await row(tester, 'gold for $native');
        await tap(tester, button('Place Bid'));
        expect(find.text('Please enter a valid bid amount'), findsOneWidget);
        expect(rpc.bids, isEmpty);

        await tester.enterText(find.descendant(of: find.byType(ModernField), matching: find.byType(EditableText)), '7');
        rpc.bidError = 'too low';
        await tap(tester, button('Place Bid'));
        expect(find.textContaining('Too low'), findsOneWidget);

        rpc.bidError = null;
        await tap(tester, button('Place Bid'));
        expect(rpc.bids, [('a' * 64, 7)]);
        expect(notice(), 'Received 25 gold');
        expect(find.byType(ModernFormError), findsNothing);
      });
    });

    testWidgets('a bid for the coin of the chain succeeds, with the id that the node writes', (tester) async {
      rpc.moreAuctions = [_auction('e', _gold, baseId: '00', quoteId: '01${_vault.hash}')];
      await run(tester, const AuctionBrowserTabPage(), () async {
        expect(find.text('vault gold now'), findsOneWidget);
        await row(tester, '$native for vault gold');
        await tester.enterText(find.descendant(of: find.byType(ModernField), matching: find.byType(EditableText)), '7');
        await tap(tester, button('Place Bid'));
        expect(rpc.bids, [('e' * 64, 7)]);
        expect(notice(), 'Received 25 $native');
        expect(find.byType(ModernFormError), findsNothing);

        await row(tester, 'Price Alert');
        await tester.enterText(
          find.descendant(of: find.byType(ModernField), matching: find.byType(EditableText)).last,
          '500',
        );
        await tap(tester, button('Set Alert'));
        expect(notice(), endsWith('500 vault gold'));
      });
    });

    testWidgets('a favorite of an auction is a favorite of the asset', (tester) async {
      rpc.moreAuctions = [_auction('e', _gold, baseId: '01${_vault.hash}')];
      await run(tester, const AuctionBrowserTabPage(), () async {
        await row(tester, 'vault gold for $native');
        await row(tester, 'Add to Favorites');
        expect(GetIt.I.get<FavoritesProvider>().isFavorite(_vault.hash), isTrue);
        expect(find.text('Remove from Favorites'), findsOneWidget);
      });
    });

    testWidgets('a bid that runs locks the button', (tester) async {
      rpc.pendingBid = Completer();
      await run(tester, const AuctionBrowserTabPage(), () async {
        await row(tester, 'gold for $native');
        await tester.enterText(find.descendant(of: find.byType(ModernField), matching: find.byType(EditableText)), '7');
        await tester.tap(button('Place Bid'));
        await tester.pump();
        await tester.tap(find.byType(ModernButton), warnIfMissed: false);
        await tester.pump();
        expect(rpc.bids, hasLength(1));
        rpc.pendingBid!.complete(25);
        await tester.pumpAndSettle();
      });
    });

    testWidgets('only an active auction takes a bid and a price alert', (tester) async {
      await run(tester, const AuctionBrowserTabPage(), () async {
        for (final title in ['silver for $native', 'coffee for $native']) {
          await row(tester, title);
          expect(button('Place Bid'), findsNothing);
          expect(find.text('Price Alert'), findsNothing);
          await tap(tester, find.byKey(const ValueKey('modern_panel_close')));
        }
      });
    });

    testWidgets('sets and removes a price alert', (tester) async {
      await run(tester, const AuctionBrowserTabPage(), () async {
        await row(tester, 'gold for $native');
        await row(tester, 'Price Alert');
        await tap(tester, button('Set Alert'));
        expect(find.text('Please enter a valid target price'), findsOneWidget);
        await tester.enterText(
          find.descendant(of: find.byType(ModernField), matching: find.byType(EditableText)).last,
          '150000',
        );
        await tap(tester, find.byKey(const ValueKey('pill_Rises Above')));
        await tap(tester, button('Set Alert'));
        final alert = GetIt.I.get<PriceAlertProvider>().getAlertsForAuction('a' * 64).single;
        expect((alert.targetPrice, alert.alertWhenBelow), (150000, false));
        expect(find.text('Rises above 150 000 ${activeTicker.subunit}'), findsOneWidget);

        await row(tester, 'Price Alert');
        await tap(tester, button('Remove Alert'));
        expect(GetIt.I.get<PriceAlertProvider>().getAlertsForAuction('a' * 64), isEmpty);
        expect(find.text('Not set'), findsOneWidget);
      });
    });

    testWidgets('filters and sorts', (tester) async {
      await run(tester, const AuctionBrowserTabPage(), () async {
        expect(find.byType(ModernRow), findsNWidgets(3));
        expect(find.text('Current Block: 100'), findsOneWidget);
        await tap(tester, find.byKey(const ValueKey('pill_Ended 1')));
        expect(find.byType(ModernRow), findsOneWidget);
        await tap(tester, find.byKey(const ValueKey('tool_filter')));
        await tap(tester, find.text('Lowest Price'));
        expect(GetIt.I.get<AssetAnalyticsProvider>().auctionSort, AuctionSort.priceAsc);
        await tap(tester, find.byWidgetPredicate((w) => w is ModernRoundButton && w.tooltip == 'Create Auction'));
        expect(navigator.tabs, ['DutchAuctionTabRoute']);
      });
    });

    testWidgets('shows the error of the current block', (tester) async {
      rpc.heightError = 'offline';
      await run(tester, const AuctionBrowserTabPage(), () async {
        expect(find.textContaining('Could not read the current block'), findsOneWidget);
      });
    });

    testWidgets('creates an auction', (tester) async {
      await run(tester, const DutchAuctionTabPage(), () async {
        await action(tester, 'Create Auction');
        await tap(tester, button('Create Auction'));
        expect(find.text('All fields are required and must be valid numbers'), findsOneWidget);
        expect(rpc.created, isEmpty);

        Future<void> select(String label, String option) async {
          await tap(
            tester,
            find.descendant(
              of: find.byWidgetPredicate((w) => w is ModernSelect<String> && w.label == label),
              matching: find.byType(SailTappable),
            ),
          );
          await tap(tester, find.descendant(of: find.byType(SailMenuItem), matching: find.text(option)));
        }

        await select('Base Asset', 'gold');
        await select('Quote Asset', 'Other Asset ID');
        await tester.enterText(
          find.descendant(
            of: find.byWidgetPredicate((w) => w is ModernField && w.hint == 'Quote Asset ID'),
            matching: find.byType(EditableText),
          ),
          'typed',
        );
        await tester.pumpAndSettle();
        await enter(tester, 'Amount to Auction (gold)', '500');
        await enter(tester, 'Start Block', '110');
        await enter(tester, 'Duration (Blocks)', '50');
        await enter(tester, 'Initial Price (typed)', '900');
        rpc.createError = 'no funds';
        await enter(tester, 'Final Price (typed)', '100');
        await tap(tester, button('Create Auction'));
        expect(find.textContaining('No funds'), findsOneWidget);

        rpc.createError = null;
        await tap(tester, button('Create Auction'));
        final params = rpc.created.single;
        expect(
          [params.baseAsset, params.quoteAsset, params.baseAmount, params.startBlock, params.duration],
          [_gold.hash, 'typed', 500, 110, 50],
        );
        expect([params.initialPrice, params.finalPrice], [900, 100]);
        expect(notice(), contains('Dutch auction created successfully'));
      });
    });
  });

  testWidgets('Explorer filters the favorites, and links to the registration', (tester) async {
    await run(tester, const AssetExplorerTabPage(), () async {
      expect(find.byType(ModernRow), findsNWidgets(4));
      await GetIt.I.get<FavoritesProvider>().toggleFavorite(_silver.hash);
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('pill_Favorites 1')));
      expect(find.widgetWithText(ModernRow, 'silver'), findsOneWidget);
      expect(find.byType(ModernRow), findsOneWidget);
      await tap(tester, find.byWidgetPredicate((w) => w is ModernRoundButton && w.tooltip == 'Register Asset'));
      expect(navigator.tabs, ['BitAssetsTabRoute']);
    });
  });

  testWidgets('AMM shows the pools and the impermanent loss', (tester) async {
    await run(tester, const AmmTabPage(), () async {
      await enter(tester, 'Price Change Multiplier', '4');
      expect(find.text('20.00%'), findsOneWidget);
      await tap(tester, find.byType(ModernRow));
      expect(find.text('111 803'), findsOneWidget);
    });
  });

  testWidgets('a phone turns the swap of the AMM page', (tester) async {
    await run(
      tester,
      const AmmTabPage(),
      () async {
        Finder spend(String unit) =>
            find.descendant(of: find.byKey(const ValueKey('swap_spend')), matching: find.text(unit));
        await tap(tester, find.text('You Receive'));
        await tap(tester, find.descendant(of: find.byType(SailMenuItem), matching: find.text('gold')));
        expect(spend('gold'), findsNothing);
        await tap(tester, round('Swap Direction'));
        expect(spend('gold'), findsOneWidget);
      },
      size: const Size(390, 844),
      phone: true,
    );
  });

  testWidgets('Liquidity Pools closes the swap page of a phone', (tester) async {
    await run(
      tester,
      const BitAssetsTabPage(),
      () async {
        await action(tester, 'Swap');
        expect(find.byType(SwapPanel), findsOneWidget);
        await tap(tester, round('More actions'));
        await tap(tester, find.text('Liquidity Pools'));
        expect(find.byType(SwapPanel), findsNothing);
        expect(navigator.tabs, [AmmTabRoute.name]);
      },
      size: const Size(390, 844),
      phone: true,
    );
  });

  testWidgets('the total and the shares count only the pools with the native coin', (tester) async {
    rpc.assetPool = true;
    await run(tester, const AmmTabPage(), () async {
      await GetIt.I.get<SettingsProvider>().updateBitcoinUnit(BitcoinUnit.sats);
      await tester.pumpAndSettle();
      expect(find.text('100% of the largest pool'), findsOneWidget);
      expect(find.textContaining('% of the largest pool'), findsOneWidget);
      expect(find.text('100 000 000 gold'), findsOneWidget);
      expect(find.textContaining('10 000 000'), findsNWidgets(2));
    });
  });

  testWidgets('a new price read shows no error', (tester) async {
    await run(tester, const AmmTabPage(), () async {
      await tap(tester, find.byKey(const ValueKey('swap_receive')));
      await tap(tester, find.descendant(of: find.byType(SailMenuItem), matching: find.text('gold')));
      expect(find.byType(ModernFormError), findsNothing);
      rpc.pendingPrice = Completer();
      await tester.enterText(find.byKey(const ValueKey('swap_amount')), '7');
      await tester.pump();
      expect(find.byType(ModernFormError), findsNothing);
      rpc.pendingPrice!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(ModernFormError), findsNothing);
    });
  });

  testWidgets('the pools show the unit that the user selects', (tester) async {
    await run(tester, const AmmTabPage(), () async {
      expect(find.textContaining('10 000 000'), findsNothing);
      await GetIt.I.get<SettingsProvider>().updateBitcoinUnit(BitcoinUnit.sats);
      await tester.pumpAndSettle();
      expect(find.textContaining('10 000 000'), findsWidgets);
    });
  });

  group('pictures', () {
    for (final MapEntry(key: suffix, value: window) in modernWindows.entries) {
      for (final (name, page, open) in <(String, Widget, Future<void> Function(WidgetTester)?)>[
        ('assets', const BitAssetsTabPage(), null),
        ('assets_swap', const BitAssetsTabPage(), openSwap),
        ('assets_register', const BitAssetsTabPage(), (tester) => action(tester, 'Register')),
        ('assets_asset', const BitAssetsTabPage(), (tester) => row(tester, 'gold')),
        ('assets_create', const BitAssetsTabPage(), (tester) => action(tester, 'Auction')),
        ('auctions', const AuctionBrowserTabPage(), null),
        ('auctions_bid', const AuctionBrowserTabPage(), (tester) => row(tester, 'gold for ${activeTicker.symbol}')),
        ('dutch', const DutchAuctionTabPage(), null),
        ('explorer', const AssetExplorerTabPage(), null),
        ('amm', const AmmTabPage(), null),
        ('amm_pool', const AmmTabPage(), (tester) => tap(tester, find.byType(ModernRow))),
      ]) {
        testWidgets('${name}_$suffix', (tester) async {
          await run(tester, page, size: window.size, phone: window.phone, dark: window.dark, () async {
            await open?.call(tester);
            await modernShot('${name}_$suffix');
          });
        });
      }
    }
  });
}
