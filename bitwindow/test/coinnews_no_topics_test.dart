import 'dart:async';

import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

class _MiscAPI extends MockMiscAPI {
  List<Topic> served = [];
  Completer<void>? gate;
  bool fail = false;

  @override
  Future<List<Topic>> listTopics() async {
    await gate?.future;
    if (fail) {
      throw BitwindowException('the node does not answer');
    }
    return served;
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

  final usWeekly = Topic(topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true);
  final japanWeekly = Topic(topic: 'a2a2a2a2', name: 'Japan Weekly', confirmed: true);

  late _API rpc;

  setUp(() async {
    await GetIt.I.reset();
    rpc = _API();
    GetIt.I.registerSingleton<BitwindowRPC>(rpc);
    await registerTestDependencies();
  });

  tearDown(() => GetIt.I.reset());

  SailButton button(WidgetTester tester, String label) =>
      tester.widget<SailButton>(find.widgetWithText(SailButton, label));

  Future<NewsProvider> pumpRead(WidgetTester tester, Widget child) async {
    await loadBundledFonts();
    final provider = GetIt.I.get<NewsProvider>();
    await tester.runAsync(provider.fetch);
    await tester.pumpClassicPage(child);
    await tester.pumpAndSettle();
    return provider;
  }

  Future<void> serve(WidgetTester tester, NewsProvider provider, List<Topic> topics) async {
    rpc.misc.served = topics;
    await tester.runAsync(provider.fetch);
    await tester.pumpAndSettle();
  }

  Widget feeLarge() => ViewModelBuilder<FeeCoinNewsLargeViewModel>.reactive(
    viewModelBuilder: () => FeeCoinNewsLargeViewModel(),
    builder: (context, model, child) => const FeeCoinNewsLargeView(),
  );

  group('NewsProvider', () {
    test('it has no topics and loads before the first read', () async {
      rpc.misc.gate = Completer<void>();
      final provider = NewsProvider();
      addTearDown(provider.dispose);
      await pumpEventQueue();

      expect(provider.topics, isEmpty);
      expect(provider.loading, isTrue);
      expect(provider.noTopics, isFalse);

      rpc.misc.gate!.complete();
      await pumpEventQueue();
      expect(provider.loading, isFalse);
      expect(provider.noTopics, isTrue);
    });

    test('a failed first read does not say that there are no topics', () async {
      rpc.misc.fail = true;
      final provider = NewsProvider();
      addTearDown(provider.dispose);
      await pumpEventQueue();

      expect(provider.topics, isEmpty);
      expect(provider.noTopics, isFalse);
      expect(provider.topicReadError, isNotNull);
    });
  });

  testWidgets('with no topics the large card shows no picker, no table and one Manage Topics', (tester) async {
    final provider = await pumpRead(tester, feeLarge());

    expect(find.text('No News Topics'), findsNWidgets(2));
    expect(find.text('Manage Topics'), findsOneWidget);
    expect(find.byType(SailDropdownButton<String>), findsNothing);
    expect(find.byType(FeeCoinNewsTable), findsNothing);
    expect(button(tester, 'Broadcast News').onPressed, isNull);

    await serve(tester, provider, [usWeekly, japanWeekly]);
    expect(find.text('No News Topics'), findsNothing);
    expect(find.byType(SailDropdownButton<String>), findsNWidgets(2));
    expect(find.byType(FeeCoinNewsTable), findsNWidgets(2));
    expect(button(tester, 'Broadcast News').onPressed, isNotNull);
  });

  testWidgets('with no topics the small card shows Manage Topics and no broadcast', (tester) async {
    await pumpRead(
      tester,
      ViewModelBuilder<FeeCoinNewsViewModel>.reactive(
        viewModelBuilder: () => FeeCoinNewsViewModel(),
        builder: (context, model, child) => const FeeCoinNewsView(),
      ),
    );

    expect(find.text('Manage Topics'), findsOneWidget);
    expect(button(tester, 'Broadcast').onPressed, isNull);
  });

  testWidgets('with no topics the Hacker cards show Manage Topics and no broadcast', (tester) async {
    await pumpRead(
      tester,
      ViewModelBuilder<CoinNewsViewModel>.reactive(
        viewModelBuilder: () => CoinNewsViewModel(),
        builder: (context, model, child) => const CoinNewsView(),
      ),
    );
    expect(find.text('Manage Topics'), findsOneWidget);
    expect(find.byType(SailMultiSelectDropdown), findsNothing);
    expect(button(tester, 'Broadcast').onPressed, isNull);

    await tester.pumpClassicPage(
      ViewModelBuilder<CoinNewsLargeViewModel>.reactive(
        viewModelBuilder: () => CoinNewsLargeViewModel(),
        builder: (context, model, child) => const CoinNewsLargeView(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No News Topics'), findsNWidgets(2));
    expect(find.text('Manage Topics'), findsOneWidget);
    expect(find.text('Nothing Here Yet'), findsNothing);
  });

  testWidgets('Manage Topics opens the subscriptions', (tester) async {
    await pumpRead(tester, feeLarge());

    await tester.tap(find.text('Manage Topics'));
    await tester.pumpAndSettle();
    expect(find.text('Manage News Subscriptions'), findsOneWidget);
  });

  testWidgets('the broadcast dialog with no topics selects the topic of a later read', (tester) async {
    final provider = await pumpRead(tester, const BroadcastNewsView());

    expect(find.text('No News Topics'), findsOneWidget);
    expect(find.text('Manage Topics'), findsOneWidget);
    expect(find.text('Select a Topic'), findsNothing);

    await serve(tester, provider, [usWeekly]);
    expect(find.text('No News Topics'), findsNothing);
    expect(find.text('US Weekly'), findsOneWidget);
  });

  testWidgets('the broadcast dialog keeps its topic empty when that topic goes away', (tester) async {
    rpc.misc.served = [usWeekly, japanWeekly];
    final provider = await pumpRead(tester, const BroadcastNewsView(topic: 'a2a2a2a2'));
    expect(find.text('Japan Weekly'), findsOneWidget);

    await serve(tester, provider, [usWeekly]);
    expect(find.text('Select a topic'), findsOneWidget);
  });
}
