import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/drivechain_activity.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:bitwindow/widgets/modern_news.dart';
import 'package:bitwindow/widgets/modern_story.dart';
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
      final classic = style == SailThemeStyle.classic;
      await tester.pumpSailPage(
        SizedBox(width: 1400, height: 700, child: classic ? const FeeCoinNewsFull() : const CoinNewsSection()),
        style: style,
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    testWidgets('modern shows the newest stories with their topics, and no Drivechain Activity', (tester) async {
      await pumpNews(tester, SailThemeStyle.bitwindowV2);

      expect(find.byType(StoryCard), findsNWidgets(2));
      for (final text in ['Story from the US', 'Story from Japan', 'US Weekly', 'Japan Weekly']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
    });

    testWidgets('modern opens a story in a panel', (tester) async {
      await pumpNews(tester, SailThemeStyle.bitwindowV2);

      await tester.tap(find.text('Story from the US'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: find.byType(StoryPanel), matching: find.text('Story from the US')),
        findsOneWidget,
      );
    });

    testWidgets('modern hides a topic that the user deselects', (tester) async {
      await pumpNews(tester, SailThemeStyle.bitwindowV2);
      final model = getParentViewModel<FeeCoinNewsTopicsViewModel>(
        tester.element(find.byType(StoryCard).first),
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

    testWidgets('classic keeps the two topic cards and no Drivechain Activity', (tester) async {
      await pumpNews(tester, SailThemeStyle.classic);

      expect(find.byType(FeeCoinNewsLargeView), findsOneWidget);
      expect(find.byType(CoinNewsSection), findsNothing);
      expect(find.byType(FireplaceStats), findsNothing);
      expect(find.byType(DrivechainActivityCard), findsNothing);
    });
  });
}
