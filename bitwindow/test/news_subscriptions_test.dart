import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/news_topics.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

const overflowDays = '999999999999999999999999';
const topicId = 'ba042001';

class RecordingMisc extends MockMiscAPI {
  final sent = <(String, int)>[];
  final priced = <(String, int)>[];
  bool failTopics = false;
  bool failNews = false;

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
    expect(action, NewsAction.NEWS_ACTION_TOPIC);
    priced.add((topicName, retentionDays));
    if (topicName == 'No Fee Topic') {
      throw BitwindowException('insufficient funds');
    }
    final vsize = 140 + topicName.length;
    return NewsFeeEstimate(vsize: vsize, feeSatPerVbyte: 21, feeSats: 21 * vsize);
  }

  final chain = [
    Topic(topic: 'a1a1a1a1', name: 'Saved Topic', confirmed: true, retentionDays: 7),
    Topic(topic: 'a3a3a3a3', name: 'Waiting Topic'),
    Topic(topic: 'c3c3c3c3', name: 'Other Topic', confirmed: true),
  ];
  final subscribed = {'a1a1a1a1', 'a3a3a3a3'};
  final subscriptions = <(String, bool)>[];
  bool failSubscribe = false;

  @override
  Future<List<Topic>> listTopics() async {
    if (failTopics) {
      throw StateError('Topics unavailable');
    }
    return [
      for (final topic in chain)
        if (subscribed.contains(topic.topic)) topic.deepCopy()..subscribed = true,
    ];
  }

  @override
  Future<List<Topic>> listChainTopics() async {
    if (failTopics) {
      throw StateError('Topics unavailable');
    }
    return [for (final topic in chain) topic.deepCopy()..subscribed = subscribed.contains(topic.topic)];
  }

  @override
  Future<void> setTopicSubscribed(String topic, bool subscribed) async {
    if (failSubscribe) {
      throw BitwindowException('could not leave topic $topic: database is locked');
    }
    subscriptions.add((topic, subscribed));
    subscribed ? this.subscribed.add(topic) : this.subscribed.remove(topic);
  }

  @override
  Future<ListCoinNewsResponse> listCoinNews() async {
    if (failNews) {
      throw StateError('News unavailable');
    }
    return ListCoinNewsResponse();
  }

  @override
  Future<CreateTopicResponse> createTopic(String topic, String name, {int retentionDays = 7}) async {
    if (name == 'Refused Topic' || name == 'Japan Weekly') {
      throw StateError('title cannot be longer than 64 bytes');
    }
    sent.add((topic, retentionDays));
    return CreateTopicResponse(txid: 'ab' * 32);
  }
}

class TopicAPI extends MockAPI {
  final _misc = RecordingMisc();

  @override
  RecordingMisc get misc => _misc;

  TopicAPI() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);
}

Finder rowMenu() => find.descendant(of: find.byType(SailTable), matching: find.byType(SailRowMenuButton));

/// Opens the "…" menu of the first table row and taps [item].
Future<void> tapRowMenu(WidgetTester tester, String item) async {
  await tester.tap(rowMenu().first);
  await tester.pump(kDoubleTapTimeout);
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
}

Finder button(String label) =>
    find.byWidgetPredicate((widget) => widget is SailButton && widget.label == label).hitTestable();

