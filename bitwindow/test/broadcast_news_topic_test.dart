import 'dart:async';

import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:bitwindow/widgets/headline_highlight_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _NewsAPI extends MockAPI {
  _NewsAPI() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _BroadcastAPI _misc = _BroadcastAPI();

  @override
  _BroadcastAPI get misc => _misc;
}

class _BroadcastAPI extends MockMiscAPI {
  final fees = <int?>[];
  final links = <String?>[];
  final estimated = <({String headline, String body, String url, int subtype, bool nsfw})>[];
  String? estimateError;
  String? broadcastError;
  Completer<void>? gate;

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
    estimated.add((headline: headline, body: body, url: url, subtype: subtype, nsfw: nsfw));
    if (estimateError case final error?) {
      throw BitwindowException(error);
    }
    final vsize = 150 + headline.length + body.length + url.length;
    return NewsFeeEstimate(vsize: vsize, feeSatPerVbyte: 21, feeSats: 21 * vsize);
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
    fees.add(feeSats);
    links.add(url);
    await gate?.future;
    if (broadcastError case final error?) {
      throw BitwindowException(error);
    }
    throw StateError('Test broadcast stopped');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _NewsAPI api;

  setUp(() async {
    await GetIt.I.reset();
    api = _NewsAPI();
    GetIt.I.registerSingleton<BitwindowRPC>(api);
    await registerTestDependencies();
  });

  tearDown(() => GetIt.I.reset());

