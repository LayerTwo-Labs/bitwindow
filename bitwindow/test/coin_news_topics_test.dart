import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/widgets/soft_forks_widget.dart';
import 'package:bitwindow/widgets/coinnews_window.dart';
import 'package:bitwindow/widgets/drivechain_activity.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/chain_activity.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _FixedChain extends BlockchainProvider {
  @override
  Future<void> fetch() async {}
}

final _now = DateTime.now();

Timestamp _ago(int minutes) => Timestamp.fromDateTime(_now.subtract(Duration(minutes: minutes)));

Block _block(int height, int minutesAgo) => Block(
  height: height,
  hash: 'b$height'.padRight(64, '0'),
  blockTime: _ago(minutesAgo),
  txids: ['t1', 't2'],
);

RecentTransaction _tx(String id, int minutesAgo, {int block = 0}) => RecentTransaction(
  txid: id.padRight(64, '0'),
  time: _ago(minutesAgo),
  feeSats: Int64(250),
  confirmedInBlock: block,
);

final _topics = [
  Topic(id: Int64(1), topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true),
  Topic(id: Int64(2), topic: 'a2a2a2a2', name: 'Japan Weekly', confirmed: true),
];

CoinNews _story(String topic, String headline) =>
    CoinNews(topic: topic, headline: headline, feeSats: Int64(1000), createTime: _ago(1));

class _NodeMode extends ChangeNotifier implements NodeModeProvider {
  @override
  bool get isFull => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('chain activity', () {
    test('puts mempool transactions first, then each block above the transactions it confirms', () {
      final rows = chainActivity(
        [_block(11, 5), _block(10, 20)],
        [_tx('aa', 30), _tx('bb', 10, block: 10), _tx('cc', 6, block: 11)],
      );

      expect(rows.map((r) => r.id.substring(0, 4)), ['tx:a', 'bloc', 'tx:c', 'bloc', 'tx:b']);
      expect((rows[1] as BlockActivity).block.height, 11);
    });

    test('a parent block with a later header time stays under its child', () {
      final rows = chainActivity([_block(21, 9), _block(20, 1)], const []);

      expect([for (final r in rows) (r as BlockActivity).block.height], [21, 20]);
    });
  });

  group('saved topics', () {
    test('no saved list hides no topic', () {
      expect(decodeFeeTopics(''), isEmpty);
    });

    test('a saved list reads back', () {
      expect(decodeFeeTopics('["a1a1a1a1"]'), ['a1a1a1a1']);
    });

    test('a saved value that is not a list hides no topic', () {
      expect(decodeFeeTopics('{}'), isEmpty);
    });
  });

  group('full Coin News', () {
    setUp(() async {
      await GetIt.I.reset();
      GetIt.I.registerSingleton<BitwindowRPC>(MockAPI(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD));
      GetIt.I.registerLazySingleton<BlockchainProvider>(
        () => _FixedChain()
          ..blocks = [_block(100, 4)]
          ..recentTransactions = [_tx('dd', 2)],
      );
      await registerTestDependencies();
      if (!GetIt.I.isRegistered<NodeModeProvider>()) {
        GetIt.I.registerSingleton<NodeModeProvider>(_NodeMode());
      }
    });

    tearDown(() => GetIt.I.reset());

    Future<void> pumpNews(WidgetTester tester, SailThemeStyle style, {List<CoinNews>? stories}) async {
      await loadBundledFonts();
      final provider = GetIt.I.get<NewsProvider>();
      await tester.runAsync(provider.fetch);
      provider.topics = _topics;
      provider.news = stories ?? [_story('a1a1a1a1', 'Story from the US'), _story('a2a2a2a2', 'Story from Japan')];
      provider.initialized = true;
      await tester.pumpSailPage(
        const SizedBox(width: 1400, height: 700, child: FeeCoinNewsFull()),
        style: style,
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    testWidgets('modern shows each topic in one list, with a topic in each row, next to the chain activity', (
      tester,
    ) async {
      await pumpNews(tester, SailThemeStyle.bitwindowV2);

      expect(find.text('Story from the US'), findsOneWidget);
      expect(find.text('Story from Japan'), findsOneWidget);
      expect(find.textContaining('US Weekly'), findsOneWidget);
      expect(find.textContaining('Japan Weekly'), findsOneWidget);
      expect(find.widgetWithText(SailMultiSelectDropdown, '2 topics'), findsOneWidget);
      expect(find.text('Latest Chain Activity'), findsOneWidget);
      expect(find.text('Block 100'), findsOneWidget);
      expect(find.text('Mempool tx'), findsOneWidget);
    });

    testWidgets('modern shows a long headline across the card, not cut after a few letters', (tester) async {
      const headline = 'Neoxa Exchange lists ECX with a USDC pair and deep liquidity';
      await pumpNews(tester, SailThemeStyle.bitwindowV2, stories: [_story('a1a1a1a1', headline)]);

      final text = tester.widget<Text>(find.text(headline));
      final painter = TextPainter(
        text: TextSpan(text: text.data, style: text.style),
        textDirection: TextDirection.ltr,
      )..layout();
      expect(tester.getSize(find.text(headline)).width, greaterThanOrEqualTo(painter.width));
    });

    testWidgets('modern opens a story in a dialog on the page', (tester) async {
      await pumpNews(tester, SailThemeStyle.bitwindowV2);

      await tester.tap(find.text('Story from the US'));
      await tester.pumpAndSettle();

      final dialog = find.byKey(const Key('coin_news_dialog'));
      expect(dialog, findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.byType(CoinNewsStoryPage)), findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('Story from the US')), findsWidgets);
    });

    testWidgets('modern story dialog keeps the comment composer inside a short window', (tester) async {
      final story = CoinNews(
        topic: 'a1a1a1a1',
        headline: 'Story from the US',
        content: 'Line one.\nLine two.\nLine three.',
        feeSats: Int64(1000),
        itemId: 'aa',
        txid: 'dd',
        maxCommentChars: 40,
        createTime: _ago(1),
      );
      await pumpNews(tester, SailThemeStyle.bitwindowV2, stories: [story]);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final size in const [Size(1024, 668), Size(1024, 528)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Story from the US'));
        await tester.pumpAndSettle();

        final composer = tester.getRect(find.byKey(const Key('coin_news_composer')));
        final comment = tester.getRect(find.widgetWithText(SailButton, 'Comment'));
        expect(composer.bottom, lessThanOrEqualTo(size.height), reason: '$size');
        expect(comment.bottom, lessThanOrEqualTo(size.height), reason: '$size');

        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('coin_news_dialog')), findsNothing);
      }
    });

