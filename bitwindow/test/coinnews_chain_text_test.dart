import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:bitwindow/widgets/news_topics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

const _longId = 'e1e1e1e1';
final _longName = 'Long topic name ' * 30;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late NewsProvider provider;

  setUp(() async {
    await registerTestDependencies();
    await loadBundledFonts();
    provider = GetIt.I<NewsProvider>();
    await provider.fetch();
    provider.topics = [Topic(topic: _longId, name: _longName, confirmed: true)];
    provider.chainTopics = provider.topics;
  });

  tearDown(() {
    SailStyleValues.phoneLayoutOverride = null;
    return GetIt.I.reset();
  });

  for (final phone in [false, true]) {
    testWidgets('a headline with an emoji at the cut shows the emoji, phone=$phone', (tester) async {
      SailStyleValues.phoneLayoutOverride = phone;
      await tester.pumpSailPage(
        FeeCoinNewsTable(
          entries: [CoinNews(headline: '${'a' * 63}🚀 rocket', topic: _longId)],
          loading: false,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('${'a' * 63}🚀...'), findsOneWidget);
    });
  }

  testWidgets('a long topic name stays in the fee cards', (tester) async {
    await tester.pumpSailPage(
      ViewModelBuilder<FeeCoinNewsLargeViewModel>.reactive(
        viewModelBuilder: FeeCoinNewsLargeViewModel.new,
        builder: (context, model, child) => const FeeCoinNewsLargeView(),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Broadcast News').hitTestable(), findsOneWidget);
  });

  testWidgets('a long topic name stays in the large cards', (tester) async {
    await tester.pumpSailPage(
      ViewModelBuilder<CoinNewsLargeViewModel>.reactive(
        viewModelBuilder: CoinNewsLargeViewModel.new,
        builder: (context, model, child) => const CoinNewsLargeView(),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long topic name stays in the fee list', (tester) async {
    await tester.pumpSailPage(
      ViewModelBuilder<FeeCoinNewsViewModel>.reactive(
        viewModelBuilder: FeeCoinNewsViewModel.new,
        builder: (context, model, child) => const FeeCoinNewsView(),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the open topic list stays in the window', (tester) async {
    provider.topics = [...provider.topics, Topic(topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true)];
    await tester.pumpSailPage(
      SizedBox(
        width: 300,
        child: TopicDropdown(topics: provider.topics, topic: 'a1a1a1a1', onChanged: (_) async {}),
      ),
    );
    await tester.tap(find.text('US Weekly'));
    await tester.pumpAndSettle();

    expect(tester.getSize(find.text(_longName).last).width, lessThanOrEqualTo(320));
    await tester.tap(find.text(_longName).last);
  });

  testWidgets('a short topic keeps the width of its name', (tester) async {
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true)];
    await tester.pumpSailPage(
      SizedBox(
        width: 500,
        child: TopicDropdown(topics: provider.topics, topic: 'a1a1a1a1', onChanged: (_) async {}),
      ),
    );
    expect(tester.getSize(find.byType(SailDropdownButton<String>)).width, lessThan(150));
  });

  testWidgets('the row menu of a topic with a long name stays in the table', (tester) async {
    await tester.pumpSailPage(const SizedBox(width: 668, child: ManageNewsSubscriptionsView()));
    await tester.pumpAndSettle();

    expect(find.text('Identifier').hitTestable(), findsOneWidget);
    expect(find.text(_longId).hitTestable(), findsOneWidget);
    final menu = find.descendant(of: find.byType(SailTable), matching: find.byType(SailRowMenuButton));
    expect(menu.hitTestable(), findsOneWidget);
  });

  testWidgets('a picture in a story shows as a link and loads nothing', (tester) async {
    await tester.pumpSailPage(
      CoinNewsArticlePanel(
        news: CoinNews(
          headline: 'Story',
          content:
              'Above\n\n![A chart](https://example.org/a.png)\n\n![](https://example.org/b.png)\n\n![Local](file:///a)',
          topic: _longId,
        ),
        onClose: () async {},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNothing);
    expect(find.text('A chart'), findsOneWidget);
    expect(find.text('https://example.org/b.png'), findsOneWidget);
    expect(find.text('Local'), findsOneWidget);
  });

  test('a line reads the long name of a topic on the chain', () {
    final line = TopicLine.parse('7{$_longId}$_longName');
    expect(line.name, _longName.trim());
    expect(line.creationError, contains('Name must be 20 characters or less'));
  });
}
