import 'package:bitwindow/sidechains/sidepot/sidepot_module.dart';
import 'package:bitwindow/widgets/homepage_widget_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the sidepot homepage has no quote bar, and the bitwindow homepage keeps it', () {
    final sidepot = SidepotModule();
    expect(sidepot.widgetCatalog, isNot(contains('quote_bar')));
    expect(sidepot.defaultHomepageWidgets, isNot(contains('quote_bar')));
    expect(HomepageWidgetCatalog.getCatalogMap(), contains('quote_bar'));
  });
}
