import 'dart:async';

import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sidechain_core/gen/misc/v1/misc.pb.dart';
import 'package:sidechain_core/providers/sync_provider.dart';
import 'package:sidechain_core/rpcs/bitwindow_api.dart';

class NewsProvider extends ChangeNotifier {
  BitwindowRPC get api => GetIt.I.get<BitwindowRPC>();
  BlockchainProvider get blockchainProvider => GetIt.I.get<BlockchainProvider>();
  SyncProvider get _syncProvider => GetIt.I.get<SyncProvider>();

  /// Each story of the last read, with the outdated stories, in the rank of the server.
  List<CoinNews> news = [];

  /// The stories inside the retention of their topic.
  List<CoinNews> get currentNews => news.where((story) => !story.outdated).toList();

  /// The topics that the user subscribes to.
  List<Topic> topics = [];

  /// Each topic in a block or in the mempool, subscribed or not.
  List<Topic> chainTopics = [];

  /// The topics of the user that the Modern Coin News does not show.
  final hiddenTopics = ValueNotifier<List<String>>(const []);
  bool initialized = false;
  bool _newsRead = false;
  bool _topicsRead = false;
  String? _newsError;
  String? _topicsError;

  Future<void>? _fetching;
  bool _fetchAgain = false;

  /// Reads again when the next current story passes the retention of its topic.
  Timer? _outdatedRead;

  /// The bitwindowd sync state. It changes when bitwindowd indexes a block or a mempool OP_RETURN.
  final indexState = ValueNotifier<SyncInfo?>(null);
  final BitwindowRPC _bitwindowd = GetIt.I.get<BitwindowRPC>();
  bool _bitwindowdConnected = false;

  NewsProvider() {
    blockchainProvider.addListener(fetch);
    blockchainProvider.recentChanged.addListener(fetch);
    indexState.value = _syncProvider.bitwindowdSyncInfo;
    _syncProvider.addListener(_onSyncChanged);
    _bitwindowdConnected = _bitwindowd.connected;
    _bitwindowd.addListener(_onConnectionChanged);
    fetch();
  }

  /// A stopped bitwindowd sends no other change, so read at once to show why the news is old.
  void _onConnectionChanged() {
    if (_bitwindowd.connected == _bitwindowdConnected) {
      return;
    }
    _bitwindowdConnected = _bitwindowd.connected;
    unawaited(fetch());
  }

  void _onSyncChanged() {
    final sync = _syncProvider.bitwindowdSyncInfo;
    if (indexState.value == sync) {
      return;
    }
    indexState.value = sync;
    unawaited(fetch());
  }

  String? topicName(String id) => topics.firstWhereOrNull((t) => t.topic == id)?.name;

  /// The label of the subscribed topic [id], as [topicLabel] gives it, or null for a topic the user does not subscribe to.
  String? topicLabelOf(String id) {
    final topic = topics.firstWhereOrNull((t) => t.topic == id);
    return topic == null ? null : topicLabel(topic, topics);
  }

  bool _onChain(String topic) => topics.any((t) => t.topic == topic);

  /// [saved] when this chain has that topic, else the topic at [fallback], else the first topic.
  /// With no topic list, [saved].
  String? topicOnChain(String? saved, {int fallback = 0}) {
    if (topics.isEmpty || (saved != null && _onChain(saved))) {
      return saved;
    }
    return topics.elementAtOrNull(fallback)?.topic ?? topics.firstOrNull?.topic;
  }

  /// The topics of this chain that [hidden] does not hold.
  List<String> shownTopics(List<String> hidden) => [
    for (final topic in topics)
      if (!hidden.contains(topic.topic)) topic.topic,
  ];

  /// The text of a story list that shows no current story of [topicIds], with [search] as its search text.
  /// Empty until news and topics both read one time: before that, no text is true.
  String noStoriesText(List<String> topicIds, {String search = ''}) {
    if (!_newsRead || !_topicsRead) {
      return '';
    }
    if (topicIds.isEmpty) {
      return 'Select a topic to show its stories.';
    }
    if (search.isNotEmpty) {
      return 'No stories match "$search".';
    }
    final outdated = news.where((story) => story.outdated && topicIds.contains(story.topic)).length;
    if (outdated == 0) {
      return 'No stories yet.';
    }
    final older = '$outdated older ${outdated == 1 ? 'story is' : 'stories are'} outdated.';
    final days = topicIds.length == 1
        ? topics.firstWhereOrNull((t) => t.topic == topicIds.single)?.retentionDays
        : null;
    if (days == null || days <= 0) {
      return 'No current stories. $older';
    }
    return 'No stories in the last $days ${days == 1 ? 'day' : 'days'}. $older';
  }