    testWidgets('modern story dialog keeps its height in a tall window', (tester) async {
      await pumpNews(tester, SailThemeStyle.bitwindowV2);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Story from the US'));
      await tester.pumpAndSettle();

      expect(tester.getSize(find.byType(CoinNewsWindow)).height, 640);
    });

    testWidgets('modern hides a topic that the user deselects', (tester) async {
      await pumpNews(tester, SailThemeStyle.bitwindowV2);
      final model = getParentViewModel<FeeCoinNewsTopicsViewModel>(
        tester.element(find.byType(FeeCoinNewsTopicsView)),
        listen: false,
      );

      await tester.runAsync(() => model.toggleTopic('a2a2a2a2'));
      await tester.pumpAndSettle();

      expect(find.text('Story from the US'), findsOneWidget);
      expect(find.text('Story from Japan'), findsNothing);
      expect(model.broadcastTopic, 'a1a1a1a1');
    });

    for (final (style, covered) in [
      (SailThemeStyle.bitwindowV2, ['latest_transactions', 'latest_blocks', 'drivechain_activity', 'soft_forks']),
      (SailThemeStyle.classic, <String>[]),
    ]) {
      testWidgets('the full Coin News in ${style.name} leaves out $covered', (tester) async {
        late BuildContext context;
        await tester.pumpSailPage(
          Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
          style: style,
        );

        expect(coinNewsCovers(context, WidgetSize.full), covered);
        expect(coinNewsCovers(context, WidgetSize.half), isEmpty);
      });
    }

    testWidgets(
      'modern puts Drivechain Activity next to the news, and Latest Chain Activity next to Soft forks below',
      (
        tester,
      ) async {
        await pumpNews(tester, SailThemeStyle.bitwindowV2);

        final news = tester.getRect(find.byKey(const Key('coin_news_topics')));
        final drivechain = tester.getRect(find.byType(DrivechainActivityCard));
        final chain = tester.getRect(find.byType(ChainActivityCard));
        final softForks = tester.getRect(find.byType(SoftForksWidget));
        expect(find.byType(FireplaceStats), findsNothing);
        expect(drivechain.left, greaterThan(news.right));
        expect(chain.top, greaterThan(drivechain.bottom));
        expect(softForks.top, chain.top);
        expect(softForks.left, greaterThan(chain.right));
        expect(softForks.width, closeTo(chain.width, 1));
      },
    );

    testWidgets('classic keeps the two topic cards and no chain activity', (tester) async {
      await pumpNews(tester, SailThemeStyle.classic);

      expect(find.byType(FeeCoinNewsLargeView), findsOneWidget);
      expect(find.byType(FeeCoinNewsTopicsView), findsNothing);
      expect(find.text('Latest Chain Activity'), findsNothing);
      expect(find.byType(FireplaceStats), findsNothing);
      expect(find.byType(DrivechainActivityCard), findsNothing);
    });
  });
}
