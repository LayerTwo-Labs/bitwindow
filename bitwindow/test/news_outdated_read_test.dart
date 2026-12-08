import 'package:bitwindow/providers/news_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _MiscAPI extends MockMiscAPI {
  List<Topic> topics = [];
  List<CoinNews> stories = [];
  bool outdated = false;
  int newsReads = 0;

  @override
  Future<ListCoinNewsResponse> listCoinNews() async {
    newsReads++;
    return ListCoinNewsResponse(
      coinNews: [for (final story in stories) story.deepCopy()..outdated = outdated],
    );
  }

  @override
  Future<List<Topic>> listTopics() async => topics;
}

class _API extends MockAPI {
  _API() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _MiscAPI fakeMisc = _MiscAPI();

  @override
  _MiscAPI get misc => fakeMisc;
}

CoinNews _story(String topic, DateTime time, {bool pending = false}) => CoinNews(
  topic: topic,
  headline: 'Story in $topic',
  createTime: Timestamp.fromDateTime(time),
  pending: pending,
  feeSats: Int64(3000),
);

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

  test('a story that passes its retention with no new block leaves the current news', () {
    fakeAsync((async) {
      rpc.misc
        ..topics = [Topic(topic: 'e5e5e5e5', name: 'QA Day', retentionDays: 1)]
        ..stories = [
          _story('e5e5e5e5', DateTime.now().subtract(const Duration(days: 1)).add(const Duration(minutes: 30))),
        ];
      final provider = NewsProvider();
      async.flushMicrotasks();
      expect(provider.currentNews, hasLength(1));
      expect(rpc.misc.newsReads, 1);

      rpc.misc.outdated = true;
      async.elapse(const Duration(minutes: 29));
      expect(rpc.misc.newsReads, 1);
      expect(provider.currentNews, hasLength(1));

      async.elapse(const Duration(minutes: 2));
      expect(rpc.misc.newsReads, 2);
      expect(provider.currentNews, isEmpty);
      expect(provider.news.single.outdated, isTrue);
      provider.dispose();
    });
  });

  test('a story that never passes a retention gives no more reads', () {
    fakeAsync((async) {
      final old = DateTime.now().subtract(const Duration(days: 1)).add(const Duration(minutes: 30));
      rpc.misc
        ..topics = [
          Topic(topic: 'f0f0f0f0', name: 'QA Forever', retentionDays: 0),
          Topic(topic: 'e5e5e5e5', name: 'QA Day', retentionDays: 1),
        ]
        ..stories = [_story('f0f0f0f0', old), _story('e5e5e5e5', old, pending: true)];
      final provider = NewsProvider();
      async.flushMicrotasks();

      async.elapse(const Duration(days: 2));
      expect(rpc.misc.newsReads, 1);
      expect(provider.currentNews, hasLength(2));
      provider.dispose();
    });
  });

  test('dispose stops the read at the retention end', () {
    fakeAsync((async) {
      rpc.misc
        ..topics = [Topic(topic: 'e5e5e5e5', name: 'QA Day', retentionDays: 1)]
        ..stories = [
          _story('e5e5e5e5', DateTime.now().subtract(const Duration(days: 1)).add(const Duration(minutes: 30))),
        ];
      final provider = NewsProvider();
      async.flushMicrotasks();
      provider.dispose();

      async.elapse(const Duration(hours: 1));
      expect(rpc.misc.newsReads, 1);
      expect(async.pendingTimers, isEmpty);
    });
  });
}
