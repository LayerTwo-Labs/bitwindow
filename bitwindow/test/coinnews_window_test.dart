import 'dart:io';

import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/coinnews_window.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

const _itemId = '0123456789abcdef01234567';
const _txid = 'aa00000000000000000000000000000000000000000000000000000000000001';

class _MiscAPI extends MockMiscAPI {
  List<CoinNews> news = [];
  List<Topic> topics = [];
  List<Comment> comments = [];
  String indexerError = '';
  bool failList = false;
  bool failPost = false;
  final posted = <({String parent, String body, int fee, String? root})>[];
  final reacted = <({String parent, String emoji, int fee})>[];
  int reads = 0;

  @override
  Future<ListCoinNewsResponse> listCoinNews() async => ListCoinNewsResponse(coinNews: news);

  @override
  Future<List<Topic>> listTopics() async => topics;

  @override
  Future<ListCommentsResponse> listComments(String itemId) async {
    reads++;
    if (failList) {
      throw Exception('connection refused');
    }
    return ListCommentsResponse(comments: comments, indexerError: indexerError);
  }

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
    if (failPost) {
      throw BitwindowException('could not comment on news: the node does not answer');
    }
    posted.add((parent: parentId, body: body, fee: feeSats, root: rootId));
    comments = [
      ...comments,
      Comment(itemId: 'mine', parentId: parentId, body: body, feeSats: Int64(feeSats), pending: true),
    ];
    return CommentNewsResponse();
  }

  @override
  Future<ReactNewsResponse> reactNews(String parentId, String emoji, {required int feeSats}) async {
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
  }) async => NewsFeeEstimate(vsize: 141, feeSatPerVbyte: 1, feeSats: 141);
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
  final time = DateTime.utc(2026, 11, 30, 18, 2);

  CoinNews story({
    String headline = 'Drivechain upgrade successfully completed',
    String content = 'Deposits work.',
    String url = '',
    int fee = 12400,
    String itemId = _itemId,
    String txid = _txid,
    int subtype = 0,
    bool nsfw = false,
    List<Reaction> reactions = const [],
  }) => CoinNews(
    headline: headline,
    content: content,
    url: url,
    topic: 'a1a1a1a1',
    feeSats: Int64(fee),
    itemId: itemId,
    txid: txid,
    subtype: subtype,
    nsfw: nsfw,
    maxCommentChars: headline.runes.length + content.runes.length,
    reactions: reactions,
    createTime: Timestamp.fromDateTime(time),
  );

  setUp(() async {
    await GetIt.I.reset();
    rpc = _API();
    GetIt.I.registerSingleton<BitwindowRPC>(rpc);
    await registerTestDependencies();
  });

  tearDown(() => GetIt.I.reset());

  void readNews(List<CoinNews> news) {
    final topics = [Topic(topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true, retentionDays: 7)];
    rpc.fakeMisc
      ..news = news
      ..topics = topics;
    final provider = GetIt.I.get<NewsProvider>();
    provider.topics = topics;
    provider.news = news;
    provider.notifyListeners();
  }

  Future<List<String>> pumpWindow(
    WidgetTester tester,
    List<CoinNews> news, {
    String? open,
    SailThemeStyle? style,
  }) async {
    final opened = <String>[];
    openUrlProcessRunner = (executable, arguments) async {
      opened.addAll(arguments);
      return ProcessResult(0, 0, '', '');
    };
    addTearDown(() => openUrlProcessRunner = Process.run);
    await tester.pumpSailPage(
      SizedBox(width: 900, height: 660, child: CoinNewsWindow(story: open)),
      style: style,
    );
    readNews(news);
    await tester.pumpAndSettle();
    return opened;
  }

  final commentButton = find.widgetWithText(SailButton, 'Comment');

  SailColor colors(WidgetTester tester) => SailTheme.of(tester.element(find.byType(CoinNewsWindow))).colors;

  for (final style in SailThemeStyle.values) {
    testWidgets('the window and its story page take the ${style.name} theme of the app', (tester) async {
      await pumpWindow(tester, [story(headline: 'Dear', fee: 12400, itemId: 'aa', txid: 'dd')], style: style);

      expect(SailTheme.of(tester.element(find.text('Dear'))).style, style);
      expect(find.byType(SailCard), findsOneWidget);

      await tester.tap(find.text('Dear'));
      await tester.pumpAndSettle();
      expect(SailTheme.of(tester.element(find.text('Comments (0)'))).style, style);
    });
  }

  testWidgets('the feed lists the stories of the topic highest fee first, and a read story turns grey', (tester) async {
    await pumpWindow(tester, [
      story(headline: 'Dear', fee: 12400, itemId: 'aa', txid: 'dd'),
      story(headline: 'Cheap', fee: 1000, itemId: 'bb', txid: 'cc'),
    ]);

    expect(find.text('2 stories'), findsOneWidget);
    expect(find.text('Last 7 days'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Dear')).dy, lessThan(tester.getTopLeft(find.text('Cheap')).dy));
    expect(tester.widget<Text>(find.text('Dear')).style!.color, colors(tester).linkButtonText);

    await tester.tap(find.text('Dear'));
    await tester.pumpAndSettle();
    expect(find.text('Comments (0)'), findsOneWidget);
    await tester.tap(find.text('< Back'));
    await tester.pumpAndSettle();

    expect(tester.widget<Text>(find.text('Dear')).style!.color, colors(tester).textSecondary);
    expect(tester.widget<Text>(find.text('Cheap')).style!.color, colors(tester).linkButtonText);
    expect((await GetIt.I.get<ClientSettings>().getValue(ReadStoriesSetting())).value, ['dd:0']);
  });

  testWidgets('Broadcast opens the dialog on the topic of the window, not the last used topic', (tester) async {
    final topics = [
      Topic(topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true, retentionDays: 7),
      Topic(topic: 'a2a2a2a2', name: 'Japan Weekly', confirmed: true, retentionDays: 7),
    ];
    final settings = GetIt.I.get<ClientSettings>();
    await settings.setValue(LastUsedTopicSetting(newValue: 'a1a1a1a1'));
    await settings.setValue(FeeTopicSetting('coin_news_window_topic').withValue('a2a2a2a2'));
    await tester.pumpSailPage(const SizedBox(width: 900, height: 660, child: CoinNewsWindow()));
    rpc.fakeMisc.topics = topics;
    final provider = GetIt.I.get<NewsProvider>();
    provider.topics = topics;
    provider.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Japan Weekly'), findsWidgets);

    await tester.tap(find.widgetWithText(SailButton, 'Broadcast…'));
    await tester.pumpAndSettle();

    final dialog = find.byType(BroadcastNewsView);
    expect(find.descendant(of: dialog, matching: find.text('Japan Weekly')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('US Weekly')), findsNothing);
  });

  testWidgets('the story shows the fee, the kind, the NSFW mark and the topic', (tester) async {
    await pumpWindow(tester, [story(subtype: 2, nsfw: true)], open: _itemId);

    expect(find.textContaining('US Weekly · Ask · NSFW'), findsOneWidget);
    expect(find.textContaining('12'), findsWidgets);
    expect(find.text('Deposits work.'), findsOneWidget);
  });

  testWidgets('comments sort by fee, and a posted comment shows at once as pending', (tester) async {
    rpc.fakeMisc.comments = [
      Comment(itemId: 'c1', parentId: _itemId, body: 'Same here.', feeSats: Int64(12400)),
      Comment(itemId: 'c2', parentId: _itemId, body: 'Withdrawals next.', feeSats: Int64(20000)),
    ];
    await pumpWindow(tester, [story()], open: _itemId);

    expect(find.text('Comments (2)'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Withdrawals next.')).dy,
      lessThan(tester.getTopLeft(find.text('Same here.')).dy),
    );

    await tester.enterText(find.byType(TextField).first, 'Show the hash.');
    await tester.pumpAndSettle();
    await tester.tap(commentButton);
    await tester.pumpAndSettle();

    expect(rpc.fakeMisc.posted.single, (parent: _itemId, body: 'Show the hash.', fee: 12400, root: null));
    expect(find.text('Show the hash.'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
  });

  test('commentThread puts each reply under its parent, siblings by fee, and an orphan at the top', () {
    Comment c(String id, String parent, int fee) => Comment(itemId: id, parentId: parent, feeSats: Int64(fee));
    final thread = commentThread(_itemId, [
      c('reply-low', 'top-low', 900),
      c('top-low', _itemId, 1000),
      c('top-high', _itemId, 3000),
      c('reply-high', 'top-low', 5000),
      c('deep', 'reply-low', 100),
      c('orphan', 'gone', 2000),
    ]);

    expect(thread.map((e) => '${e.comment.itemId}:${e.depth}'), [
      'top-high:0',
      'orphan:0',
      'top-low:0',
      'reply-high:1',
      'reply-low:1',
      'deep:2',
    ]);
  });

  for (final style in SailThemeStyle.values) {
    testWidgets('a reply shows under its parent with its quote, and a link comment shows its link (${style.name})', (
      tester,
    ) async {
      rpc.fakeMisc.comments = [
        Comment(itemId: 'c3', parentId: 'c1', body: 'Withdrawals next.', replyQuote: 'Same', feeSats: Int64(20000)),
        Comment(itemId: 'c1', parentId: _itemId, body: 'Same here.', feeSats: Int64(12400)),
        Comment(itemId: 'c2', parentId: _itemId, url: 'https://example.org/source', feeSats: Int64(15000)),
      ];
      final opened = await pumpWindow(tester, [story()], open: _itemId, style: style);

      expect(find.text('Comments (3)'), findsOneWidget);
      final parent = tester.getTopLeft(find.text('Same here.'));
      final reply = tester.getTopLeft(find.text('Withdrawals next.'));
      expect(reply.dy, greaterThan(parent.dy));
      expect(reply.dx, parent.dx + 24);
      expect(find.text('> Same'), findsOneWidget);

      final link = find.text('https://example.org/source');
      expect(link, findsOneWidget);
      expect(tester.getTopLeft(link).dy, lessThan(parent.dy));
      await tester.tap(link);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SailButton, 'Open link'));
      await tester.pumpAndSettle();
      expect(opened, contains('https://example.org/source'));
    });
  }

  testWidgets('Reply sends the comment to the comment, Cancel goes back to the story, a pending comment has no Reply', (
    tester,
  ) async {
    rpc.fakeMisc.comments = [
      Comment(itemId: 'c1', parentId: _itemId, body: 'Same here.', feeSats: Int64(12400)),
      Comment(itemId: 'c2', parentId: _itemId, body: 'Not in a block.', feeSats: Int64(13000), pending: true),
    ];
    await pumpWindow(tester, [story()], open: _itemId);

    expect(find.text('Reply'), findsOneWidget);
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reply to the comment of'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reply to the comment of'), findsNothing);

    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Agreed.');
    await tester.pumpAndSettle();
    await tester.tap(commentButton);
    await tester.pumpAndSettle();

    expect(rpc.fakeMisc.posted.single, (parent: 'c1', body: 'Agreed.', fee: 12400, root: _itemId));
    expect(find.textContaining('Reply to the comment of'), findsNothing);
    expect(tester.getTopLeft(find.text('Agreed.')).dx, tester.getTopLeft(find.text('Same here.')).dx + 24);
  });

  testWidgets('a comment shows its reactions, and React sends a reaction to the comment', (tester) async {
    rpc.fakeMisc.comments = [
      Comment(
        itemId: 'c1',
        parentId: _itemId,
        body: 'Same here.',
        feeSats: Int64(12400),
        reactions: [
          Reaction(emoji: '🔥', feeSats: Int64(1500)),
          Reaction(emoji: '👍', feeSats: Int64(900)),
        ],
      ),
      Comment(itemId: 'c2', parentId: _itemId, body: 'Not in a block.', feeSats: Int64(13000), pending: true),
    ];
    await pumpWindow(tester, [story()], open: _itemId);

    expect(find.widgetWithText(SailButton, '🔥 ${formatSatoshis(1500)}'), findsOneWidget);
    expect(find.widgetWithText(SailButton, '👍 ${formatSatoshis(900)}'), findsOneWidget);
    expect(find.text('React'), findsOneWidget);

    final reads = rpc.fakeMisc.reads;
    await tester.tap(find.widgetWithText(SailButton, '👍 ${formatSatoshis(900)}'));
    await tester.pumpAndSettle();
    expect(find.byType(ReactionDialog), findsOneWidget);
    expect(find.text('👍 ${formatSatoshis(900)} → ${formatSatoshis(900 + 141)}'), findsOneWidget);
    await tester.tap(find.widgetWithText(SailButton, 'Send'));
    await tester.pumpAndSettle();

    expect(rpc.fakeMisc.reacted.single, (parent: 'c1', emoji: '👍', fee: 141));
    expect(find.byType(ReactionDialog), findsNothing);
    expect(rpc.fakeMisc.reads, greaterThan(reads));

    await tester.tap(find.text('React'));
    await tester.pumpAndSettle();
    expect(find.text('👍 ${formatSatoshis(900)} → ${formatSatoshis(900 + 141)}'), findsOneWidget);
    await tester.tap(find.widgetWithText(SailButton, '😂'));
    await tester.pumpAndSettle();
    expect(find.text('😂 ${formatSatoshis(0)} → ${formatSatoshis(141)}'), findsOneWidget);
  });

  testWidgets('the feed row shows the kind and the NSFW mark of a story', (tester) async {
    await pumpWindow(tester, [story(subtype: 2, nsfw: true)]);

    expect(find.textContaining('Ask · NSFW · '), findsOneWidget);
  });

  testWidgets('a fee below the story fee or a text longer than the story keeps the comment back', (tester) async {
    await pumpWindow(tester, [story(headline: 'Short', content: '', fee: 1000)], open: _itemId);
    final fee = find.byType(TextField).at(1);

    await tester.enterText(find.byType(TextField).first, 'ok');
    await tester.enterText(fee, '999');
    await tester.pumpAndSettle();
    expect(find.textContaining('The fee must be'), findsOneWidget);
    expect(tester.widget<SailButton>(commentButton).disabled, isTrue);

    await tester.enterText(fee, '1000');
    await tester.enterText(find.byType(TextField).first, 'Too long');
    await tester.pumpAndSettle();
    expect(find.text('The comment is longer than the story.'), findsOneWidget);
    expect(find.text('8 / 5'), findsOneWidget);
    expect(tester.widget<SailButton>(commentButton).disabled, isTrue);

    await tester.enterText(find.byType(TextField).first, 'Fine.');
    await tester.pumpAndSettle();
    expect(find.textContaining('The '), findsNothing);
    expect(tester.widget<SailButton>(commentButton).disabled, isFalse);
  });

  testWidgets('a failed post keeps the text and shows the error', (tester) async {
    rpc.fakeMisc.failPost = true;
    await pumpWindow(tester, [story()], open: _itemId);

    await tester.enterText(find.byType(TextField).first, 'Show the hash.');
    await tester.pumpAndSettle();
    await tester.tap(commentButton);
    await tester.pumpAndSettle();

    expect(find.textContaining('the node does not answer'), findsOneWidget);
    expect(find.text('Show the hash.'), findsOneWidget);
  });

  testWidgets('a new block reads the comments again, and a failed read keeps the last comments', (tester) async {
    rpc.fakeMisc.comments = [Comment(itemId: 'c1', parentId: _itemId, body: 'First.', feeSats: Int64(12400))];
    await pumpWindow(tester, [story()], open: _itemId);
    final reads = rpc.fakeMisc.reads;

    rpc.fakeMisc.failList = true;
    GetIt.I.get<BlockchainProvider>().notifyListeners();
    await tester.pumpAndSettle();

    expect(rpc.fakeMisc.reads, reads + 1);
    expect(find.text('First.'), findsOneWidget);
    expect(find.textContaining('connection refused'), findsOneWidget);
  });

  testWidgets('a comment confirms when bitwindowd indexes its block, after the node tip moved', (tester) async {
    final pending = Comment(itemId: 'c1', parentId: _itemId, body: 'First.', feeSats: Int64(12400), pending: true);
    rpc.fakeMisc.comments = [pending];
    await pumpWindow(tester, [story()], open: _itemId);
    expect(find.text('Pending'), findsOneWidget);

    GetIt.I.get<BlockchainProvider>().notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Pending'), findsOneWidget);

    rpc.fakeMisc.comments = [pending.deepCopy()..pending = false];
    GetIt.I.get<NewsProvider>().indexState.value = SyncInfo(
      progressCurrent: 103,
      progressGoal: 103,
      lastBlockAt: null,
    );
    await tester.pumpAndSettle();

    expect(find.text('Pending'), findsNothing);
    expect(find.text('First.'), findsOneWidget);
  });

  testWidgets('a reaction adds its fee to the total of the emoji', (tester) async {
    await pumpWindow(
      tester,
      [
        story(
          reactions: [
            Reaction(emoji: '👎', feeSats: Int64(617)),
            Reaction(emoji: '👍', feeSats: Int64(3513)),
          ],
        ),
      ],
      open: _itemId,
    );

    await tester.tap(find.textContaining('👎'));
    await tester.pumpAndSettle();
    expect(find.text('Add a reaction'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, '8000');
    await tester.pumpAndSettle();
    expect(find.textContaining('→'), findsOneWidget);

    await tester.tap(find.widgetWithText(SailButton, 'Send'));
    await tester.pumpAndSettle();

    expect(rpc.fakeMisc.reacted.single, (parent: _itemId, emoji: '👎', fee: 8000));
    expect(find.text('Add a reaction'), findsNothing);
  });

  testWidgets('a story link opens after the warning, and the warning can stay off', (tester) async {
    final opened = await pumpWindow(tester, [story(url: 'https://google.com.login.evil.ru/doc')], open: _itemId);

    await tester.tap(find.text('https://google.com.login.evil.ru/doc'));
    await tester.pumpAndSettle();
    expect(find.text('Open link?'), findsOneWidget);
    await tester.tap(find.widgetWithText(SailButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);

    await tester.tap(find.text('https://google.com.login.evil.ru/doc'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Do not warn me again'));
    await tester.tap(find.widgetWithText(SailButton, 'Open link'));
    await tester.pumpAndSettle();
    expect(opened, ['https://google.com.login.evil.ru/doc']);

    await tester.tap(find.text('https://google.com.login.evil.ru/doc').first);
    await tester.pumpAndSettle();
    expect(find.text('Open link?'), findsNothing);
    expect(opened, ['https://google.com.login.evil.ru/doc', 'https://google.com.login.evil.ru/doc']);
  });

  testWidgets('a link that is not a web address shows as text and opens nothing', (tester) async {
    final opened = await pumpWindow(
      tester,
      [story(url: 'file:///etc/hosts', content: '![x](https://example.com/a.png) [read](file:///etc/hosts)')],
      open: _itemId,
    );

    await tester.tap(find.text('file:///etc/hosts'));
    await tester.pumpAndSettle();

    expect(find.text('Open link?'), findsNothing);
    expect(find.text('![x](https://example.com/a.png) [read](file:///etc/hosts)'), findsOneWidget);
    expect(opened, isEmpty);
  });

  for (final style in SailThemeStyle.values) {
    testWidgets('a story whose text is its link shows the link once in the ${style.name} theme', (tester) async {
      const url = 'https://sidepot.example/live';
      await pumpWindow(
        tester,
        [story(url: url, content: url)],
        open: _itemId,
        style: style,
      );

      expect(find.text(url), findsOneWidget);
    });
  }

  testWidgets('the modern story keeps its comments and the comment form in one card, with no status bar', (
    tester,
  ) async {
    rpc.fakeMisc.comments = [
      Comment(itemId: 'c1', parentId: _itemId, body: 'Same here.', feeSats: Int64(12400)),
      Comment(itemId: 'c2', parentId: _itemId, body: 'Withdrawals next.', feeSats: Int64(20000), pending: true),
    ];
    await pumpWindow(
      tester,
      [
        story(
          reactions: [Reaction(emoji: '👍', feeSats: Int64(3513))],
        ),
      ],
      open: _itemId,
      style: SailThemeStyle.bitwindowV2,
    );

    final card = find.byType(SailCard);
    expect(find.descendant(of: card, matching: find.text('Withdrawals next.')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.byKey(const Key('coin_news_composer'))), findsOneWidget);
    expect(find.descendant(of: card, matching: commentButton), findsOneWidget);
    expect(find.textContaining('or more'), findsNothing);
    expect(find.textContaining('characters or less'), findsNothing);
    expect(find.text('${formatSatoshis(20000)} · Pending', findRichText: true), findsOneWidget);
    expect(find.widgetWithText(SailButton, 'Back'), findsOneWidget);
    expect(find.text('< Back'), findsNothing);

    await tester.tap(find.widgetWithText(SailButton, 'Add a reaction'));
    await tester.pumpAndSettle();
    expect(find.byType(ReactionDialog), findsOneWidget);
  });

  testWidgets('Back in the modern story goes to the feed', (tester) async {
    await pumpWindow(tester, [story()], open: _itemId, style: SailThemeStyle.bitwindowV2);

    await tester.tap(find.widgetWithText(SailButton, 'Back'));
    await tester.pumpAndSettle();

    expect(find.text('Broadcast…'), findsOneWidget);
    expect(find.text('Comments (0)'), findsNothing);
  });

  testWidgets('a story read while pending stays read after its block', (tester) async {
    final pending = story(itemId: '')..pending = true;
    await pumpWindow(tester, [pending]);

    await tester.tap(find.text('Drivechain upgrade successfully completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('< Back'));
    await tester.pumpAndSettle();

    readNews([story()]);
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.text('Drivechain upgrade successfully completed')).style!.color,
      colors(tester).textSecondary,
    );
  });

  testWidgets('a pending story opens its comments after its block', (tester) async {
    final pending = story(itemId: '')..pending = true;
    await pumpWindow(tester, [pending], open: '$_txid:0');

    expect(find.text('Comments open when the story is in a block.'), findsOneWidget);
    expect(commentButton, findsNothing);

    readNews([story()]);
    await tester.pumpAndSettle();

    expect(find.text('Comments open when the story is in a block.'), findsNothing);
    expect(commentButton, findsOneWidget);
  });
}
