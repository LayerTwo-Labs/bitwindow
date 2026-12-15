import 'package:flutter_test/flutter_test.dart';
import 'package:zside/routing/router.dart';
import 'package:zside/zside_module.dart';

void main() {
  test('the transfer page has a tab', () {
    final routes = ZSideModule().tabs.map((tab) => tab.route.routeName);

    expect(routes, contains(ZSideTransferTabRoute.name));
  });

  test('the homepage puts the cards at the right of the tables', () {
    expect(ZSideModule().homepageCardsRight, isTrue);
  });

  test('the header does not hide the balance card, which splits the shielded and transparent coins', () {
    expect(ZSideModule().headerCovers, isEmpty);
  });
}
