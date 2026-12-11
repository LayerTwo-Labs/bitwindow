import 'package:bitwindow/widgets/bar_price.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/providers/price_provider.dart';

class _Price extends ChangeNotifier implements PriceProvider {
  @override
  double? usdPrice;

  void set(double? price) {
    usdPrice = price;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _host(SailThemeStyle style) => MaterialApp(
  home: SailTheme(
    data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style),
    child: const Scaffold(body: BarPrice()),
  ),
);

void main() {
  late _Price price;

  setUp(() async {
    await GetIt.I.reset();
    price = _Price();
    GetIt.I.registerSingleton<PriceProvider>(price);
  });

  tearDown(() => GetIt.I.reset());

  testWidgets('the Modern theme shows the price', (tester) async {
    price.usdPrice = 18.21;
    await tester.pumpWidget(_host(SailThemeStyle.bitwindowV2));

    expect(find.text(r'BTC $18.21'), findsOneWidget);
  });

  testWidgets('the Classic theme shows no price', (tester) async {
    price.usdPrice = 18.21;
    await tester.pumpWidget(_host(SailThemeStyle.classic));

    expect(find.textContaining(r'$'), findsNothing);
  });

  testWidgets('the price shows when the first read arrives', (tester) async {
    await tester.pumpWidget(_host(SailThemeStyle.bitwindowV2));
    expect(find.textContaining(r'$'), findsNothing);

    price.set(97000);
    await tester.pump();

    expect(find.text(r'BTC $97 000'), findsOneWidget);
  });
}
