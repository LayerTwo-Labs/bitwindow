import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => GetIt.I.reset());
  final headline = 'W' * 64;

  /// Whether a Classic window [width] wide cuts a full headline in either Coin News card.
  Future<bool> cutsHeadline(WidgetTester tester, double width, double scale) async {
    await loadBundledFonts();
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpSailPage(
      ViewModelBuilder<FeeCoinNewsLargeViewModel>.reactive(
        viewModelBuilder: () => FeeCoinNewsLargeViewModel(),
        builder: (context, model, child) => Align(
          alignment: Alignment.topLeft,
          // The page keeps 5 px each side of the cards.
          child: SizedBox(width: width - 10, child: const FeeCoinNewsLargeView()),
        ),
      ),
      style: SailThemeStyle.classic,
    );
    await tester.binding.setSurfaceSize(Size(width, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    provider.topics = [
      Topic(id: Int64(1), topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true),
      Topic(id: Int64(2), topic: 'b1b1b1b1', name: 'Japan Weekly', confirmed: true),
    ];
    provider.news = [
      for (final topic in ['a1a1a1a1', 'b1b1b1b1'])
        CoinNews(
          topic: topic,
          headline: headline,
          feeSats: Int64(300000),
          // The widest time: a story of an earlier year.
          createTime: Timestamp.fromDateTime(DateTime(DateTime.now().year - 1, 12, 31, 23, 59)),
        ),
    ];
    provider.initialized = true;
    provider.notifyListeners();
    await tester.pumpAndSettle();

    final cells = find.text(headline);
    expect(cells, findsNWidgets(2));
    return cells.evaluate().any((cell) {
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.byWidget(cell.widget), matching: find.byType(RichText)).first,
      );
      return text.didExceedMaxLines || text.size.width + 0.5 < text.getMaxIntrinsicWidth(double.infinity);
    });
  }

  for (final scale in [1.0, 1.25, 1.5]) {
    testWidgets('Classic: the default window shows a full headline in both cards at ${scale}x text', (tester) async {
      expect(await cutsHeadline(tester, coinNewsWindowWidth(scale), scale), isFalse);
    });
  }

  testWidgets('Classic: a 1200 px window cuts a full headline', (tester) async {
    expect(await cutsHeadline(tester, 1200, 1), isTrue);
  });
}
