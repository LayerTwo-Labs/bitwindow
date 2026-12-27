import 'package:bitwindow/widgets/coinnews_window.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

const _reason = 'could not estimate news fee: Bitcoin Core does not answer. Make sure it runs, then try again.';

class _MiscAPI extends MockMiscAPI {
  final reacted = <int>[];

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
  }) async => throw BitwindowException(_reason);

  @override
  Future<ReactNewsResponse> reactNews(String parentId, String emoji, {required int feeSats}) async {
    reacted.add(feeSats);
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
  });

  tearDown(() => GetIt.I.reset());

  testWidgets('send with no fee after a failed estimate keeps the reason of the estimate', (tester) async {
    await loadBundledFonts();
    final story = CoinNews(
      headline: 'QA story',
      topic: 'a1a1a1a1',
      itemId: '0123456789abcdef01234567',
      feeSats: Int64(500),
    );
    await tester.pumpClassicPage(
      Center(
        child: ReactionForm(story: story, emoji: '👍', onClose: () {}, onSent: () async {}),
      ),
    );
    await tester.pump();
    expect(
      find.text('Could not estimate news fee: Bitcoin Core does not answer. Make sure it runs, then try again.'),
      findsOneWidget,
    );

    await tester.widget<SailButton>(find.widgetWithText(SailButton, 'Send')).onPressed!();
    await tester.pump();

    expect(
      find.text('Could not estimate news fee: Bitcoin Core does not answer. Make sure it runs, then try again.'),
      findsOneWidget,
    );
    expect(find.text('The fee must be more than zero.'), findsNothing);
    expect(rpc.fakeMisc.reacted, isEmpty);

    tester.state<EditableTextState>(find.byType(EditableText)).widget.controller.text = '0';
    await tester.pump();
    await tester.widget<SailButton>(find.widgetWithText(SailButton, 'Send')).onPressed!();
    await tester.pump();

    expect(find.text('The fee must be more than zero.'), findsOneWidget);
    expect(rpc.fakeMisc.reacted, isEmpty);
  });

  testWidgets('the labels of the form show in full', (tester) async {
    await loadBundledFonts();
    final story = CoinNews(headline: 'QA story', topic: 'a1a1a1a1', itemId: '0123456789abcdef01234567');
    await tester.pumpClassicPage(
      Center(
        child: ReactionForm(story: story, emoji: '👍', onClose: () {}, onSent: () async {}),
      ),
    );
    await tester.pump();

    for (final label in ['Fee']) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(label), matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: label);
    }
  });
}