/// Pumps until a dialog shows. The button that opened it spins until it closes.
Future<void> openDialog(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Pumps past the toast of a finished action.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => GetIt.I.reset());

  Future<RecordingMisc> open(WidgetTester tester) async {
    final api = TopicAPI();
    GetIt.I.registerSingleton<BitwindowRPC>(api);
    await tester.pumpClassicPage(const SizedBox(width: 700, child: ManageNewsSubscriptionsView()));
    await tester.pumpAndSettle();
    return api.misc;
  }

  testWidgets('Your Topics shows a failed topic read and keeps the last list', (tester) async {
    final api = await open(tester);
    final provider = GetIt.I<NewsProvider>();
    expect(find.text('Saved Topic'), findsOneWidget);
    api.failTopics = true;
    await provider.fetch();
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not read the topics'), findsOneWidget);
    expect(find.text('Saved Topic'), findsOneWidget);

    api.failTopics = false;
    api.failNews = true;
    await provider.fetch();
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not read the topics'), findsNothing);
    expect(find.text('Saved Topic'), findsOneWidget);
  });

  testWidgets('Your Topics shows how long each topic keeps its stories', (tester) async {
    await open(tester);

    expect(find.text('Retention'), findsOneWidget);
    expect(find.text('7 days'), findsOneWidget);
    expect(find.text('Forever'), findsOneWidget);
  });

  test('a retention of 0 keeps stories forever', () {
    expect(retentionText(0), 'Forever');
    expect(retentionText(1), '1 day');
    expect(retentionText(7), '7 days');
  });

  testWidgets('Your Topics shows Pending in the readable orange of the theme', (tester) async {
    await open(tester);

    final pending = tester.widget<SailTableCell>(
      find.byWidgetPredicate((widget) => widget is SailTableCell && widget.value == 'Pending'),
    );
    final colors = SailTheme.of(tester.element(find.text('Pending'))).colors;
    expect(pending.textColor, colors.orange);
    expect(pending.textColor, isNot(colors.orangeLight));
  });

  testWidgets('Create Topic rejects invalid retention text', (tester) async {
    final api = await open(tester);
    await tester.tap(find.text('Create Topic'));
    await tester.pumpAndSettle();
    final fields = find.byType(EditableText).hitTestable();
    await tester.enterText(fields.at(0), 'Test Topic');
    await tester.enterText(fields.at(1), topicId);
    await tester.enterText(fields.at(2), 'seven');
    await tester.pump();
    await tester.tap(button('Create Topic'));
    await tester.pumpAndSettle();

    expect(api.sent, isEmpty);
    expect(find.textContaining('Retention days must be between 0 and 255'), findsOneWidget);
  });

  testWidgets('Subscribe rejects a retention value too large to parse', (tester) async {
    final api = await open(tester);
    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).hitTestable(), '$overflowDays{$topicId}Test Topic');
    await tester.pump();
    await tester.tap(button('Add'));
    await settle(tester);

    expect(api.sent, isEmpty);
    expect(find.textContaining('The URL must have the format'), findsOneWidget);
  });

  testWidgets('Import rejects invalid retention and keeps the valid topic', (tester) async {
    final api = await open(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': '$overflowDays{$topicId}Invalid Topic\n0{ba042002}Valid Topic'};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(button('Import'));
    await openDialog(tester);
    await tester.tap(button('Create 1 Topic'));
    await settle(tester);

    expect(api.sent, [('ba042002', 0)]);
  });

  testWidgets('Subscribe shows a failed topic read', (tester) async {
    final api = await open(tester);
    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();
    api.failTopics = true;
    await GetIt.I<NewsProvider>().fetch();
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not read the topics').hitTestable(), findsOneWidget);
  });

  testWidgets('Import subscribes to a topic on the chain with a long name', (tester) async {
    final api = await open(tester);
    api.chain.add(Topic(topic: 'e1e1e1e1', name: 'A name of more than twenty characters', confirmed: true));
    await GetIt.I<NewsProvider>().fetch();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {
          'text':
              '7{e1e1e1e1}A name of more than twenty characters\n7{ba042002}A new name of more than twenty characters',
        };
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(button('Import'));
    await settle(tester);

    expect(api.subscriptions, [('e1e1e1e1', true)]);
    expect(api.sent, isEmpty);
    expect(find.textContaining('Name must be 20 characters or less'), findsOneWidget);
  });

  testWidgets('Import shows why a topic failed', (tester) async {
    final api = await open(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': '7{ba042003}Refused Topic\n0{ba042002}Valid Topic'};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(button('Import'));
    await openDialog(tester);
    await tester.tap(button('Create 2 Topics'));
    await settle(tester);

    expect(api.sent, [('ba042002', 0)]);
    expect(
      find.text('Failed to import 1 line.\nLine 1 (ba042003): Bad state: title cannot be longer than 64 bytes'),
      findsOneWidget,
    );
  });

  Future<void> typeUrl(WidgetTester tester, String url) async {
    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).hitTestable(), url);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  testWidgets('Subscribe to a topic in Your Topics sends nothing and says so', (tester) async {
    final api = await open(tester);
    await typeUrl(tester, '7{A1A1A1A1}Other Name');

    expect(find.text('Saved Topic (a1a1a1a1) is already in Your Topics. It costs nothing.'), findsOneWidget);
    expect(tester.widget<SailButton>(button('Add')).onPressed, isNull);
    expect(api.priced, isEmpty);
    expect(find.textContaining('already exists'), findsNothing);
  });

  testWidgets('Subscribe to a topic that is not on the chain shows the fee before Add', (tester) async {
    final api = await open(tester);
    await typeUrl(tester, '3{$topicId}QA Daily');

    expect(api.priced, [('QA Daily', 3)]);
    expect(api.sent, isEmpty);
    expect(
      find.text(
        'No topic $topicId is on the chain. Add creates it.  Network fee: ≈ 0.0000,3108 BTC  ·  148 vB at 21.0 sat/vB',
      ),
      findsOneWidget,
    );

    await tester.tap(button('Add'));
    await settle(tester);
    expect(api.sent, [(topicId, 3)]);
  });

  testWidgets('Subscribe uses the Create Topic rules for the name', (tester) async {
    final api = await open(tester);
    await typeUrl(tester, '7{$topicId}A name of more than twenty characters');
    await tester.tap(button('Add'));
    await settle(tester);

    expect(api.sent, isEmpty);
    expect(api.priced, isEmpty);
    expect(find.textContaining('Name must be 20 characters or less'), findsOneWidget);
  });

  testWidgets('Create Topic shows why the fields are not valid before the press', (tester) async {
    final api = await open(tester);
    await tester.tap(find.text('Create Topic'));
    await tester.pumpAndSettle();
    final fields = find.byType(EditableText).hitTestable();
    Future<void> type(int field, String text) async {
      await tester.enterText(fields.at(field), text);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }

    expect(find.byType(SailInlineError), findsNothing);
    await type(1, 'a1b2c3');
    expect(find.text('Header bytes must be exactly 8 hex characters'), findsOneWidget);
    expect(tester.widget<SailButton>(button('Create Topic')).onPressed, isNotNull);

    await type(1, topicId);
    expect(find.text('Enter a name'), findsOneWidget);
    await type(2, '300');
    await type(0, 'A name of more than twenty characters');
    expect(find.text('Name must be 20 characters or less'), findsOneWidget);
    await type(0, 'QA Topic');
    expect(find.textContaining('Retention days must be between 0 and 255'), findsOneWidget);
    expect(api.priced, isEmpty);

    await tester.tap(button('Create Topic'));
    await settle(tester);
    expect(api.sent, isEmpty);

    await type(2, '7');
    expect(find.byType(SailInlineError), findsNothing);
    expect(api.priced, [('QA Topic', 7)]);
  });

  for (final (url, error) in [
    ('7{a1b2}Bad', 'The URL must have the format {days}{identifier}Name.'),
    ('7{$topicId}A name of more than twenty characters', 'Name must be 20 characters or less'),
    ('300{$topicId}QA Days', 'Retention days must be between 0 and 255 (0 = infinite)'),
  ]) {
    testWidgets('Subscribe shows why $url is not valid before Add', (tester) async {
      final api = await open(tester);
      await typeUrl(tester, url);

      expect(find.text(error), findsOneWidget);
      expect(api.priced, isEmpty);
      expect(api.sent, isEmpty);
    });
  }

  testWidgets('Subscribe to a topic on the chain with a long name shows no name error', (tester) async {
    final api = await open(tester);
    api.chain.add(Topic(topic: 'e1e1e1e1', name: 'A name of more than twenty characters', confirmed: true));
    await GetIt.I<NewsProvider>().fetch();
    await typeUrl(tester, '7{e1e1e1e1}A name of more than twenty characters');

    expect(find.byType(SailInlineError), findsNothing);
    expect(find.textContaining('is on the chain. Add subscribes to it at no cost.'), findsOneWidget);
  });

  testWidgets('Create Topic shows the fee of the topic under the button', (tester) async {
    final api = await open(tester);
    await tester.tap(find.text('Create Topic'));
    await tester.pumpAndSettle();
    final fields = find.byType(EditableText).hitTestable();
    await tester.enterText(fields.at(0), 'Nyheter æøå');
    await tester.enterText(fields.at(1), topicId);
    await tester.enterText(fields.at(2), '0');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(api.priced.last, ('Nyheter æøå', 0));
    expect(find.text('Network fee: ≈ 0.0000,3171 BTC  ·  151 vB at 21.0 sat/vB'), findsOneWidget);
    expect(api.sent, isEmpty);
  });

  testWidgets('Create Topic with a name of 17 emoji gives the byte limit, not the character limit', (tester) async {
    final api = await open(tester);
    await tester.tap(find.text('Create Topic'));
    await tester.pumpAndSettle();
    final fields = find.byType(EditableText).hitTestable();
    await tester.enterText(fields.at(0), '😀' * 17);
    await tester.enterText(fields.at(1), topicId);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await tester.tap(button('Create Topic'));
    await settle(tester);

    expect(api.sent, isEmpty);
    expect(api.priced, isEmpty);
    expect(
      find.text('Name must be 64 bytes or less. It is 68 bytes now. An emoji takes 4 bytes or more.'),
      findsOneWidget,
    );
    expect(find.textContaining('characters or less'), findsNothing);
  });

  test('topicError gives the character limit and the byte limit apart', () {
    String? error(String name) => topicError(topic: topicId, name: name, retentionDays: 7);

    expect(error('a' * 20), isNull);
    expect(error('😀' * 16), isNull);
    expect(error('a' * 21), 'Name must be 20 characters or less');
    expect(error('🇳🇴' * 9), 'Name must be 64 bytes or less. It is 72 bytes now. An emoji takes 4 bytes or more.');
  });

  for (final (id, line) in [
    ('A1A1A1A1', 'Saved Topic (a1a1a1a1) is already in Your Topics. It costs nothing.'),
    ('c3c3c3c3', 'Other Topic (c3c3c3c3) is on the chain. Subscribe to it on the Subscribe tab at no cost.'),
  ]) {
    testWidgets('Create Topic with the identifier $id of a known topic shows no fee and sends nothing', (tester) async {
      final api = await open(tester);
      await tester.tap(find.text('Create Topic'));
      await tester.pumpAndSettle();
      final fields = find.byType(EditableText).hitTestable();
      await tester.enterText(fields.at(0), 'Copy Topic');
      await tester.enterText(fields.at(1), id);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text(line), findsOneWidget);
      expect(find.textContaining('Network fee'), findsNothing);
      expect(api.priced, isEmpty);
      expect(tester.widget<SailButton>(find.widgetWithText(SailButton, 'Create Topic')).onPressed, isNull);
      expect(api.sent, isEmpty);
    });
  }

  testWidgets('Import lists the new topics with their fees and sends nothing on Cancel', (tester) async {
    final api = await open(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': '5{e5e5e5e5}QA Imported\n7{a1a1a1a1}Saved Topic'};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(button('Import'));
    await openDialog(tester);

    expect(find.text('Create 1 Topic?'), findsOneWidget);
    expect(find.text('QA Imported (e5e5e5e5), 5 days  ·  ≈ 0.0000,3171 BTC'), findsOneWidget);
    expect(find.text('Network fee: ≈ 0.0000,3171 BTC. 1 topic is already in Your Topics.'), findsOneWidget);

    await tester.tap(button('Cancel'));
    await settle(tester);
    expect(api.sent, isEmpty);
    expect(find.textContaining('Imported'), findsNothing);
  });

  testWidgets('Restore Defaults asks first and shows a failed create', (tester) async {
    final api = await open(tester);
    await tester.tap(find.byType(SailRowMenuButton).first);
    await settle(tester);
    expect(find.text('Export'), findsOneWidget);
    await tester.tap(find.text('Restore Defaults'));
    await openDialog(tester);

    expect(find.textContaining('Japan Weekly (a2a2a2a2), 7 days'), findsOneWidget);
    await tester.tap(button('Create 1 Topic'));
    await settle(tester);

    expect(api.sent, isEmpty);
    expect(
      find.text(
        'Failed to restore 1 default topic.\nJapan Weekly (a2a2a2a2): Bad state: title cannot be longer than 64 bytes',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Import shows an unknown total when a topic has no fee', (tester) async {
    await open(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': '5{e5e5e5e5}QA Imported\n5{e6e6e6e6}No Fee Topic'};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(button('Import'));
    await openDialog(tester);

    expect(find.text('No Fee Topic (e6e6e6e6): Insufficient funds'), findsOneWidget);
    expect(find.text('Network fee: unknown.'), findsOneWidget);
    await tester.tap(button('Cancel'));
    await settle(tester);
  });
  testWidgets('Your Topics lists only subscribed topics and Leave removes one', (tester) async {
    final api = await open(tester);
    expect(find.text('Saved Topic'), findsOneWidget);
    expect(find.text('Other Topic'), findsNothing);

    await tapRowMenu(tester, 'Leave');
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();

    expect(api.subscriptions, [('a1a1a1a1', false)]);
    expect(api.sent, isEmpty);
    expect(find.text('Saved Topic'), findsNothing);
    expect(find.text('Waiting Topic'), findsOneWidget);
    expect(GetIt.I<NewsProvider>().topics.map((t) => t.topic), ['a3a3a3a3']);
  });

  testWidgets('Leave shows why it failed and keeps the topic', (tester) async {
    final api = await open(tester);
    api.failSubscribe = true;

    await tapRowMenu(tester, 'Leave');
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();

    expect(
      find.text('Could not leave topic a1a1a1a1: database is locked'),
      findsOneWidget,
    );
    expect(find.text('Saved Topic'), findsOneWidget);
  });

  testWidgets('Subscribe adds a topic on the chain at no cost', (tester) async {
    final api = await open(tester);
    await typeUrl(tester, '7{C3C3C3C3}Other Topic');

    expect(find.text('Other Topic (c3c3c3c3) is on the chain. Add subscribes to it at no cost.'), findsOneWidget);
    expect(api.priced, isEmpty);

    await tester.tap(button('Add'));
    await settle(tester);

    expect(api.subscriptions, [('c3c3c3c3', true)]);
    expect(api.sent, isEmpty);
    expect(GetIt.I<NewsProvider>().topics.map((t) => t.topic), contains('c3c3c3c3'));
    expect(find.text('Other Topics on the Chain:'), findsNothing);
  });

  testWidgets('Subscribe lists the other topics on the chain, each with Subscribe in its menu', (tester) async {
    final api = await open(tester);
    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();

    expect(find.text('Other Topics on the Chain:'), findsOneWidget);
    expect(find.text('Other Topic'), findsOneWidget);
    expect(find.text('Saved Topic'), findsNothing);

    expect(button('Subscribe'), findsNothing);
    await tapRowMenu(tester, 'Subscribe');
    await settle(tester);

    expect(api.subscriptions, [('c3c3c3c3', true)]);
    expect(api.sent, isEmpty);
    expect(find.text('Other Topics on the Chain:'), findsNothing);
  });

  testWidgets('Import subscribes to a topic on the chain and creates only the new one', (tester) async {
    final api = await open(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': '7{c3c3c3c3}Other Topic\n5{e5e5e5e5}QA Imported'};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(button('Import'));
    await openDialog(tester);

    expect(find.text('Create 1 Topic?'), findsOneWidget);
    expect(find.text('Other Topic (c3c3c3c3) is on the chain. It costs nothing.'), findsOneWidget);
    await tester.tap(button('Create 1 Topic'));
    await settle(tester);

    expect(api.subscriptions, [('c3c3c3c3', true)]);
    expect(api.sent, [('e5e5e5e5', 5)]);
  });

  testWidgets('Import of topics on the chain asks nothing', (tester) async {
    final api = await open(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': '7{c3c3c3c3}Other Topic'};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(button('Import'));
    await settle(tester);

    expect(find.textContaining('Create 1'), findsNothing);
    expect(api.subscriptions, [('c3c3c3c3', true)]);
    expect(api.priced, isEmpty);
    expect(api.sent, isEmpty);
  });

  testWidgets('Import lists the free topics and refused lines before it pays, and Cancel adds nothing', (tester) async {
    final api = await open(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {
          'text': 'not a topic\n5{e5e5e5e5}QA Imported\n\n7{c3c3c3c3}Other Topic\n3{e6e6e6e6}A new name that is much too long',
        };
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(button('Import'));
    await openDialog(tester);

    expect(find.text('Create 1 Topic?'), findsOneWidget);
    expect(find.text('Other Topic (c3c3c3c3) is on the chain. It costs nothing.'), findsOneWidget);
    expect(find.text('Line 1: The URL must have the format {days}{identifier}Name.'), findsOneWidget);
    expect(find.text('Line 5 (e6e6e6e6): Name must be 20 characters or less'), findsOneWidget);

    await tester.tap(button('Cancel'));
    await settle(tester);
    expect(api.subscriptions, isEmpty);
    expect(api.sent, isEmpty);
  });

  testWidgets('Import of a pasted paragraph names the lines and keeps the topics in view', (tester) async {
    await open(tester);
    final paragraph = List.filled(12, 'A paragraph from a web page, not a topic line.').join(' ');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': '$paragraph\n$paragraph\nbad three\nbad four\nbad five'};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.tap(button('Import'));
    await settle(tester);

    expect(
      find.text(
        [
          'Failed to import 5 lines.',
          'Line 1: The URL must have the format {days}{identifier}Name.',
          'Line 2: The URL must have the format {days}{identifier}Name.',
          'Line 3: The URL must have the format {days}{identifier}Name.',
          '2 more lines failed.',
        ].join('\n'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('A paragraph from a web page'), findsNothing);
    expect(find.text('Saved Topic').hitTestable(), findsOneWidget);
  });

  test('TopicImport counts each topic one time and numbers each line of the text', () {
    final chain = {'c3c3c3c3': Topic(topic: 'c3c3c3c3', name: 'Other Topic')};
    final import = TopicImport.fromText(
      '7{A1A1A1A1}Saved\n\n7{c3c3c3c3}Other\n7{e5e5e5e5}New\n7{e5e5e5e5}New again\n7{a1a1a1a1}Saved again\nbad',
      listed: (topic) => topic == 'a1a1a1a1',
      onChain: (topic) => chain[topic],
    );

    expect(import.listed, 1);
    expect(import.free.map((f) => (f.where, f.topic.topic)), [('Line 3 (c3c3c3c3)', 'c3c3c3c3')]);
    expect(import.toCreate.map((t) => (t.where, t.line.name)), [('Line 4 (e5e5e5e5)', 'New')]);
    expect(import.refused.map(refusedLineText), ['Line 7: The URL must have the format {days}{identifier}Name.']);
  });
}
