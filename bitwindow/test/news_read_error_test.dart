import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _MiscAPI extends MockMiscAPI {
  bool fail = true;
  bool failTopics = false;
  String indexerError = '';
  List<Topic>? topics;

  @override
  Future<ListCoinNewsResponse> listCoinNews() async {
    if (fail) {
      throw BitwindowException('could not list coin news: connection refused');
    }
    return ListCoinNewsResponse(
      coinNews: [CoinNews(topic: 'a1a1a1a1', headline: 'Story after the restart')],
      indexerError: indexerError,
    );
  }

  @override
  Future<List<Topic>> listTopics() async {
    if (failTopics) {
      throw BitwindowException('could not list topics: connection refused');
    }
    return topics ?? super.listTopics();
  }
}

class _API extends MockAPI {
  _API() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _MiscAPI fakeMisc = _MiscAPI();

  @override
  _MiscAPI get misc => fakeMisc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _API rpc;

  setUp(() async {
    await GetIt.I.reset();
    rpc = _API();
    GetIt.I.registerSingleton<BitwindowRPC>(rpc);
    await registerTestDependencies();
  });

  tearDown(() => GetIt.I.reset());

  test('a failed first read ends the loading state with the reason', () async {
    final provider = NewsProvider();
    addTearDown(provider.dispose);
    await provider.fetch();

    expect(provider.loading, isFalse);
    expect(provider.readError, contains('connection refused'));
  });

  test('a failed first read gives no empty text, and the next good read gives it', () async {
    rpc.misc.failTopics = true;
    final provider = NewsProvider();
    addTearDown(provider.dispose);
    await provider.fetch();

    expect(provider.noStoriesText([]), isEmpty);
    expect(provider.noStoriesText(['a1a1a1a1']), isEmpty);

    rpc.misc.failTopics = false;
    await provider.fetch();
    expect(provider.noStoriesText(['a1a1a1a1']), isEmpty);

    rpc.misc.fail = false;
    await provider.fetch();
    expect(provider.noStoriesText(['b1b1b1b1']), 'No stories yet.');
  });

  test('a failed indexer read keeps the local stories and gives the reason', () async {
    rpc.misc
      ..fail = false
      ..indexerError = 'read coin news indexer: connection refused';
    final provider = NewsProvider();
    addTearDown(provider.dispose);
    await provider.fetch();

    expect(provider.news.map((n) => n.headline), ['Story after the restart']);
    expect(
      provider.readError,
      'Could not read the news. Could not list coin news: read coin news indexer: connection refused',
    );

    rpc.misc.indexerError = '';
    await provider.fetch();
    expect(provider.readError, isNull);
  });

  test('the next good read clears the reason', () async {
    final provider = NewsProvider();
    addTearDown(provider.dispose);
    await provider.fetch();

    var notified = 0;
    provider.addListener(() => notified++);
    rpc.misc.fail = false;
    await provider.fetch();

    expect(provider.readError, isNull);
    expect(provider.news.map((n) => n.headline), ['Story after the restart']);
    expect(notified, greaterThan(0));

    notified = 0;
    rpc.misc.fail = true;
    await provider.fetch();
    rpc.misc.fail = false;
    await provider.fetch();
    expect(provider.readError, isNull);
    expect(notified, 2);
  });

  test('a stopped bitwindowd shows the reason at once, and a restart clears it', () async {
    rpc.misc.fail = false;
    rpc.connected = true;
    final provider = NewsProvider();
    addTearDown(provider.dispose);
    await provider.fetch();
    expect(provider.readError, isNull);

    rpc.misc.fail = true;
    rpc.connected = false;
    rpc.notifyListeners();
    await pumpEventQueue();
    expect(provider.readError, contains('connection refused'));
    expect(provider.news.map((n) => n.headline), ['Story after the restart']);

    rpc.misc.fail = false;
    rpc.connected = true;
    rpc.notifyListeners();
    await pumpEventQueue();
    expect(provider.readError, isNull);
  });

  test('the reason has no exception class name', () async {
    final provider = NewsProvider();
    addTearDown(provider.dispose);
    await provider.fetch();

    expect(provider.readError, 'Could not read the news. Could not list coin news: connection refused');
  });

  test('a failed topic read does not say that the news failed', () async {
    rpc.misc.fail = false;
    rpc.misc.failTopics = true;
    final provider = NewsProvider();
    addTearDown(provider.dispose);
    await provider.fetch();

    expect(provider.readError, 'Could not read the topics. Could not list topics: connection refused');
    expect(provider.news, hasLength(1));
  });

