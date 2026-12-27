import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/coinnews_window.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

const firstId = '0008c2a1';
const secondId = '0008c2a2';
const firstLabel = '$firstId · QA Shared Label (pending)';
const secondLabel = '$secondId · QA Shared Label (pending)';
const copyId = 'd1d1d1d1';

CoinNews _story(String topic, String headline) => CoinNews(
  topic: topic,
  headline: headline,
  content: 'Body',
  feeSats: Int64(3000),
  itemId: '${topic}0000000000000000',
  txid: topic.padRight(64, '0'),
  createTime: Timestamp.fromDateTime(DateTime.utc(2026, 12, 7)),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await registerTestDependencies();
    final provider = GetIt.I<NewsProvider>();
    await provider.fetch();
    provider.topics = [
      Topic(topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true),
      Topic(topic: 'a2a2a2a2', name: 'Japan Weekly', confirmed: true),
      Topic(topic: firstId, name: 'QA Shared Label'),
      Topic(topic: secondId, name: 'QA Shared Label'),
    ];
  });

  tearDown(() => GetIt.I.reset());

  testWidgets('the Coin News card shows the identifier of the selected topic', (tester) async {
    await loadBundledFonts();
    final model = FeeCoinNewsLargeViewModel();
    await tester.pumpClassicPage(
      ViewModelBuilder<FeeCoinNewsLargeViewModel>.reactive(
        viewModelBuilder: () => model,
        builder: (context, model, child) => const FeeCoinNewsLargeView(),
      ),
    );
    await tester.tap(find.text('US Weekly'));
    await tester.pumpAndSettle();

    expect(find.text(firstLabel), findsOneWidget);
    expect(find.text(secondLabel), findsOneWidget);
    await tester.tap(find.text(secondLabel));
    await tester.pumpAndSettle();

    expect(model.leftTopic, secondId);
    expect(find.text(secondLabel), findsOneWidget);
    expect(find.text('Japan Weekly'), findsOneWidget);
  });

  testWidgets('the topic filter lets the user clear one of two topics with the same name', (tester) async {
    await loadBundledFonts();
    final model = CoinNewsViewModel();
    await model.setSelectedTopics([firstId, secondId]);
    await tester.pumpClassicPage(
      ViewModelBuilder<CoinNewsViewModel>.reactive(
        viewModelBuilder: () => model,
        builder: (context, model, child) => const CoinNewsView(),
      ),
    );
    await tester.tap(find.text('2 topics'));
    await tester.pumpAndSettle();

    expect(find.text(firstLabel), findsOneWidget);
    expect(find.text(secondLabel), findsOneWidget);
    expect(find.text('US Weekly'), findsOneWidget);
    await tester.tap(find.text(firstLabel));
    await tester.pumpAndSettle();

    expect(model.selectedTopicIds, [secondId]);
    expect(find.text('1 topic'), findsOneWidget);
  });

  testWidgets('the half card has room for the search in Modern', (tester) async {
    await loadBundledFonts();
    final model = CoinNewsViewModel();
    await model.setSelectedTopics([firstId, secondId]);
    await tester.pumpSailPage(
      style: SailThemeStyle.bitwindowV2,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 340,
          child: ViewModelBuilder<CoinNewsViewModel>.reactive(
            viewModelBuilder: () => model,
            builder: (context, model, child) => const CoinNewsView(),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final search = find.byWidgetPredicate((w) => w is SailTextField && w.hintText == 'Search coin news...');
    expect(tester.getSize(search).width, greaterThan(200));
  });

  testWidgets('the topics and Broadcast fit a card of 210 px in Modern', (tester) async {
    await loadBundledFonts();
    final model = CoinNewsViewModel();
    await model.setSelectedTopics([firstId, secondId]);
    await tester.pumpSailPage(
      style: SailThemeStyle.bitwindowV2,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 210,
          child: ViewModelBuilder<CoinNewsViewModel>.reactive(
            viewModelBuilder: () => model,
            builder: (context, model, child) => const CoinNewsView(),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Broadcast'), findsOneWidget);
  });

  group('a topic with the name of another topic', () {
    setUp(() {
      final provider = GetIt.I<NewsProvider>();
      provider.topics = [
        Topic(topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true, retentionDays: 7),
        Topic(topic: 'a2a2a2a2', name: 'Japan Weekly', confirmed: true, retentionDays: 7),
        Topic(topic: copyId, name: 'US Weekly', confirmed: true, retentionDays: 7),
      ];
      provider.news = [_story('a1a1a1a1', 'First story'), _story(copyId, 'Copy story')];
    });

    test('the label holds the identifier only for a repeated name', () {
      final provider = GetIt.I<NewsProvider>();

      expect(provider.topicLabelOf('a1a1a1a1'), 'a1a1a1a1 · US Weekly');
      expect(provider.topicLabelOf(copyId), '$copyId · US Weekly');
      expect(provider.topicLabelOf('a2a2a2a2'), 'Japan Weekly');
      expect(provider.topicLabelOf('ffffffff'), isNull);
    });

    testWidgets('the window picker and title tell the two topics apart', (tester) async {
      await loadBundledFonts();
      await GetIt.I<ClientSettings>().setValue(FeeTopicSetting('coin_news_window_topic').withValue(copyId));
      await tester.pumpClassicPage(const SizedBox(width: 900, height: 660, child: CoinNewsWindow()));
      await tester.pumpAndSettle();

      expect(find.text('$copyId · US Weekly'), findsNWidgets(2));
      expect(find.text('Copy story'), findsOneWidget);
      expect(find.text('First story'), findsNothing);

      await tester.tap(find.byType(SailDropdownButton<String>));
      await tester.pumpAndSettle();
      expect(find.text('a1a1a1a1 · US Weekly'), findsOneWidget);
      expect(find.text('Japan Weekly'), findsOneWidget);
    });

    testWidgets('the window story names the identifier of its topic', (tester) async {
      await loadBundledFonts();
      await tester.pumpClassicPage(
        SizedBox(width: 900, height: 660, child: CoinNewsWindow(story: storyKey(_story(copyId, 'Copy story')))),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('$copyId · US Weekly · '), findsOneWidget);
    });

    testWidgets('the topic column of the news table tells the two topics apart', (tester) async {
      await loadBundledFonts();
      final provider = GetIt.I<NewsProvider>();
      await tester.pumpClassicPage(
        SizedBox(
          width: 900,
          height: 400,
          child: CoinNewsTable(emptyText: 'No stories yet.', entries: provider.news, onSort: (_) {}, loading: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('a1a1a1a1 · US Weekly'), findsOneWidget);
      expect(find.text('$copyId · US Weekly'), findsOneWidget);
    });
  });
}
