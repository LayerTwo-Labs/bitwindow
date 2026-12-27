import 'dart:io';

import 'package:bitwindow/pages/learn_page.dart';
import 'package:bitwindow/pages/merchants/chain_merchants_dialog.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/providers/content_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_learn.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/widgets/core/cover_image.dart';

import 'modern_harness.dart';
import 'modern_page.dart';
import 'test_utils.dart';

class _Content extends ChangeNotifier implements ContentProvider {
  @override
  List<ArticleGroup> groups;

  _Content(this.groups);

  @override
  Future<void> load() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallet extends FakeWallet {
  @override
  bool get isWalletUnlocked => true;
}

void main() {
  late String? url;
  late List<ArticleGroup> articles;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    url = null;
    openUrlProcessRunner = (_, arguments) async {
      url = arguments.last;
      return ProcessResult(1, 0, '', '');
    };
    addTearDown(() => openUrlProcessRunner = Process.run);
  });

  Future<void> show(
    WidgetTester tester, {
    Widget page = const ModernLearnPage(),
    Size size = modernDesktop,
    bool phone = false,
    bool dark = false,
  }) async {
    articles = (await tester.runAsync(() => ContentProvider().loadArticleGroups()))!;
    GetIt.I.registerSingleton<ContentProvider>(_Content(articles));
    await pumpModernPage(tester, page, size: size, phone: phone, dark: dark);
    LearnPage.openSubtab(LearnPage.learnSubtabLabel);
    await settleModern(tester);
    await tester.runAsync(() async {
      for (final element in find.byType(CoverImage).evaluate()) {
        await precacheImage((element.widget as CoverImage).image, element);
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settleModern(tester);
  }

  testWidgets('each group shows its articles, and an article opens beside the list', (tester) async {
    await show(tester);
    for (final group in articles) {
      expect(find.text(group.title, skipOffstage: false), findsOneWidget);
    }
    final article = articles.first.articles.first;
    await tapModern(tester, find.widgetWithText(ModernRow, article.title));
    expect(find.byType(ArticleBody), findsOneWidget);
    expect(find.text(articles.first.title, skipOffstage: false), findsNWidgets(2));
    await tapModern(tester, find.byKey(const ValueKey('modern_panel_close')));
    expect(find.byType(ArticleBody), findsNothing);
  });

  testWidgets('the tools open their pages', (tester) async {
    GetIt.I
      ..unregister<WalletReaderProvider>()
      ..registerSingleton<WalletReaderProvider>(_Wallet())
      ..registerSingleton<AppRouter>(AppRouter())
      ..registerSingleton<ChainRail>(ChainRail());
    await show(tester, page: const LearnPage());
    await tester.scrollUntilVisible(find.text('Decode Transaction'), 200, scrollable: find.byType(Scrollable).first);
    await tapModern(tester, find.text('Decode Transaction'));
    expect(WalletPage.pendingSubtab, 'Decode Transaction');
    await tapModern(tester, find.text('Converter'));
    expect(find.text('Learn'), findsNothing);
  });

  testWidgets('a merchant opens in the browser', (tester) async {
    await pumpModernPage(
      tester,
      Builder(builder: (context) => ModernButton('Open', onPressed: () => showChainMerchants(context))),
    );
    await tapModern(tester, find.text('Open'));
    for (final merchant in ChainMerchantsDialog.merchants) {
      expect(find.text(merchant.description), findsOneWidget);
    }
    await modernShot('learn-merchants');
    await tapModern(tester, find.text('River'));
    expect(url, 'https://river.com');
  });

  for (final MapEntry(key: name, value: look) in modernLooks.entries) {
    testWidgets('picture $name', (tester) async {
      await show(tester, size: look.size, phone: look.phone, dark: look.dark);
      await modernShot('learn-$name');
      expect(tester.takeException(), isNull);
      await tapModern(tester, find.byType(ModernRow).first);
      await modernShot('learn-$name-panel');
      expect(tester.takeException(), isNull);
    });
  }
}
