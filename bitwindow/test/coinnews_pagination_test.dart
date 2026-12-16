import 'dart:async';
import 'dart:io';

import 'package:bitwindow/env.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    Environment.isInTest = true;
    await GetIt.I.reset();
  });

  Future<ClientSettings> useFileStore(Directory dir) async {
    await GetIt.I.get<NewsProvider>().fetch();
    await GetIt.I.unregister<ClientSettings>();
    final settings = ClientSettings(store: FileStorage.fromDirectory(dir), log: Logger());
    GetIt.I.registerSingleton<ClientSettings>(settings);
    return settings;
  }

  Future<void> nextRead(ChangeNotifier model, {int count = 1}) {
    final read = Completer<void>();
    void onChange() {
      count--;
      if (count == 0) {
        model.removeListener(onChange);
        read.complete();
      }
    }

    model.addListener(onChange);
    return read.future.timeout(const Duration(seconds: 2));
  }

  test('the news columns save both topics to the file store', () async {
    await registerTestDependencies();
    final dir = await Directory.systemTemp.createTemp('coinnews-topics-');
    addTearDown(() => dir.delete(recursive: true));
    final settings = await useFileStore(dir);
    final model = CoinNewsLargeViewModel();
    addTearDown(model.dispose);
    await Future<void>.sync(() => model.setLeftTopic('c0ffee01'));
    await Future<void>.sync(() => model.setRightTopic('c0ffee02'));

    final config = (await settings.getValue(SelectedTopicsSetting())).value;
    expect(config.leftTopic, 'c0ffee01');
    expect(config.rightTopic, 'c0ffee02');
  });

  test('the news columns restore both topics from a new file store', () async {
    await registerTestDependencies();
    final dir = await Directory.systemTemp.createTemp('coinnews-topics-');
    addTearDown(() => dir.delete(recursive: true));
    final settings = await useFileStore(dir);
    await settings.setValue(
      SelectedTopicsSetting(
        newValue: TopicsConfigData(
          hiddenTopics: ['a1a1a1a1'],
          leftTopic: 'c0ffee01',
          rightTopic: 'c0ffee02',
        ),
      ),
    );
    await useFileStore(dir);
    final model = CoinNewsLargeViewModel();
    addTearDown(model.dispose);
    await nextRead(model);

    expect(model.leftTopic, 'c0ffee01');
    expect(model.rightTopic, 'c0ffee02');
  });

  test('hidden topics stay hidden after the model restarts, and a new topic shows', () async {
    await registerTestDependencies();
    final dir = await Directory.systemTemp.createTemp('coinnews-topics-');
    addTearDown(() => dir.delete(recursive: true));
    final settings = await useFileStore(dir);
    final provider = GetIt.I.get<NewsProvider>();
    await provider.fetch();
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'US Weekly')];
    await settings.setValue(SelectedTopicsSetting(newValue: TopicsConfigData(hiddenTopics: ['a1a1a1a1'])));
    Environment.isInTest = false;
    final model = CoinNewsViewModel();
    addTearDown(model.dispose);
    await nextRead(model, count: 2);
    expect(model.selectedTopicIds, isEmpty);

    provider.topics = [...provider.topics, Topic(topic: 'c0ffee01', name: 'New topic')];
    expect(model.selectedTopicIds, ['c0ffee01']);
  });

  test("the columns and the table keep each other's saved topics", () async {
    await registerTestDependencies();
    final dir = await Directory.systemTemp.createTemp('coinnews-topics-');
    addTearDown(() => dir.delete(recursive: true));
    final settings = await useFileStore(dir);
    final columns = CoinNewsLargeViewModel();
    addTearDown(columns.dispose);
    await nextRead(columns);
    final table = CoinNewsViewModel();
    addTearDown(table.dispose);

    await Future.wait([
      columns.setLeftTopic('c0ffee01'),
      columns.setRightTopic('c0ffee02'),
      table.toggleTopic('a2a2a2a2'),
    ]);

    final config = (await settings.getValue(SelectedTopicsSetting())).value;
    expect(config.leftTopic, 'c0ffee01');
    expect(config.rightTopic, 'c0ffee02');
    expect(config.hiddenTopics, ['a2a2a2a2']);
  });

  test('a first read selects all topics when no selection exists', () async {
    await registerTestDependencies();
    final dir = await Directory.systemTemp.createTemp('coinnews-topics-');
    addTearDown(() => dir.delete(recursive: true));
    await useFileStore(dir);
    GetIt.I.get<NewsProvider>().topics = [Topic(topic: 'a1a1a1a1', name: 'US Weekly')];
    Environment.isInTest = false;
    final model = CoinNewsViewModel();
    addTearDown(model.dispose);
    await nextRead(model, count: 2);

    expect(model.selectedTopicIds, ['a1a1a1a1']);
  });

  test('the default selection includes topics that arrive after settings load', () async {
    await registerTestDependencies();
    final dir = await Directory.systemTemp.createTemp('coinnews-topics-');
    addTearDown(() => dir.delete(recursive: true));
    await useFileStore(dir);
    final provider = GetIt.I.get<NewsProvider>();
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'US Weekly')];
    provider.initialized = true;
    Environment.isInTest = false;
    final model = CoinNewsViewModel();
    addTearDown(model.dispose);
    await nextRead(model, count: 2);

    final topic = Topic(topic: 'c0ffee01', name: 'New topic');
    final story = CoinNews(topic: topic.topic, headline: 'First story');
    provider.topics = [...provider.topics, topic];
    provider.news = [story];

    expect(model.selectedTopicIds, ['a1a1a1a1', topic.topic]);
    expect(model.entries, [story]);
  });

  test('a search on a later page shows the matches on page one', () async {
    await registerTestDependencies();
    final provider = GetIt.I.get<NewsProvider>();
    await provider.fetch();
    provider.news = [
      for (var i = 0; i < 9; i++)
        CoinNews(
          topic: 'a1a1a1a1',
          headline: 'Story $i',
          createTime: Timestamp.fromDateTime(DateTime.utc(2026, 11, 1 + i)),
        ),
    ];
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'US Weekly')];
    provider.initialized = true;

    final model = CoinNewsViewModel();
    addTearDown(model.dispose);
    await model.setSelectedTopics(['a1a1a1a1']);
    model.pageSize = 3;
    model.setPage(3);
    expect(model.paginatedEntries, hasLength(3));

    model.searchController.text = 'Story 4';

    expect(model.currentPage, 1);
    expect(model.paginatedEntries.map((n) => n.headline), ['Story 4']);
  });

  Future<CoinNewsViewModel> tableOf(List<CoinNews> news) async {
    await registerTestDependencies();
    final provider = GetIt.I.get<NewsProvider>();
    await provider.fetch();
    provider.news = news;
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'US Weekly'), Topic(topic: 'a2a2a2a2', name: 'Japan Weekly')];
    provider.initialized = true;
    final model = CoinNewsViewModel();
    addTearDown(model.dispose);
    await model.setSelectedTopics(['a1a1a1a1', 'a2a2a2a2']);
    model.pageSize = 3;
    return model;
  }

  CoinNews story(int day, {String topic = 'a1a1a1a1'}) => CoinNews(
    topic: topic,
    headline: 'Story $day',
    createTime: Timestamp.fromDateTime(DateTime.utc(2026, 11, day)),
  );

  test('a topic change shows page one', () async {
    final model = await tableOf([for (var i = 1; i <= 9; i++) story(i, topic: i.isOdd ? 'a1a1a1a1' : 'a2a2a2a2')]);
    model.setPage(3);

    await model.setSelectedTopics(['a1a1a1a1']);

    expect(model.currentPage, 1);
    expect(model.paginatedEntries.map((n) => n.headline), ['Story 9', 'Story 7', 'Story 5']);
  });

  test('an empty search shows page one, not the page before the search', () async {
    final model = await tableOf([for (var i = 1; i <= 9; i++) story(i)]);
    model.setPage(3);
    model.searchController.text = 'Story 4';

    model.searchController.text = '';

    expect(model.currentPage, 1);
    expect(model.paginatedEntries.map((n) => n.headline), ['Story 9', 'Story 8', 'Story 7']);
  });

  test('a new story keeps the table on the page that the user sees', () async {
    final model = await tableOf([for (var i = 1; i <= 9; i++) story(i)]);
    model.setPage(3);
    final provider = GetIt.I.get<NewsProvider>();
    provider.news = [story(1), story(2), story(3)];
    provider.notifyListeners();
    expect(model.currentPage, 1);

    provider.news = [...provider.news, story(20)];
    provider.notifyListeners();

    expect(model.currentPage, 1);
    expect(model.paginatedEntries.first.headline, 'Story 20');
  });

  test('a page past the last page selects the last page', () async {
    final model = await tableOf([for (var i = 1; i <= 4; i++) story(i)]);

    model.setPage(5);
    GetIt.I.get<NewsProvider>().news = [for (var i = 1; i <= 9; i++) story(i)];
    GetIt.I.get<NewsProvider>().notifyListeners();

    expect(model.currentPage, 2);
  });

  test('the table starts at the saved page size default, so it does not change size after the load', () async {
    await registerTestDependencies();
    final model = CoinNewsViewModel();
    addTearDown(model.dispose);

    expect(model.pageSize, PageSizeSetting().value);
  });
}
