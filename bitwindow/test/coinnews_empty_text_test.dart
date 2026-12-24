import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:bitwindow/widgets/pagination.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => GetIt.I.reset());

  final topics = [
    Topic(topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true, retentionDays: 30),
    Topic(topic: 'b1b1b1b1', name: 'Two Days', confirmed: true, retentionDays: 2),
    Topic(topic: 'c1c1c1c1', name: 'One Day', confirmed: true, retentionDays: 1),
    Topic(topic: 'e1e1e1e1', name: 'Empty', confirmed: true, retentionDays: 7),
  ];

  CoinNews story(String topic, String headline, {bool outdated = false}) => CoinNews(
    topic: topic,
    headline: headline,
    createTime: Timestamp.fromDateTime(DateTime.utc(2026, 12, 1)),
    outdated: outdated,
  );

  final news = [
    story('a1a1a1a1', 'Current story'),
    story('b1b1b1b1', 'Old story', outdated: true),
    story('c1c1c1c1', 'Old one', outdated: true),
    story('c1c1c1c1', 'Old two', outdated: true),
  ];

  Future<NewsProvider> seed() async {
    await registerTestDependencies();
    final provider = GetIt.I.get<NewsProvider>();
    await provider.fetch();
    provider.topics = topics;
    provider.news = news;
    provider.initialized = true;
    return provider;
  }

  group('noStoriesText', () {
    test('a topic with only outdated stories gives the retention and the outdated count', () async {
      final provider = await seed();
      expect(provider.noStoriesText(['b1b1b1b1']), 'No stories in the last 2 days. 1 older story is outdated.');
      expect(provider.noStoriesText(['c1c1c1c1']), 'No stories in the last 1 day. 2 older stories are outdated.');
    });

    test('more topics with only outdated stories give the outdated count', () async {
      final provider = await seed();
      expect(provider.noStoriesText(['b1b1b1b1', 'c1c1c1c1']), 'No current stories. 3 older stories are outdated.');
    });

    test('a topic with no story says that it has no stories yet', () async {
      final provider = await seed();
      expect(provider.noStoriesText(['e1e1e1e1']), 'No stories yet.');
    });

    test('a search with no match and no selected topic give their own text', () async {
      final provider = await seed();
      expect(provider.noStoriesText(['a1a1a1a1'], search: 'nothing'), 'No stories match "nothing".');
      expect(provider.noStoriesText([]), 'Select a topic to show its stories.');
    });
  });

  test('the news table says why it shows no story', () async {
    await seed();
    final table = CoinNewsViewModel();
    addTearDown(table.dispose);

    await table.setSelectedTopics(['a1a1a1a1']);
    table.searchController.text = 'nothing';
    expect(table.entries, isEmpty);
    expect(table.emptyText, 'No stories match "nothing".');

    table.searchController.text = '';
    await table.setSelectedTopics(['b1b1b1b1']);
    expect(table.emptyText, 'No stories in the last 2 days. 1 older story is outdated.');
  });

  testWidgets('the overview card of a topic with only outdated stories says so', (tester) async {
    await loadBundledFonts();
    await tester.pumpSailPage(
      ViewModelBuilder<FeeCoinNewsLargeViewModel>.reactive(
        viewModelBuilder: () => FeeCoinNewsLargeViewModel(),
        builder: (context, model, child) => const SizedBox(width: 1400, child: FeeCoinNewsLargeView()),
      ),
    );
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [topics[1], topics[3]];
    provider.news = news;
    provider.initialized = true;
    provider.notifyListeners();
    await tester.pumpAndSettle();

    expect(find.text('No stories in the last 2 days. 1 older story is outdated.'), findsOneWidget);
    expect(find.text('No stories yet.'), findsOneWidget);
    expect(find.text('No news articles yet'), findsNothing);
  });

  testWidgets('Classic: the two Coin News cards are as far apart as two homepage widgets', (tester) async {
    await loadBundledFonts();
    await tester.pumpSailPage(
      ViewModelBuilder<FeeCoinNewsLargeViewModel>.reactive(
        viewModelBuilder: () => FeeCoinNewsLargeViewModel(),
        builder: (context, model, child) => const SizedBox(width: 1400, child: FeeCoinNewsLargeView()),
      ),
      style: SailThemeStyle.classic,
    );
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(FeeCoinNewsLargeView));
    final homepageGap = context.sailTheme.chrome.density.homepageGap;
    final cards = find.descendant(of: find.byType(FeeCoinNewsLargeView), matching: find.byType(SailCard));
    expect(cards, findsNWidgets(2));
    expect(tester.getTopLeft(cards.at(1)).dx - tester.getTopRight(cards.at(0)).dx, homepageGap);
  });

  testWidgets('the pagination marks the current page and keeps it on', (tester) async {
    await loadBundledFonts();
    final pages = <int>[];
    await tester.pumpSailPage(Pagination(currentPage: 2, totalPages: 3, onPageChanged: pages.add));
    await tester.pumpAndSettle();

    SailButton page(String label) => tester.widget<SailButton>(find.widgetWithText(SailButton, label));
    expect(page('2').variant, ButtonVariant.primary);
    expect(page('1').variant, ButtonVariant.outline);
    expect(page('2').onPressed, isNotNull);
  });
}