  testWidgets('the Coin News cards show the reason, not sample stories', (tester) async {
    await loadBundledFonts();
    await GetIt.I.unregister<NewsProvider>();
    final provider = NewsProvider();
    GetIt.I.registerSingleton<NewsProvider>(provider);
    await tester.runAsync(provider.fetch);

    await tester.pumpSailPage(
      SizedBox(
        width: 1400,
        child: ViewModelBuilder<FeeCoinNewsLargeViewModel>.reactive(
          viewModelBuilder: () => FeeCoinNewsLargeViewModel(),
          builder: (context, model, child) => const FeeCoinNewsLargeView(),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Could not read the news.'), findsNWidgets(2));
    expect(find.text('Bitcoin price hits new all-time high'), findsNothing);
  });

  testWidgets('the Coin News cards show only the reason when the first news and topic reads fail', (tester) async {
    await loadBundledFonts();
    rpc.misc.failTopics = true;
    await GetIt.I.unregister<NewsProvider>();
    final provider = NewsProvider();
    GetIt.I.registerSingleton<NewsProvider>(provider);
    await tester.runAsync(provider.fetch);

    await tester.pumpSailPage(
      SizedBox(
        width: 1400,
        child: ViewModelBuilder<FeeCoinNewsLargeViewModel>.reactive(
          viewModelBuilder: () => FeeCoinNewsLargeViewModel(),
          builder: (context, model, child) => const FeeCoinNewsLargeView(),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Could not read the news.'), findsNWidgets(2));
    expect(find.text('Select a topic to show its stories.'), findsNothing);
  });

  testWidgets('the Hacker Coin News card shows the reason, not Loading', (tester) async {
    await loadBundledFonts();
    await GetIt.I.unregister<NewsProvider>();
    final provider = NewsProvider();
    GetIt.I.registerSingleton<NewsProvider>(provider);
    await tester.runAsync(provider.fetch);

    await tester.pumpSailPage(
      SizedBox(
        width: 1400,
        child: ViewModelBuilder<CoinNewsLargeViewModel>.reactive(
          viewModelBuilder: () => CoinNewsLargeViewModel(),
          builder: (context, model, child) => const CoinNewsLargeView(),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Could not read the news.'), findsNWidgets(2));
    expect(find.text('Loading…'), findsNothing);
  });

  Future<void> pumpHackerCard(WidgetTester tester) async {
    await loadBundledFonts();
    await GetIt.I.unregister<NewsProvider>();
    final provider = NewsProvider();
    GetIt.I.registerSingleton<NewsProvider>(provider);
    await tester.runAsync(provider.fetch);

    await tester.pumpSailPage(
      SizedBox(
        width: 1400,
        child: ViewModelBuilder<CoinNewsLargeViewModel>.reactive(
          viewModelBuilder: () => CoinNewsLargeViewModel(),
          builder: (context, model, child) => const CoinNewsLargeView(),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the Hacker Coin News card shows no empty feed text when the first news read fails', (tester) async {
    rpc.misc.topics = [Topic(topic: 'b1b1b1b1', name: 'Empty topic', confirmed: true)];
    await pumpHackerCard(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Could not read the news.'), findsNWidgets(2));
    expect(find.text('Nothing here yet'), findsNothing);
    expect(find.text('Broadcast a story to start the feed.'), findsNothing);
  });

  testWidgets('the Hacker Coin News card shows no empty feed text when only the first topic read fails', (
    tester,
  ) async {
    rpc.misc
      ..fail = false
      ..failTopics = true;
    await pumpHackerCard(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Could not read the topics.'), findsNWidgets(2));
    expect(find.text('Nothing here yet'), findsNothing);
  });

  testWidgets('the Hacker Coin News card shows the empty feed text after a good read', (tester) async {
    rpc.misc
      ..fail = false
      ..topics = [Topic(topic: 'b1b1b1b1', name: 'Empty topic', confirmed: true)];
    await pumpHackerCard(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Nothing here yet'), findsNWidgets(2));
  });

  testWidgets('Broadcast News shows why it has no topics when the topic read fails', (tester) async {
    await loadBundledFonts();
    rpc.misc
      ..fail = false
      ..failTopics = true;
    await GetIt.I.unregister<NewsProvider>();
    final provider = NewsProvider();
    GetIt.I.registerSingleton<NewsProvider>(provider);
    await tester.runAsync(provider.fetch);

    await tester.pumpSailPage(const SizedBox(width: 700, height: 700, child: BroadcastNewsView()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      find.text('Could not read the topics. Could not list topics: connection refused'),
      findsOneWidget,
    );

    rpc.misc.failTopics = false;
    await tester.runAsync(provider.fetch);
    await tester.pump();
    expect(find.textContaining('Could not read the topics.'), findsNothing);
  });
}
