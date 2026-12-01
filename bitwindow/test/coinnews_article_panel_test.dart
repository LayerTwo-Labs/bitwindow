import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/news_cost.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

const _story = '0123456789abcdef01234567';

class _MiscAPI extends MockMiscAPI {
  List<Comment> comments = [];

  @override
  Future<ListCommentsResponse> listComments(String itemId) async => ListCommentsResponse(comments: comments);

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
  }) async => NewsFeeEstimate(vsize: 263, feeSatPerVbyte: 21, feeSats: 5544);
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
    await loadBundledFonts();
  });

  tearDown(() {
    SailStyleValues.phoneLayoutOverride = null;
    return GetIt.I.reset();
  });

  Future<void> openArticle(WidgetTester tester, {String headline = 'Headline'}) async {
    await tester.pumpSailPage(
      Builder(
        builder: (context) => Center(
          child: SailButton(
            label: 'Open',
            onPressed: () async => showCoinNewsArticle(
              context,
              CoinNews(headline: headline, content: 'Text', topic: 'a1a1a1a1', itemId: _story),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a story opens as a 380 px panel at the right edge and × closes it', (tester) async {
    await openArticle(tester);

    final panel = tester.getRect(find.byType(CoinNewsArticlePanel));
    expect(panel.width, 380);
    expect(panel.right, 1200 - SailStyleValues.padding12);
    expect(panel.height, 720 - 2 * SailStyleValues.padding12);
    expect(find.text('Close'), findsNothing);

    await tester.tap(find.byType(SailIconBoxButton));
    await tester.pumpAndSettle();
    expect(find.byType(CoinNewsArticlePanel), findsNothing);
  });

  testWidgets('a phone opens the story as a sheet over the full width', (tester) async {
    SailStyleValues.phoneLayoutOverride = true;
    await openArticle(tester);

    expect(tester.getSize(find.byType(CoinNewsArticlePanel)).width, greaterThan(1190));
  });

  testWidgets('the panel keeps the theme style of the app with the opposite brightness', (tester) async {
    await openArticle(tester);

    final app = SailTheme.of(tester.element(find.text('Open')));
    final panel = SailTheme.of(tester.element(find.text('Headline')));
    expect(panel.style, app.style);
    expect(panel.isLightMode(), !app.isLightMode());
  });

  testWidgets('the panel wraps a long headline', (tester) async {
    final headline = 'W' * 64;
    await openArticle(tester, headline: headline);

    expect(tester.getSize(find.text(headline)).height, greaterThan(40));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the panel shows all of a long comment', (tester) async {
    final body = 'A comment that does not fit on one line ' * 5;
    rpc.misc.comments = [Comment(itemId: 'c1', parentId: _story, author: '3f9ac21e7b00ffff', body: body)];
    await openArticle(tester);

    expect(tester.getSize(find.text(body)).height, greaterThan(3 * 13));
  });

  testWidgets('a deep thread stays inside the panel', (tester) async {
    rpc.misc.comments = [
      for (var i = 0; i < 30; i++)
        Comment(
          itemId: 'c$i',
          parentId: i == 0 ? _story : 'c${i - 1}',
          author: '3f9ac21e7b00ffff',
          body: 'Reply $i',
        ),
    ];
    await openArticle(tester);

    expect(tester.takeException(), isNull);
    final first = tester.getRect(find.text('Reply 0'));
    expect(tester.getRect(find.text('Reply 1')).left, first.left + SailStyleValues.padding16);
    final last = tester.getRect(find.text('Reply 29'));
    expect(last.left, first.left + 5 * SailStyleValues.padding16);
    expect(last.height, first.height, reason: 'the deepest reply does not wrap');
  });

  testWidgets('the first comment notice shows the fee, × backs out and Comment accepts', (tester) async {
    late BuildContext context;
    await tester.pumpSailPage(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );

    var answer = NewsCost.confirmFirstComment(context, body: 'Hello');
    await tester.pumpAndSettle();
    expect(find.text('≈ ${GetIt.I.get<FormatterProvider>().formatSats(5544)}'), findsOneWidget);
    expect(find.text('263 vB at 21.0 sat/vB'), findsOneWidget);
    expect(tester.getSize(find.textContaining('Commenting writes')).height, greaterThan(2 * 13));
    expect(find.text('Cancel'), findsNothing);
    await tester.tap(find.byType(SailIconBoxButton));
    await tester.pumpAndSettle();
    expect(await answer, isFalse);

    answer = NewsCost.confirmFirstComment(context, body: 'Hello');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SailButton, 'Comment'));
    await tester.pumpAndSettle();
    expect(await answer, isTrue);
  });
}