  testWidgets('the dialog keeps its topic when a read gives new topic values', (tester) async {
    await loadBundledFonts();
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [
      Topic(id: Int64(1), topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true),
      Topic(id: Int64(9), topic: 'c0ffee01', name: 'QA Topic', confirmed: false),
    ];
    await tester.runAsync(() => GetIt.I.get<ClientSettings>().setValue(LastUsedTopicSetting(newValue: 'c0ffee01')));

    await tester.pumpSailPage(const SizedBox(width: 700, height: 700, child: BroadcastNewsView()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump();
    expect(find.text('QA Topic (pending)'), findsOneWidget);

    provider.topics = [
      Topic(id: Int64(1), topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true),
      Topic(id: Int64(4), topic: 'c0ffee01', name: 'QA Topic', confirmed: true),
    ];
    provider.notifyListeners();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('QA Topic'), findsOneWidget);
    expect(find.text('Select a topic'), findsNothing);
  });

  testWidgets('the topic list tells apart two topics with one name', (tester) async {
    await loadBundledFonts();
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [
      Topic(id: Int64(1), topic: 'f1f1f1f1', name: 'Outside Test', confirmed: true),
      Topic(id: Int64(2), topic: 'd1d1d1d1', name: 'Outside Test', confirmed: true),
    ];
    await tester.runAsync(() => GetIt.I.get<ClientSettings>().setValue(LastUsedTopicSetting(newValue: 'd1d1d1d1')));

    await tester.pumpSailPage(const SizedBox(width: 700, height: 700, child: BroadcastNewsView()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump();

    expect(find.text('d1d1d1d1 · Outside Test'), findsOneWidget);
    expect(find.text('Outside Test'), findsNothing);
  });

  testWidgets('a nonpositive or malformed fee stops the broadcast', (tester) async {
    await loadBundledFonts();
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'QA Topic', confirmed: true)];
    await tester.runAsync(() => GetIt.I.get<ClientSettings>().setValue(LastUsedTopicSetting(newValue: 'a1a1a1a1')));

    const viewport = ValueKey('broadcast viewport');
    await tester.pumpSailPage(const SizedBox(key: viewport, width: 700, height: 350, child: BroadcastNewsView()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    final message = find.byType(EditableText).first;
    final fee = find.byType(EditableText).last;
    final broadcast = find.widgetWithText(SailButton, 'Broadcast');
    tester.state<EditableTextState>(message).widget.controller.text = 'QA headline';
    await tester.pump();
    for (final invalid in ['0.000021009', 'abc', '0', '0.000000001', '-0.00002000']) {
      tester.state<EditableTextState>(fee).widget.controller.text = invalid;
      await tester.pump();
      await tester.ensureVisible(broadcast);
      await tester.pump();
      await tester.widget<SailButton>(broadcast).onPressed!();
      await tester.pump();
      final error = find.text('Enter a fee greater than zero. Use up to 8 decimal places.');
      expect(error, findsOneWidget, reason: 'Fee input: $invalid');
      expect(tester.getBottomLeft(error).dy, lessThanOrEqualTo(tester.getBottomLeft(find.byKey(viewport)).dy));
      expect(api.misc.fees, isEmpty);
    }

    for (final (input, expected) in [('0.00002001', 2001), ('', null)]) {
      tester.state<EditableTextState>(fee).widget.controller.text = input;
      await tester.pump();
      await tester.ensureVisible(broadcast);
      await tester.pump();
      await tester.widget<SailButton>(broadcast).onPressed!();
      await tester.pump();
      expect(api.misc.fees.last, expected);
    }
    expect(api.misc.fees, [2001, null]);
  });

  testWidgets('a typed comma in the fee is the decimal point', (tester) async {
    await loadBundledFonts();
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'QA Topic', confirmed: true)];
    await tester.runAsync(() => GetIt.I.get<ClientSettings>().setValue(LastUsedTopicSetting(newValue: 'a1a1a1a1')));

    await tester.pumpSailPage(const SizedBox(width: 700, height: 700, child: BroadcastNewsView()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    final fee = find.byType(EditableText).last;
    tester.state<EditableTextState>(find.byType(EditableText).first).widget.controller.text = 'QA headline';
    for (final key in '0,001'.split('')) {
      await tester.enterText(fee, tester.state<EditableTextState>(fee).widget.controller.text + key);
      await tester.pump();
    }
    expect(tester.state<EditableTextState>(fee).widget.controller.text, '0.001');

    final broadcast = find.widgetWithText(SailButton, 'Broadcast');
    await tester.ensureVisible(broadcast);
    await tester.pump();
    await tester.widget<SailButton>(broadcast).onPressed!();
    await tester.pump();
    expect(api.misc.fees, [100000]);
  });

  testWidgets('a headline of only white space cannot broadcast', (tester) async {
    await loadBundledFonts();
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'QA Topic', confirmed: true)];
    await tester.runAsync(() => GetIt.I.get<ClientSettings>().setValue(LastUsedTopicSetting(newValue: 'a1a1a1a1')));

    await tester.pumpSailPage(const SizedBox(width: 700, height: 700, child: BroadcastNewsView()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    final message = tester.state<EditableTextState>(find.byType(EditableText).first).widget.controller;
    final broadcast = find.widgetWithText(SailButton, 'Broadcast');
    for (final text in ['    ', ' \t \nBody']) {
      message.text = text;
      await tester.pump();
      expect(tester.widget<SailButton>(broadcast).disabled, isTrue, reason: 'Message: "$text"');
    }
    message.text = ' QA headline';
    await tester.pump();
    expect(tester.widget<SailButton>(broadcast).disabled, isFalse);
  });

  testWidgets('Modern: a link that is not a web link stops the broadcast', (tester) async {
    await loadBundledFonts();
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'QA Topic', confirmed: true)];
    await tester.runAsync(() => GetIt.I.get<ClientSettings>().setValue(LastUsedTopicSetting(newValue: 'a1a1a1a1')));

    await tester.pumpSailPage(
      const SizedBox(width: 700, height: 700, child: BroadcastNewsView()),
      style: SailThemeStyle.bitwindowV2,
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    final fields = find.byType(EditableText);
    final broadcast = find.widgetWithText(SailButton, 'Broadcast');
    tester.state<EditableTextState>(fields.at(0)).widget.controller.text = 'QA headline';
    for (final invalid in ['example.com/no-scheme', 'not a url %%', 'file:///etc/hosts']) {
      tester.state<EditableTextState>(fields.at(1)).widget.controller.text = invalid;
      await tester.pump();
      await tester.widget<SailButton>(broadcast).onPressed!();
      await tester.pump();
      expect(find.text('Enter a link that starts with http:// or https://.'), findsOneWidget, reason: invalid);
      expect(api.misc.links, isEmpty);
    }

    tester.state<EditableTextState>(fields.at(1)).widget.controller.text = ' https://example.com/story ';
    await tester.pump();
    await tester.widget<SailButton>(broadcast).onPressed!();
    await tester.pump();
    expect(api.misc.links, ['https://example.com/story']);
  });

  Future<void> pumpDialog(WidgetTester tester, {SailThemeStyle? style}) async {
    await loadBundledFonts();
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'QA Topic', confirmed: true)];
    await tester.runAsync(() => GetIt.I.get<ClientSettings>().setValue(LastUsedTopicSetting(newValue: 'a1a1a1a1')));
    await tester.pumpSailPage(const SizedBox(width: 700, height: 700, child: BroadcastNewsView()), style: style);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, Finder field, String text) async {
    tester.state<EditableTextState>(field).widget.controller.text = text;
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  testWidgets('Modern: the dialog shows the network fee of the story before the broadcast', (tester) async {
    await pumpDialog(tester, style: SailThemeStyle.bitwindowV2);
    expect(find.textContaining('Network fee'), findsNothing);

    await type(tester, find.byType(EditableText).first, 'QA headline\nThe body');
    expect(api.misc.estimated.last, (headline: 'QA headline', body: 'The body', url: '', subtype: 0, nsfw: false));
    final line = find.text('Network fee: ≈ 0.0000,3549 BTC  ·  169 vB at 21.0 sat/vB');
    expect(line, findsOneWidget);
    final broadcast = find.widgetWithText(SailButton, 'Broadcast');
    expect(tester.getBottomLeft(line).dy, lessThan(tester.getTopLeft(broadcast).dy));
    expect(api.misc.fees, isEmpty, reason: 'An estimate broadcasts nothing');

    await tester.tap(find.byType(SailCheckbox));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(api.misc.estimated.last.nsfw, isTrue);

    await type(tester, find.byType(EditableText).at(1), 'https://example.com');
    expect(api.misc.estimated.last.url, 'https://example.com');
    expect(find.text('Network fee: ≈ 0.0000,3948 BTC  ·  188 vB at 21.0 sat/vB'), findsOneWidget);
  });

  testWidgets('Classic: the dialog has no NSFW box, no link and no story kind, and the fee box reads Fee', (
    tester,
  ) async {
    await pumpDialog(tester, style: SailThemeStyle.classic);

    expect(find.byType(SailCheckbox), findsNothing);
    expect(find.text('NSFW'), findsNothing);
    expect(find.text('Link URL (optional)'), findsNothing);
    expect(find.byType(SailDropdownButton<int>), findsNothing);
    expect(find.widgetWithText(SailTextField, 'Fee'), findsOneWidget);
    expect(find.textContaining('(optional)'), findsNothing);

    await type(tester, find.byType(EditableText).first, 'QA headline\nThe body');
    expect(api.misc.estimated.last, (headline: 'QA headline', body: 'The body', url: '', subtype: 0, nsfw: false));
  });

  for (final scale in [1.0, 1.5]) {
    testWidgets('Classic: a full headline of the widest letter shows on one line at ${scale}x text', (tester) async {
      await loadBundledFonts();
      final provider = GetIt.I.get<NewsProvider>();
      await tester.runAsync(provider.fetch);
      provider.topics = [Topic(topic: 'a1a1a1a1', name: 'QA Topic', confirmed: true)];
      tester.view.physicalSize = const Size(1200, 700);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpSailPage(
        Builder(
          builder: (context) => SailButton(label: 'Open', onPressed: () async => displayBroadcastNewsDialog(context)),
        ),
        style: SailThemeStyle.classic,
      );
      await tester.tap(find.text('Open'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      final field = tester.state<EditableTextState>(find.byType(EditableText).first);
      field.widget.controller.text = 'W' * headlineMaxBytes;
      await tester.pump();
      await tester.pump();

      final boxes = field.renderEditable.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: headlineMaxBytes),
      );
      expect({for (final box in boxes) box.top.round()}, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the network fee shows in the unit of the fee field', (tester) async {
    await tester.runAsync(() => GetIt.I<SettingsProvider>().updateBitcoinUnit(BitcoinUnit.sats));
    addTearDown(() => GetIt.I<SettingsProvider>().updateBitcoinUnit(BitcoinUnit.btc));
    await pumpDialog(tester);

    await type(tester, find.byType(EditableText).first, 'QA headline\nThe body');
    expect(find.text('Network fee: ≈ ${formatSatoshis(3549)}  ·  169 vB at 21.0 sat/vB'), findsOneWidget);
    final suffix = tester.widget<SailTextField>(find.widgetWithText(SailTextField, 'Fee')).suffixWidget;
    expect(find.descendant(of: find.byWidget(suffix!), matching: find.text(BitcoinUnit.sats.symbol)), findsOneWidget);
  });

  testWidgets('a fee in the field replaces the estimate', (tester) async {
    await pumpDialog(tester);
    await type(tester, find.byType(EditableText).first, 'QA headline');
    expect(find.textContaining('Network fee'), findsOneWidget);
    final reads = api.misc.estimated.length;

    await type(tester, find.byType(EditableText).last, '0.00005');
    expect(find.textContaining('Network fee'), findsNothing);
    expect(api.misc.estimated, hasLength(reads));

    await type(tester, find.byType(EditableText).last, '');
    expect(find.textContaining('Network fee'), findsOneWidget);
  });

  testWidgets('the dialog gives the reason when the wallet has no fee for the story', (tester) async {
    await pumpDialog(tester);
    api.misc.estimateError = 'could not estimate news fee: insufficient funds';
    await type(tester, find.byType(EditableText).first, 'QA headline');
    expect(find.text('Could not estimate news fee: insufficient funds'), findsOneWidget);
    expect(find.textContaining('Network fee'), findsNothing);

    api.misc.estimateError = null;
    await type(tester, find.byType(EditableText).first, 'QA headline 2');
    expect(find.textContaining('Could not estimate'), findsNothing);
    expect(find.textContaining('Network fee'), findsOneWidget);
  });

  testWidgets('a failed broadcast gives the reason of the server one time', (tester) async {
    await pumpDialog(tester);
    await type(tester, find.byType(EditableText).first, 'QA too expensive story');
    api.misc.broadcastError = 'could not broadcast news: insufficient funds: need 100000000000 sats';

    await tester.widget<SailButton>(find.widgetWithText(SailButton, 'Broadcast')).onPressed!();
    await tester.pump();

    expect(find.text('Could not broadcast news: insufficient funds: need 100000000000 sats'), findsOneWidget);
    expect(find.textContaining('BitwindowException'), findsNothing);
  });

  testWidgets('a failed broadcast with a failed estimate shows one error', (tester) async {
    await pumpDialog(tester);
    const reason = 'Bitcoin Core does not answer. Make sure it runs, then try again.';
    api.misc.estimateError = 'could not estimate news fee: $reason';
    api.misc.broadcastError = 'could not broadcast news: $reason';
    await type(tester, find.byType(EditableText).first, 'QA node off story');
    expect(find.text('Could not estimate news fee: $reason'), findsOneWidget);

    await tester.widget<SailButton>(find.widgetWithText(SailButton, 'Broadcast')).onPressed!();
    await tester.pump();

    expect(find.text('Could not broadcast news: $reason'), findsOneWidget);
    expect(find.textContaining(reason), findsOneWidget);
  });

  testWidgets('only the last input sets the fee line', (tester) async {
    await pumpDialog(tester);
    final message = tester.state<EditableTextState>(find.byType(EditableText).first).widget.controller;
    message.text = 'A';
    await tester.pump(const Duration(milliseconds: 100));
    message.text = 'A longer headline';
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(api.misc.estimated.map((e) => e.headline), ['A longer headline']);
  });

  testWidgets('a changed story does not keep the fee of the old story', (tester) async {
    await pumpDialog(tester);
    await type(tester, find.byType(EditableText).first, 'QA headline');
    expect(find.text('Network fee: ≈ 0.0000,3381 BTC  ·  161 vB at 21.0 sat/vB'), findsOneWidget);

    tester.state<EditableTextState>(find.byType(EditableText).first).widget.controller.text =
        'QA headline\n${'A long body. ' * 40}';
    await tester.pump();
    expect(find.textContaining('Network fee'), findsNothing);
    expect(find.text('Checking the fee…'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Checking the fee…'), findsNothing);
    expect(find.textContaining('Network fee'), findsOneWidget);
    expect(find.text('Network fee: ≈ 0.0000,3381 BTC  ·  161 vB at 21.0 sat/vB'), findsNothing);
  });

  testWidgets('the dialog with the fee line fits a 1024x700 window', (tester) async {
    await pumpDialog(tester);
    await type(tester, find.byType(EditableText).first, 'QA headline');
    expect(find.textContaining('Network fee'), findsOneWidget);

    final content = find.descendant(of: find.byType(BroadcastNewsView), matching: find.byType(SailColumn)).first;
    // The window leaves 582 px for the content of the dialog.
    expect(tester.getSize(content).height, lessThanOrEqualTo(570));
  });

  testWidgets('Broadcast spans the width of the fields', (tester) async {
    await pumpDialog(tester);
    final broadcast = tester.getRect(find.widgetWithText(SailButton, 'Broadcast'));
    final message = tester.getRect(find.byType(HeadlineHighlightTextField));
    expect(broadcast.left, closeTo(message.left, 1));
    expect(broadcast.right, closeTo(message.right, 1));
    expect(find.widgetWithText(SailButton, 'Help'), findsNothing);
  });

  testWidgets('Help is in the "…" menu in the head of the dialog', (tester) async {
    await loadBundledFonts();
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'QA Topic', confirmed: true)];
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpSailPage(
      Builder(
        builder: (context) => SailButton(label: 'Open', onPressed: () async => displayBroadcastNewsDialog(context)),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await settle();

    final menu = find.descendant(of: find.byType(Dialog), matching: find.byType(SailRowMenuButton));
    expect(menu, findsOneWidget);
    await tester.tap(menu);
    await settle();
    await tester.tap(find.text('Help'));
    await settle();

    expect(find.text('News Help'), findsOneWidget);
  });

  testWidgets('a broadcast that fails after the dialog closes shows its reason in a notification', (tester) async {
    await loadBundledFonts();
    if (!GetIt.I.isRegistered<NotificationProvider>()) {
      GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
    }
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'QA Topic', confirmed: true)];
    await tester.runAsync(() => GetIt.I.get<ClientSettings>().setValue(LastUsedTopicSetting(newValue: 'a1a1a1a1')));
    api.misc.broadcastError = 'fee exceeds maximum configured by user';
    api.misc.gate = Completer<void>();

    await tester.pumpSailPage(const SizedBox(width: 700, height: 700, child: BroadcastNewsView()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    tester.state<EditableTextState>(find.byType(EditableText).first).widget.controller.text = 'QA headline';
    await tester.pump();

    final send = tester.widget<SailButton>(find.widgetWithText(SailButton, 'Broadcast')).onPressed!();
    await tester.pump();
    await tester.pumpSailPage(const SizedBox());
    api.misc.gate!.complete();
    await expectLater(send, completes);

    final bell = GetIt.I.get<NotificationProvider>().history;
    expect(bell.map((n) => (n.title, n.content, n.dialogType)), [
      ('News send failed', 'Fee exceeds maximum configured by user', DialogType.error),
    ]);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a broadcast that fails in the open dialog shows its reason only in the dialog', (tester) async {
    await loadBundledFonts();
    if (!GetIt.I.isRegistered<NotificationProvider>()) {
      GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
    }
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [Topic(topic: 'a1a1a1a1', name: 'QA Topic', confirmed: true)];
    await tester.runAsync(() => GetIt.I.get<ClientSettings>().setValue(LastUsedTopicSetting(newValue: 'a1a1a1a1')));
    api.misc.broadcastError = 'fee exceeds maximum configured by user';

    await tester.pumpSailPage(const SizedBox(width: 700, height: 700, child: BroadcastNewsView()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    tester.state<EditableTextState>(find.byType(EditableText).first).widget.controller.text = 'QA headline';
    await tester.pump();
    await tester.widget<SailButton>(find.widgetWithText(SailButton, 'Broadcast')).onPressed!();
    await tester.pump();

    expect(find.text('Fee exceeds maximum configured by user'), findsOneWidget);
    expect(GetIt.I.get<NotificationProvider>().history, isEmpty);
  });
}