  /// True until the first read of news and topics, when no read failed.
  bool get loading => !initialized && readError == null;

  /// True when the user subscribes to no topic.
  bool get noTopics => _topicsRead && topics.isEmpty;

  /// Why the last read failed, or null when it worked.
  String? get readError => _newsError == null ? topicReadError : 'Could not read the news. $_newsError';

  String? get topicReadError => _topicsError == null ? null : 'Could not read the topics. $_topicsError';

  /// Reads news and topics. A call during a read gets one more read after it,
  /// and completes when that read is done.
  Future<void> fetch() {
    if (_fetching != null) {
      _fetchAgain = true;
      return _fetching!;
    }
    return _fetching = _readUntilCurrent().whenComplete(() => _fetching = null);
  }

  Future<void> _readUntilCurrent() async {
    do {
      _fetchAgain = false;
      await _read();
    } while (_fetchAgain);
  }

  Future<void> _read() async {
    final oldNewsError = _newsError;
    final oldTopicsError = _topicsError;
    bool dataChanged = false;

    // Fetch news independently
    try {
      final response = await api.misc.listCoinNews();
      _newsError = response.indexerError.isEmpty
          ? null
          : errorText('could not list coin news: ${response.indexerError}');
      if (!_newsRead) {
        _newsRead = true;
        dataChanged = true;
      }
      if (!listEquals(news, response.coinNews)) {
        news = response.coinNews;
        dataChanged = true;
      }
    } catch (e) {
      _newsError = errorText(e);
    }

    // Fetch topics independently
    try {
      final newTopics = await api.misc.listTopics();
      final newChainTopics = await api.misc.listChainTopics();
      _topicsError = null;
      if (!_topicsRead) {
        _topicsRead = true;
        dataChanged = true;
      }
      if (!listEquals(topics, newTopics) || !listEquals(chainTopics, newChainTopics)) {
        topics = newTopics;
        chainTopics = newChainTopics;
        dataChanged = true;
      }
    } catch (e) {
      _topicsError = errorText(e);
    }

    if (dataChanged) {
      initialized = true;
      _scheduleOutdatedRead();
    }
    if (dataChanged || _newsError != oldNewsError || _topicsError != oldTopicsError) {
      notifyListeners();
    }
  }

  /// The server flags a story outdated at the time of the read, and a quiet chain gives no other read.
  void _scheduleOutdatedRead() {
    _outdatedRead?.cancel();
    final now = DateTime.now();
    final retention = {for (final topic in chainTopics) topic.topic: topic.retentionDays};
    DateTime? next;
    for (final story in news) {
      final days = retention[story.topic] ?? 0;
      if (story.outdated || story.pending || days <= 0) {
        continue;
      }
      final end = story.createTime.toDateTime().add(Duration(days: days));
      if (end.isAfter(now) && (next == null || end.isBefore(next))) {
        next = end;
      }
    }
    if (next != null) {
      _outdatedRead = Timer(next.difference(now) + const Duration(seconds: 1), fetch);
    }
  }

  @override
  void dispose() {
    _outdatedRead?.cancel();
    blockchainProvider.removeListener(fetch);
    blockchainProvider.recentChanged.removeListener(fetch);
    _syncProvider.removeListener(_onSyncChanged);
    _bitwindowd.removeListener(_onConnectionChanged);
    indexState.dispose();
    hiddenTopics.dispose();
    super.dispose();
  }
}

/// The name of [topic] for the user, with its identifier first when another topic of [topics] has the same name.
String topicLabel(Topic topic, List<Topic> topics) =>
    topics.any((t) => t.topic != topic.topic && t.name == topic.name) ? '${topic.topic} · ${topic.name}' : topic.name;

/// [hidden] with [topic] taken out when it holds it, else added.
List<String> toggleHidden(List<String> hidden, String topic) =>
    hidden.contains(topic) ? hidden.where((t) => t != topic).toList() : [...hidden, topic];
