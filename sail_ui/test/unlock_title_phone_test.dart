import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/pages/unlock_wallet_page.dart' show BootTitle;
import 'package:sail_ui/sail_ui.dart' hide BootTitle;

Widget _title(SailThemeStyle style) {
  return SailTheme(
    data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, style),
    child: const Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 358,
          child: BootTitle(
            title: 'Decrypt Your Wallet',
            subtitle: 'Your wallet is encrypted. Please enter your password to unlock it.',
          ),
        ),
      ),
    ),
  );
}

double _fontSize(WidgetTester tester) => tester.widget<Text>(find.text('Decrypt Your Wallet')).style!.fontSize!;

void main() {
  tearDown(() => SailStyleValues.phoneLayoutOverride = null);

  for (final style in SailThemeStyle.values) {
    for (final phone in [true, false]) {
      testWidgets('the decrypt title is 24 px on a ${phone ? 'phone' : 'desktop'} in ${style.name}', (tester) async {
        SailStyleValues.phoneLayoutOverride = phone;
        await tester.pumpWidget(_title(style));

        expect(_fontSize(tester), 24);
      });
    }
  }
}
