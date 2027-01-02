import 'dart:async';
import 'dart:io';

import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/coinnews_window.dart';
import 'package:bitwindow/widgets/modern_broadcast.dart';
import 'package:bitwindow/widgets/modern_news.dart';
import 'package:bitwindow/widgets/modern_topics.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'modern_page.dart';
import 'test_utils.dart';

const _us = 'a1a1a1a1';
const _japan = 'a2a2a2a2';

Topic _topic(String id, String name, {bool confirmed = true, int days = 7}) =>
    Topic(topic: id, name: name, confirmed: confirmed, retentionDays: days, txid: '77d0${'0' * 56}a9e4');

CoinNews _story(
  String id,
  String headline, {
  String topic = _us,
  String content = '',
  String url = '',
  int fee = 2100,
  bool pending = false,
  int subtype = 0,
  int hours = 1,
  List<Reaction> reactions = const [],
}) => CoinNews(
  itemId: pending ? '' : 'item$id',
  txid: id * 64,
  topic: topic,
  headline: headline,
  content: content,
  url: url,
  feeSats: Int64(fee),
  pending: pending,
  subtype: subtype,
  reactions: reactions,
  maxCommentChars: 200,
  createTime: Timestamp.fromDateTime(DateTime.now().subtract(Duration(hours: hours))),
);

class _Misc extends MockMiscAPI {
  List<Topic> chain = [_topic(_us, 'US Weekly'), _topic(_japan, 'Japan Weekly')];
  Set<String> subscribed = {_us, _japan};
  List<CoinNews> news = [];
  List<Comment> comments = [];
  String? failure;
  String? estimateFailure;
  String? newsFailure;
  Completer<void>? gate;

  final broadcast = <({String topic, String headline, String body, String? url, int? kind, bool? nsfw, int? fee})>[];
  final estimated = <({String headline, String url, bool nsfw})>[];
  final posted = <({String parent, String body, int fee, String? root})>[];
  final reacted = <({String parent, String emoji, int fee})>[];
  final created = <(String, String, int)>[];
  final subscriptions = <(String, bool)>[];

  Future<void> _check() async {
    await gate?.future;
    if (failure case final failure?) {
      throw BitwindowException(failure);
    }
  }

  @override
  Future<ListCoinNewsResponse> listCoinNews() async {
    if (newsFailure case final failure?) {
      throw BitwindowException(failure);
    }
    return ListCoinNewsResponse(coinNews: news);
  }

  @override
  Future<List<Topic>> listTopics() async => [
    for (final topic in chain)
      if (subscribed.contains(topic.topic)) topic,
  ];

  @override
  Future<List<Topic>> listChainTopics() async => [...chain];

  @override
  Future<void> setTopicSubscribed(String topic, bool subscribed) async {
    await _check();
    subscriptions.add((topic, subscribed));
    subscribed ? this.subscribed.add(topic) : this.subscribed.remove(topic);
  }

  @override
  Future<CreateTopicResponse> createTopic(String topic, String name, {int retentionDays = 7}) async {
    await _check();
    created.add((topic, name, retentionDays));
    return CreateTopicResponse(txid: 'ab' * 32);
  }

  @override
  Future<ListCommentsResponse> listComments(String itemId) async => ListCommentsResponse(comments: comments);

  @override
  Future<CommentNewsResponse> commentNews(
    String parentId,
    String body, {
    required int feeSats,
    String? url,
    String? lang,
    String? replyQuote,
    String? rootId,
  }) async {
    await _check();
    posted.add((parent: parentId, body: body, fee: feeSats, root: rootId));
    comments = [
      ...comments,
      Comment(itemId: 'mine', parentId: parentId, body: body, feeSats: Int64(feeSats), pending: true),
    ];
    return CommentNewsResponse();
  }

  @override
  Future<ReactNewsResponse> reactNews(String parentId, String emoji, {required int feeSats}) async {
    await _check();
    reacted.add((parent: parentId, emoji: emoji, fee: feeSats));
    return ReactNewsResponse();
  }

