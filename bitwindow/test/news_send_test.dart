import 'dart:async';

import 'package:bitwindow/widgets/coinnews_window.dart';
import 'package:bitwindow/widgets/news_send.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _MiscAPI extends MockMiscAPI {
  final reacted = <int>[];
  final gate = Completer<void>();
  String? reactError;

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
  }) async => NewsFeeEstimate(vsize: 143, feeSatPerVbyte: 21, feeSats: 3003);

  @override
  Future<ReactNewsResponse> reactNews(String parentId, String emoji, {required int feeSats}) async {
    reacted.add(feeSats);
    await gate.future;
    if (reactError case final error?) {
      throw BitwindowException(error);
    }
    return ReactNewsResponse();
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
    if (!GetIt.I.isRegistered<NotificationProvider>()) {
      GetIt.I.registerSingleton<NotificationProvider>(NotificationProvider());
    }
  });

  tearDown(() => GetIt.I.reset());

  List<(String, String, DialogType)> bell() =>
      GetIt.I.get<NotificationProvider>().history.map((n) => (n.title, n.content, n.dialogType)).toList();

  group('sendNews', () {
    test('a failure after the screen closed goes to a notification and rethrows', () async {
      await expectLater(
        sendNews<void>(
          () async => throw BitwindowException('not enough coins'),
          shown: () => false,
          done: 'Comment posted',
        ),
        throwsA(isA<BitwindowException>()),
      );
      expect(bell(), [('News send failed', 'Not enough coins', DialogType.error)]);
    });

    test('a failure on an open screen stays on that screen', () async {
      await expectLater(
        sendNews<void>(
          () async => throw BitwindowException('not enough coins'),
          shown: () => true,
        ),
        throwsA(isA<BitwindowException>()),
      );
      expect(bell(), isEmpty);
    });

    test('a success after the screen closed goes to a notification', () async {
      final result = await sendNews(
        () async => 'txid',
        shown: () => false,
        done: 'Comment posted',
        detail: 'A comment',
      );
      expect(result, 'txid');
      expect(bell(), [('Comment posted', 'A comment', DialogType.success)]);
    });

    test('a success on an open screen, or with no done title, gives no notification', () async {
      await sendNews(() async {}, shown: () => true, done: 'Comment posted');
      await sendNews(() async {}, shown: () => false);
      expect(bell(), isEmpty);
    });
  });

  group('reaction dialog', () {
    final story = CoinNews(
      headline: 'QA story',
      topic: 'a1a1a1a1',
      itemId: '0123456789abcdef01234567',
      feeSats: Int64(500),
    );

    late Future<void> send;

    Future<void> sendThenCancel(WidgetTester tester) async {
      await loadBundledFonts();
      await tester.pumpSailPage(
        Builder(
          builder: (context) => Center(
            child: SailButton(
              label: 'Open',
              onPressed: () async => showDialog<void>(
                context: context,
                builder: (_) => ReactionDialog(story: story, emoji: '🔥'),
              ),
            ),
          ),
        ),
      );
      unawaited(tester.widget<SailButton>(find.widgetWithText(SailButton, 'Open')).onPressed!());
      await tester.pumpAndSettle();
      expect(find.byType(ReactionDialog), findsOneWidget);

      send = tester.widget<SailButton>(find.widgetWithText(SailButton, 'Send')).onPressed!();
      await tester.pump();
      await tester.widget<SailButton>(find.widgetWithText(SailButton, 'Cancel')).onPressed!();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ReactionDialog), findsNothing);
    }

    testWidgets('a reaction that goes out after Cancel shows that it was sent', (tester) async {
      await sendThenCancel(tester);
      rpc.fakeMisc.gate.complete();
      await tester.runAsync(() => send);

      expect(rpc.fakeMisc.reacted, [3003]);
      expect(bell(), [('Reaction sent', '🔥 ${formatSatoshis(3003)} on "QA story"', DialogType.success)]);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a reaction that fails after Cancel shows the reason', (tester) async {
      await sendThenCancel(tester);
      rpc.fakeMisc.reactError = 'fee exceeds maximum configured by user';
      rpc.fakeMisc.gate.complete();
      await tester.runAsync(() => send);

      expect(bell(), [('News send failed', 'Fee exceeds maximum configured by user', DialogType.error)]);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
