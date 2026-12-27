import 'dart:async';

import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/sidechains/bmm_tab.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/bmm/v1/bmm.pb.dart' as bmmpb;

import 'modern_harness.dart';

class _Update extends ChangeNotifier implements UpdateProvider {
  final calls = <String>[];

  @override
  String? latestVersion = '1.4.0';

  @override
  void dismissUpdate() => calls.add('dismiss');

  @override
  Future<void> performUpdate() async => calls.add('update');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Homepage extends HomepageProvider {
  _Homepage() : super(HomepageConfiguration(widgets: const []));

  HomepageConfiguration _saved = HomepageConfiguration(widgets: const [HomepageWidgetConfig(widgetId: 'quotes')]);

  @override
  final Map<String, HomepageWidgetInfo> catalog = {
    for (final (id, group, subtitle, sizes) in [
      ('quotes', 'News', null, [WidgetSize.full]),
      ('news', 'News', null, [WidgetSize.half, WidgetSize.full]),
      ('graffiti', 'Chain', 'Browse blockchain graffiti and OP_RETURN data', [WidgetSize.full]),
      ('covered', 'Chain', null, [WidgetSize.full]),
    ])
      id: HomepageWidgetInfo(
        id: id,
        name: 'Widget $id',
        sizes: sizes,
        group: group,
        subtitle: subtitle,
        builder: (size) => SailCard(
          title: 'Preview $id',
          child: SizedBox(height: 200, child: SailText.primary13(size.name)),
        ),
      ),
  };

  @override
  Future<HomepageConfiguration> read() async => _saved;

  @override
  Future<void> write(HomepageConfiguration configuration) async => _saved = configuration;
}

class _Chain implements SidechainRPC {
  @override
  Sidechain get chain => Thunder();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Bmm extends ChangeNotifier implements BMMProvider {
  @override
  final SidechainRPC sidechainRPC = _Chain();

  @override
  double maxBidAmount = 0.0002;

  @override
  int get suggestedBidSats => 188;

  @override
  bmmpb.Bid? get liveBid => null;

  @override
  List<bmmpb.Round> get history => const [];

  @override
  bmmpb.Round? get current => bmmpb.Round(prevMainHash: 'cur', blockWorthSats: Int64(12400));

  @override
  final List<bmmpb.Bid> currentBids = [
    bmmpb.Bid(bidSats: Int64(8000), isOurs: true, criticalHash: '3f' * 32, prevMainHash: '0a' * 32, txid: '7c' * 32),
    bmmpb.Bid(bidSats: Int64(6500), criticalHash: '91' * 32, prevMainHash: '0a' * 32, txid: '2d' * 32),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(loadModernFonts);

  late BuildContext page;

  Future<void> pumpPage(WidgetTester tester, String window) async {
    final (:size, :phone, :dark) = modernWindows[window]!;
    await pumpModern(
      tester,
      ModernColumns(
        child: Builder(
          builder: (context) {
            page = context;
            return const SizedBox.expand();
          },
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder close() => find.byKey(const ValueKey('modern_panel_close'));

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<BitcoinConfProvider>(FakeEcashConf());
  });
  tearDown(GetIt.I.reset);

  for (final window in modernWindows.keys) {
    testWidgets('the update question updates, hides the alert, or leaves it, $window', (tester) async {
      await pumpPage(tester, window);
      final update = _Update();
      Future<void> open() async {
        showUpdateDialog(page, update);
        await tester.pumpAndSettle();
      }

      await open();
      await modernShot('dialogs_update_$window');
      expect(find.byType(Dialog), findsNothing);
      await tap(tester, close());
      expect(update.calls, isEmpty);
      await open();
      await tap(tester, find.text('Hide Alert'));
      await open();
      await tap(tester, find.text('Update'));
      expect(update.calls, ['dismiss', 'update']);
      expect(find.byType(ModernPanel), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the widget library adds a widget in a size, $window', (tester) async {
      await pumpPage(tester, window);
      final provider = _Homepage();
      await provider.loaded;
      provider.startEdit();
      unawaited(showWidgetLibrary(page, provider, hidden: {'covered'}));
      await tester.pumpAndSettle();
      await modernShot('dialogs_library_$window');
      expect(find.text('Widget covered'), findsNothing);
      await tap(tester, find.text('Widget quotes'));
      expect(find.byKey(const Key('WidgetSizeDialog')), findsNothing, reason: 'it is there, in its only size');

      await tap(tester, find.text('Widget news'));
      expect(find.text('half'), findsOneWidget);
      await tap(tester, find.byKey(ValueKey('pill_${WidgetSize.full.label}')));
      expect(find.text('full'), findsOneWidget);
      await modernShot('dialogs_library_size_$window');
      expect(find.byType(Dialog), findsNothing);
      await tap(tester, find.text('Add'));
      expect(provider.widgets.map((w) => (w.widgetId, w.size)), [('quotes', null), ('news', WidgetSize.full)]);
      expect(find.byType(ModernPanel), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the command palette runs a command from the keyboard, $window', (tester) async {
      await pumpPage(tester, window);
      final ran = <String>[];
      unawaited(
        SailCommandPalette.show(
          page,
          (context) => SailCommandPalette(
            commands: [
              for (final label in ['Documentation', 'Report Issue', 'Open settings'])
                SailCommandPaletteItem(label: label, category: 'Help', onSelected: () => ran.add(label)),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await modernShot('dialogs_palette_$window');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(ran, ['Report Issue']);
      expect(find.byType(ModernPanel), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the bids on the next block open one by one, $window', (tester) async {
      GetIt.I.registerSingleton<SyncProvider>(SyncProvider(startTimer: false));
      GetIt.I.registerSingleton<WalletReaderProvider>(_Wallets());
      await pumpPage(tester, window);
      unawaited(showNextBlockBids(page, _Bmm()));
      await tester.pumpAndSettle();
      await modernShot('dialogs_bids_$window');
      expect(find.text('Leading'), findsOneWidget);
      await tap(tester, find.textContaining('500 szats'));
      expect(find.text('Previous Mainchain Block'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('modern_panel_back')));
      expect(find.text('Leading'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an article, the help and a result show in a panel, $window', (tester) async {
      GetIt.I.registerSingleton<SidechainRPC>(_Chain());
      await pumpPage(tester, window);
      showArticleDetails(
        page,
        Article(title: 'What is a sidechain', markdown: 'A *chain* beside the main chain.', filename: ''),
        'Beginner',
      );
      await tester.pumpAndSettle();
      await modernShot('dialogs_article_$window');
      expect(find.text('What is a sidechain'), findsOneWidget);
      await tap(tester, close());

      unawaited(
        successDialog(
          context: page,
          action: 'Send on Sidechain',
          title: 'You sent 1 ECX',
          subtitle: 'TXID: ${'ab' * 32}',
        ),
      );
      await tester.pumpAndSettle();
      await modernShot('dialogs_success_$window');
      expect(find.textContaining('TXID: abab'), findsOneWidget);
      await tap(tester, close());

      unawaited(
        errorDialog(context: page, action: 'Send', title: 'Could not execute withdrawal', subtitle: 'No coins'),
      );
      await tester.pumpAndSettle();
      expect(find.text('No coins'), findsOneWidget);
      await tap(tester, close());
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

class _Wallets extends ChangeNotifier implements WalletReaderProvider {
  @override
  List<WalletData> fundingWallets() => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