  @override
  Future<NewsFeeEstimate> estimateNewsFee(
    NewsAction action, {
    String body = '',
    String headline = '',
    String url = '',
    int subtype = 0,
    bool nsfw = false,
    String topicName = '',
    int retentionDays = 0,
    String emoji = '',
  }) async {
    if (estimateFailure case final failure?) {
      throw BitwindowException(failure);
    }
    estimated.add((headline: headline, url: url, nsfw: nsfw));
    return NewsFeeEstimate(vsize: 169, feeSatPerVbyte: 21, feeSats: 3549);
  }

  @override
  Future<BroadcastNewsResponse> broadcastNews(
    String topic,
    String headline,
    String content, {
    String? url,
    String? lang,
    int? subtype,
    bool? nsfw,
    int? feeSatPerVbyte,
    int? feeSats,
  }) async {
    await _check();
    broadcast.add((
      topic: topic,
      headline: headline,
      body: content,
      url: url,
      kind: subtype,
      nsfw: nsfw,
      fee: feeSats,
    ));
    return BroadcastNewsResponse();
  }
}

class _Api extends MockAPI {
  _Api() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _misc = _Misc();

  @override
  _Misc get misc => _misc;
}

void main() {
  late _Misc api;
  late NewsProvider news;
  late List<String> opened;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    final rpc = _Api();
    api = rpc.misc;
    api.news = [
      _story('a', 'Slot 13 reaches 9 000 votes', content: 'The proposal needs 13 150 votes to activate.'),
      _story('b', 'Which wallet do you use?', topic: _japan, fee: 900, subtype: 2, hours: 3),
      _story('c', 'Thunder raises its block limit', fee: 420, pending: true),
    ];
    GetIt.I
      ..unregister<BitwindowRPC>()
      ..registerSingleton<BitwindowRPC>(rpc)
      ..unregister<BlockchainProvider>()
      ..registerSingleton<BlockchainProvider>(FakeBlockchain())
      ..registerLazySingleton<NewsProvider>(NewsProvider.new);
    await GetIt.I.get<SettingsProvider>().updateBitcoinUnit(BitcoinUnit.sats);
    news = GetIt.I.get<NewsProvider>();
    await news.fetch();
    opened = [];
    openUrlProcessRunner = (_, arguments) async {
      opened.addAll(arguments);
      return ProcessResult(0, 0, '', '');
    };
    addTearDown(() => openUrlProcessRunner = Process.run);
  });

  Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));
  Finder button(String label) => find.widgetWithText(ModernButton, label);
  ModernButton buttonOf(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label));
  Future<void> type(WidgetTester tester, String key, String text) async {
    await tester.enterText(field(key), text);
    await settleModern(tester);
  }

  /// Ends the toasts and the timer of the news read.
  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    news.dispose();
    await tester.pump(const Duration(seconds: 10));
  }

  Future<void> show(
    WidgetTester tester, {
    String? story,
    Size size = modernDesktop,
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModernPage(
      tester,
      CoinNewsPage(story: story),
      size: size,
      phone: phone,
      dark: dark,
    );
    await settleModern(tester);
  }

  Future<void> menu(WidgetTester tester, Finder button, String item) async {
    await tapModern(tester, button);
    await tapModern(tester, find.text(item).last);
  }

  group('the list', () {
    testWidgets('it shows each story, and a tab shows one topic', (tester) async {
      await show(tester);
      expect(find.text('All Stories'), findsOneWidget);
      expect(find.text('Last 7 Days'), findsOneWidget);
      expect(find.text('US Weekly · 1 h ago · ${formatSatoshis(2100)}'), findsOneWidget);
      expect(find.text('Japan Weekly · Ask · 3 h ago · ${formatSatoshis(900)}'), findsOneWidget);
      expect(find.text('US Weekly · Pending'), findsOneWidget);
      expect(
        find.text('Slot 13 reaches 9 000 votes\nThe proposal needs 13 150 votes to activate.'),
        findsOneWidget,
      );

      await tapModern(tester, find.byKey(const ValueKey('pill_Japan Weekly')));
      expect(find.text('Which wallet do you use?'), findsOneWidget);
      expect(find.textContaining('Slot 13 reaches 9 000 votes'), findsNothing);
      expect(find.text('Japan Weekly · Ask · 3 h ago · ${formatSatoshis(900)}'), findsOneWidget);
    });

    testWidgets('a row starts with the topic letter, which a pending story fills', (tester) async {
      await show(tester);
      Finder letter(String story) => find.descendant(
        of: find.byKey(ValueKey('story_${story * 64}:0')),
        matching: find.text('U'),
      );
      expect(letter('a'), findsOneWidget);
      expect(
        tester.widget<ModernText>(find.ancestor(of: letter('c'), matching: find.byType(ModernText))).color,
        SailColorScheme.white,
      );
      expect(
        tester.widget<ModernText>(find.ancestor(of: letter('a'), matching: find.byType(ModernText))).color,
        isNull,
      );
      expect(
        find.descendant(of: find.byKey(ValueKey('story_${'a' * 64}:0')), matching: find.byType(SailSVG)),
        findsNothing,
      );
    });

    testWidgets('the search finds a word of the text', (tester) async {
      await show(tester);
      await tapModern(tester, find.byKey(const ValueKey('tool_search')));
      await type(tester, 'tool_query', '13 150');
      expect(find.textContaining('Slot 13 reaches 9 000 votes'), findsOneWidget);
      expect(find.text('Which wallet do you use?'), findsNothing);

      await type(tester, 'tool_query', 'nothing');
      expect(find.text('No stories match "nothing".'), findsOneWidget);
    });

    testWidgets('the menu hides a topic here and on the home page, and a later topic shows', (tester) async {
      await show(tester);
      await menu(tester, find.byKey(const ValueKey('tool_filter')), 'Hide Japan Weekly');
      expect(find.text('Which wallet do you use?'), findsNothing);
      expect(news.hiddenTopics.value, [_japan]);

      api.chain.add(_topic('c5c5c5c5', 'QA Later'));
      api.subscribed.add('c5c5c5c5');
      api.news = [...api.news, _story('d', 'Later story', topic: 'c5c5c5c5')];
      await tester.runAsync(news.fetch);
      await settleModern(tester);
      expect(find.text('Later story'), findsOneWidget);
      expect(find.text('Which wallet do you use?'), findsNothing);
    });

    testWidgets('no topics offers Manage Topics', (tester) async {
      api.subscribed = {};
      await tester.runAsync(news.fetch);
      await show(tester);
      expect(find.text('No news topics'), findsOneWidget);
      await tapModern(tester, find.text('Manage Topics'));
      expect(find.byType(TopicsPanel), findsOneWidget);
    });

    testWidgets('no topics still shows a failed read', (tester) async {
      api
        ..subscribed = {}
        ..newsFailure = 'the node does not answer';
      await tester.runAsync(news.fetch);
      await show(tester);
      expect(find.text('No news topics'), findsOneWidget);
      expect(find.textContaining('Could not read the news.'), findsOneWidget);
    });
  });

  group('a story', () {
    testWidgets('it posts a comment and a reply at the fee of the story, and the story turns grey', (tester) async {
      api.comments = [
        Comment(itemId: 'c1', parentId: 'itema', body: 'Same here.', feeSats: Int64(300), author: 'ab' * 32),
      ];
      await show(tester);
      await tapModern(tester, find.textContaining('Slot 13 reaches 9 000 votes'));
      expect(find.text('Comments (1)'), findsOneWidget);
      expect(find.text('Fee ${formatSatoshis(2100)}'), findsOneWidget);
      expect(find.text(shortId('ab' * 32)), findsOneWidget);
      expect(find.byKey(const ValueKey('news_fee')), findsNothing);
      final send = find.byKey(const ValueKey('story_send'));
      expect(tester.widget<SailTappable>(send).onTap, isNull);

      await type(tester, 'story_comment', 'Show the hash.');
      await tapModern(tester, send);
      expect(api.posted.single, (parent: 'itema', body: 'Show the hash.', fee: 2100, root: null));
      expect(find.text('Pending'), findsOneWidget);

      await tapModern(tester, find.text('Reply'));
      expect(find.text('Reply to the comment of ${formatSatoshis(300)}'), findsOneWidget);
      await tapModern(tester, find.text('Cancel'));
      expect(find.textContaining('Reply to the comment'), findsNothing);
      await tapModern(tester, find.text('Reply'));
      await type(tester, 'story_comment', 'Agreed.');
      await tapModern(tester, send);
      expect(api.posted.last, (parent: 'c1', body: 'Agreed.', fee: 2100, root: 'itema'));

      expect((await GetIt.I.get<ClientSettings>().getValue(ReadStoriesSetting())).value, ['${'a' * 64}:0']);
      final title = tester.widget<ModernText>(
        find.descendant(
          of: find.byKey(ValueKey('story_${'a' * 64}:0')),
          matching: find.widgetWithText(
            ModernText,
            'Slot 13 reaches 9 000 votes\nThe proposal needs 13 150 votes to activate.',
          ),
        ),
      );
      expect(title.color, isNotNull);
    });

    testWidgets('a comment pays the fee that a later read of the story gives', (tester) async {
      api.news = [_story('a', 'Slot 13', fee: 0)];
      await tester.runAsync(news.fetch);
      await show(tester, story: 'itema');
      api.news = [_story('a', 'Slot 13', fee: 2100)];
      await tester.runAsync(news.fetch);
      await settleModern(tester);
      await type(tester, 'story_comment', 'Show the hash.');
      await tapModern(tester, find.byKey(const ValueKey('story_send')));
      expect(api.posted.single.fee, 2100);
    });

    testWidgets('the action pill fits a phone at large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      api.news = [
        _story(
          'a',
          'Slot 13',
          url: 'https://example.com',
          reactions: [Reaction(emoji: '👍', feeSats: Int64(100000))],
        ),
      ];
      await tester.runAsync(news.fetch);
      await show(tester, story: 'itema', size: const Size(390, 844), phone: true);
      expect(tester.takeException(), isNull);
      expect(find.text('Open Link'), findsOneWidget);
    });

    testWidgets('the story reads as an article, with its headline over its body', (tester) async {
      api.news = [_story('a', 'Slot 13 got 9 000 votes. The proposal needs more.', content: 'It needs 13 150.')];
      await tester.runAsync(news.fetch);
      await show(tester, story: 'itema');
      expect(find.text('Slot 13 got 9 000 votes.'), findsOneWidget);
      expect(find.text('The proposal needs more.\nIt needs 13 150.'), findsOneWidget);
      expect(find.text('U'), findsWidgets);
      expect(find.text('US Weekly'), findsWidgets);

      await tapModern(tester, find.byKey(const ValueKey('story_transaction')));
      expect(opened.single, contains('a' * 64));
    });

    testWidgets('a long comment shows the reason, and a failed comment keeps the text', (tester) async {
      api.failure = 'could not comment on news: the node does not answer';
      await show(tester, story: 'itema');
      await type(tester, 'story_comment', 'Show the hash.');
      await tapModern(tester, find.byKey(const ValueKey('story_send')));
      expect(find.text('Could not comment on news: the node does not answer'), findsOneWidget);
      expect(find.text('Show the hash.'), findsOneWidget);

      await type(tester, 'story_comment', 'x' * 201);
      expect(find.text('The comment is longer than the story.'), findsOneWidget);
      expect(find.text('Could not comment on news: the node does not answer'), findsNothing);
    });

    testWidgets('the action pill reacts with the fee alone as the total', (tester) async {
      api.news = [
        _story(
          'a',
          'Slot 13',
          reactions: [
            Reaction(emoji: '👍', feeSats: Int64(100)),
            Reaction(emoji: '👎', feeSats: Int64(617)),
          ],
        ),
      ];
      api.comments = [Comment(itemId: 'c1', parentId: 'itema', body: 'Same here.', feeSats: Int64(300))];
      await tester.runAsync(news.fetch);
      await show(tester, story: 'itema');
      expect(find.text('👎 ${formatSatoshis(717)}'), findsOneWidget);
      await tapModern(tester, find.byKey(const ValueKey('story_react')));
      expect(find.text(formatSatoshis(3549)), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const ValueKey('news_fee')), matching: find.text(activeTicker.subunit)),
        findsOneWidget,
      );
      await type(tester, 'news_fee', '0');
      await tapModern(tester, button('Send'));
      expect(find.text('The fee must be more than zero.'), findsOneWidget);
      await type(tester, 'news_fee', '8000');
      expect(find.text(formatSatoshis(8000)), findsOneWidget);
      await tapModern(tester, button('Send'));
      expect(api.reacted.single, (parent: 'itema', emoji: '👍', fee: 8000));
      expect(find.text('Comments (1)'), findsOneWidget);

      await tapModern(tester, find.text('React'));
      await tapModern(tester, find.byKey(const ValueKey('pill_🔥')));
      await tapModern(tester, button('Send'));
      expect(api.reacted.last, (parent: 'c1', emoji: '🔥', fee: 3549));
    });

    testWidgets('a phone opens React as a sheet over the story, and Close returns to it', (tester) async {
      await show(tester, story: 'itema', size: const Size(390, 844), phone: true);
      await tapModern(tester, find.byKey(const ValueKey('story_react')));
      expect(find.byType(ModernSheet), findsOneWidget);
      expect(find.text('Story'), findsOneWidget);
      await tapModern(tester, find.byKey(const ValueKey('modern_panel_close')).last);
      expect(find.byType(ModernSheet), findsNothing);
      expect(find.text('Story'), findsOneWidget);
    });

    testWidgets('its link opens after the warning', (tester) async {
      const url = 'https://google.com.login.evil.ru/doc';
      api.news = [_story('a', 'A link', url: url, content: url)];
      await tester.runAsync(news.fetch);
      await show(tester, story: 'itema');

      await tapModern(tester, find.text('Open Link'));
      expect(find.text('Open Link?'), findsOneWidget);
      expect(find.text('You clicked a link from a random crypto user.'), findsOneWidget);
      await tapModern(tester, button('Cancel'));
      expect(opened, isEmpty);

      await tapModern(tester, find.text('Open Link'));
      await tapModern(tester, button('Open Link').hitTestable());
      expect(opened, [url]);
    });

    testWidgets('a pending story opens its comments after its block', (tester) async {
      await show(tester);
      await tapModern(tester, find.text('Thunder raises its block limit'));
      expect(find.text('Comments open when the story is in a block.'), findsOneWidget);
      expect(find.byKey(const ValueKey('story_comment')), findsNothing);

      api.news = [_story('c', 'Thunder raises its block limit', fee: 420)];
      await tester.runAsync(news.fetch);
      await settleModern(tester);
      expect(find.byKey(const ValueKey('story_comment')), findsOneWidget);
    });

    testWidgets('a story that is not in the list says so', (tester) async {
      await show(tester, story: 'gone');
      expect(find.text('This story is not in the news list.'), findsOneWidget);
    });
  });

  group('Broadcast News', () {
    Future<void> open(WidgetTester tester, {String? topic}) async {
      await pumpModernPage(
        tester,
        ModernToolPage(
          title: 'Coin News',
          children: (context) => [
            ModernButton('Open', onPressed: () => displayBroadcastNewsDialog(context, topic: topic)),
          ],
        ),
      );
      await tapModern(tester, button('Open'));
    }

    testWidgets('it broadcasts every field and closes', (tester) async {
      await open(tester);
      expect(find.text('US Weekly'), findsOneWidget);
      expect(buttonOf(tester, 'Broadcast').onPressed, isNull);
      await menu(tester, find.byKey(const ValueKey('broadcast_topic')), 'Japan Weekly');

      await type(tester, 'broadcast_message', 'QA headline\nThe body');
      expect(find.text('Headline: 11/64 bytes'), findsOneWidget);
      expect(find.text('≈ ${formatSatoshis(3549)}'), findsOneWidget);
      expect(find.text('169 vB at 21.0 szat/vB'), findsOneWidget);

      await type(tester, 'broadcast_link', 'example.com');
      expect(find.text('Enter a link that starts with http:// or https://.'), findsOneWidget);
      await tapModern(tester, button('Broadcast'));
      expect(api.broadcast, isEmpty);

      await type(tester, 'broadcast_link', ' https://example.com ');
      await tapModern(tester, find.text('NSFW'));
      expect(api.estimated.last, (headline: 'QA headline', url: 'https://example.com', nsfw: true));
      await menu(tester, find.byType(ModernSelect<int>), 'Poll');
      await type(tester, 'news_fee', '0');
      expect(find.text('Enter a fee greater than zero.'), findsOneWidget);
      await type(tester, 'news_fee', '5000');
      expect(find.text('169 vB at 21.0 szat/vB'), findsNothing);
      await tapModern(tester, button('Broadcast'));

      expect(api.broadcast.single, (
        topic: _japan,
        headline: 'QA headline',
        body: 'The body',
        url: 'https://example.com',
        kind: 4,
        nsfw: true,
        fee: 5000,
      ));
      expect(find.byType(BroadcastNewsPanel), findsNothing);
      expect(GetIt.I.get<NotificationProvider>().history.first.title, 'News Broadcast');
      await end(tester);
    });

    testWidgets('the typed fee keeps its value when the unit changes', (tester) async {
      final settings = GetIt.I.get<SettingsProvider>();
      await open(tester);
      await type(tester, 'broadcast_message', 'QA headline');
      await type(tester, 'news_fee', '5000');
      await settings.updateBitcoinUnit(BitcoinUnit.btc);
      await settleModern(tester);
      expect(find.text('0.00005000'), findsOneWidget);
      expect(find.text(BitcoinUnit.btc.symbol), findsOneWidget);

      await tapModern(tester, button('Broadcast'));
      expect(api.broadcast.single.fee, 5000);
      await end(tester);
    });

    testWidgets('it opens on the topic of the page, else on the last used topic', (tester) async {
      await GetIt.I.get<ClientSettings>().setValue(LastUsedTopicSetting(newValue: _japan));
      await open(tester);
      expect(find.text('Japan Weekly'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await open(tester, topic: _us);
      expect(find.text('US Weekly'), findsOneWidget);
    });

    testWidgets('one error shows, of the estimate and then of the broadcast', (tester) async {
      api.estimateFailure = 'could not estimate news fee: insufficient funds';
      await open(tester);
      await type(tester, 'broadcast_message', 'QA headline');
      expect(find.text('Could not estimate news fee: insufficient funds'), findsOneWidget);
      api.failure = 'could not broadcast news: insufficient funds';
      await tapModern(tester, button('Broadcast'));
      expect(find.text('Could not broadcast news: insufficient funds'), findsOneWidget);
      expect(find.byType(ModernFormError), findsOneWidget);
      expect(GetIt.I.get<NotificationProvider>().history, isEmpty);
    });

    testWidgets('a failure after the panel closes shows in a notification', (tester) async {
      api
        ..gate = Completer<void>()
        ..failure = 'fee exceeds maximum configured by user';
      await open(tester);
      await type(tester, 'broadcast_message', 'QA headline');
      await tapModern(tester, button('Broadcast'));
      expect(find.byWidgetPredicate((widget) => widget is ModernButton && widget.loading), findsOneWidget);
      await tapModern(tester, find.byKey(const ValueKey('modern_panel_close')));
      api.gate!.complete();
      await settleModern(tester);
      expect(GetIt.I.get<NotificationProvider>().history.single.content, 'Fee exceeds maximum configured by user');
      await end(tester);
    });

    testWidgets('Help and Manage Topics come back to the form with its text', (tester) async {
      await open(tester);
      await type(tester, 'broadcast_message', 'QA headline');
      await menu(tester, find.byKey(const ValueKey('modern_panel_menu')).last, 'Help');
      expect(find.text(newsHelpText), findsOneWidget);
      await tapModern(tester, find.byKey(const ValueKey('modern_panel_back')));
      await menu(tester, find.byKey(const ValueKey('broadcast_topic')), 'Manage Topics');
      expect(find.byType(TopicsPanel), findsOneWidget);
      await tapModern(tester, find.byKey(const ValueKey('modern_panel_back')));
      expect(find.text('QA headline'), findsOneWidget);
    });
  });

  group('Topics', () {
    Future<void> open(WidgetTester tester) async {
      await show(tester);
      await menu(tester, find.byKey(const ValueKey('tool_filter')), 'Manage Topics');
    }

    Future<void> copied(WidgetTester tester, String text) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData' ? {'text': text} : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    }

    setUp(() => api.chain.addAll([_topic('c3c3c3c3', 'Other Topic', days: 0)]));

    testWidgets('it subscribes to a topic on the chain and leaves one', (tester) async {
      await tester.runAsync(news.fetch);
      await open(tester);
      expect(find.text('$_us · 7 days'), findsOneWidget);
      expect(find.text('Other Topics on the Chain'), findsOneWidget);
      await tapModern(tester, find.text('Subscribe'));
      expect(api.subscriptions, [('c3c3c3c3', true)]);
      expect(find.text('c3c3c3c3 · Forever'), findsOneWidget);
      expect(find.text('Other Topics on the Chain'), findsNothing);

      await tapModern(tester, find.byKey(const ValueKey('topic_$_japan')));
      expect(find.text('Confirmed'), findsOneWidget);
      api.failure = 'could not leave topic: database is locked';
      await tapModern(tester, button('Leave'));
      expect(find.text('Could not leave topic: database is locked'), findsOneWidget);
      api.failure = null;
      await tapModern(tester, button('Leave'));
      expect(api.subscriptions.last, (_japan, false));
      expect(find.byKey(const ValueKey('topic_$_japan')), findsOneWidget);
      expect(find.text('Subscribe'), findsOneWidget);
      await end(tester);
    });

    testWidgets('it creates a topic with its fee', (tester) async {
      await open(tester);
      await tapModern(tester, button('Create Topic').first);
      expect(buttonOf(tester, 'Create Topic').onPressed, isNull);
      await type(tester, 'topic_name', 'QA Daily');
      await type(tester, 'topic_id', 'a1b2');
      expect(find.text('Header bytes must be exactly 8 hex characters'), findsOneWidget);
      await type(tester, 'topic_id', _us);
      expect(find.text('US Weekly ($_us) is already in Your Topics. It costs nothing.'), findsOneWidget);
      expect(buttonOf(tester, 'Create Topic').onPressed, isNull);
      await type(tester, 'topic_id', 'ba042001');
      await type(tester, 'topic_days', '300');
      expect(find.textContaining('Retention days must be between 0 and 255'), findsOneWidget);
      await type(tester, 'topic_days', '3');
      expect(find.text('≈ ${formatSatoshis(3549)}'), findsOneWidget);
      await tapModern(tester, button('Create Topic'));
      expect(api.created, [('ba042001', 'QA Daily', 3)]);
      expect(button('Add by URL'), findsOneWidget);
      await end(tester);
    });

    testWidgets('a pasted URL subscribes for free, or creates the topic for a fee', (tester) async {
      await tester.runAsync(news.fetch);
      await open(tester);
      await tapModern(tester, button('Add by URL'));
      await copied(tester, '0{c3c3c3c3}Other Topic');
      await tapModern(tester, find.bySemanticsLabel('Paste').first);
      expect(find.text('Other Topic (c3c3c3c3) is on the chain. Add subscribes to it at no cost.'), findsOneWidget);
      await type(tester, 'topic_url', 'bad');
      expect(find.text('The URL must have the format {days}{identifier}Name.'), findsOneWidget);
      expect(buttonOf(tester, 'Add').onPressed, isNull);
      await type(tester, 'topic_url', '3{ba042001}QA Daily');
      expect(find.text('No topic ba042001 is on the chain. Add creates it.'), findsOneWidget);
      expect(find.text('≈ ${formatSatoshis(3549)}'), findsOneWidget);
      await tapModern(tester, button('Add'));
      expect(api.created, [('ba042001', 'QA Daily', 3)]);
      await end(tester);
    });

    testWidgets('Import asks before it creates topics, and Back creates none', (tester) async {
      await tester.runAsync(news.fetch);
      await open(tester);
      await copied(tester, '7{c3c3c3c3}Other Topic\n5{e5e5e5e5}QA Imported\nbad');
      final more = find.byKey(const ValueKey('modern_panel_menu')).last;
      await menu(tester, more, 'Import');
      expect(find.text('Create 1 Topic?'), findsOneWidget);
      expect(find.text('e5e5e5e5 · 5 days'), findsOneWidget);
      expect(find.text('c3c3c3c3 · On the chain, no fee'), findsOneWidget);
      expect(find.text('Line 3: The URL must have the format {days}{identifier}Name.'), findsOneWidget);
      await modernShot('news-import');
      await tapModern(tester, find.byKey(const ValueKey('modern_panel_back')));
      expect(api.created, isEmpty);
      expect(api.subscriptions, isEmpty);

      await menu(tester, more, 'Import');
      await tapModern(tester, button('Create 1 Topic'));
      expect(api.created, [('e5e5e5e5', 'QA Imported', 5)]);
      expect(api.subscriptions, [('c3c3c3c3', true)]);
      expect(find.textContaining('Failed to import 1 line.'), findsOneWidget);
      await end(tester);
    });
  });

  group('pictures', () {
    setUp(() {
      api.comments = [
        Comment(
          itemId: 'c1',
          parentId: 'itema',
          body: 'Faster than slot 9.',
          feeSats: Int64(300),
          createTime: Timestamp.fromDateTime(DateTime(2026, 12, 12, 9, 12)),
        ),
        Comment(
          itemId: 'c2',
          parentId: 'c1',
          body: 'Who runs the miners?',
          feeSats: Int64(210),
          createTime: Timestamp.fromDateTime(DateTime(2026, 12, 12, 9, 40)),
        ),
      ];
      api.news.first
        ..url = 'https://example.com/slot-13'
        ..reactions.add(Reaction(emoji: '+', feeSats: Int64(617)));
    });

    for (final MapEntry(key: name, value: look) in modernLooks.entries) {
      testWidgets(name, (tester) async {
        await tester.runAsync(news.fetch);
        await show(tester, size: look.size, phone: look.phone, dark: look.dark);
        await modernShot('news-$name');
        expect(tester.takeException(), isNull);
        await tapModern(tester, find.textContaining('Slot 13 reaches 9 000 votes'));
        await modernShot('news-$name-story');
        expect(tester.takeException(), isNull);
      });

      testWidgets('$name broadcast and topics', (tester) async {
        api.chain = [
          ...api.chain,
          _topic('c3c3c3c3', 'Other Topic'),
          _topic('d4d4d4d4', 'New Topic', confirmed: false),
        ];
        api.subscribed.add('d4d4d4d4');
        await tester.runAsync(news.fetch);
        await show(tester, size: look.size, phone: look.phone, dark: look.dark);
        await tapModern(tester, find.bySemanticsLabel('Broadcast News').first);
        await type(tester, 'broadcast_message', 'Miners signal for a new sidechain in slot 13');
        await modernShot('news-$name-broadcast');
        expect(tester.takeException(), isNull);
        await menu(tester, find.byKey(const ValueKey('broadcast_topic')), 'Manage Topics');
        await modernShot('news-$name-topics');
        expect(tester.takeException(), isNull);
        await tapModern(tester, button('Create Topic'));
        await type(tester, 'topic_name', 'QA Daily');
        await modernShot('news-$name-create');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('react', (tester) async {
      await tester.runAsync(news.fetch);
      await show(tester, story: 'itema');
      await tapModern(tester, find.byKey(const ValueKey('story_react')));
      await modernShot('news-react');
    });
  });
}
