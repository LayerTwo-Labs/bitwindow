import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

import 'modern_harness.dart';

final _theme = SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter);

Widget _view() => MessagingView(
  noun: 'BitName',
  resolveEncryptionKey: (input) => input == 'bo' ? 'enc1bo' : null,
  encrypt: ({required msg, required encryptionPubkey}) async => 'cipher:$encryptionPubkey:$msg',
  decrypt: ({required ciphertext, required encryptionPubkey}) async =>
      ciphertext == 'bad' ? throw Exception('no key') : 'plain:$encryptionPubkey:$ciphertext',
);

Widget _app() => MaterialApp(
  home: SailTheme(
    data: _theme,
    child: Scaffold(body: _view()),
  ),
);

void main() {
  testWidgets('Encrypt and Decrypt sit side by side with a 12 px gap', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app());

    final encrypt = find.widgetWithText(SailCard, 'Encrypt').first;
    final decrypt = find.widgetWithText(SailCard, 'Decrypt').first;
    expect(tester.getTopLeft(decrypt).dx - tester.getTopRight(encrypt).dx, SailStyleValues.padding12);
    expect(tester.getTopLeft(decrypt).dy, tester.getTopLeft(encrypt).dy);
  });

  testWidgets('the ciphertext shows in full under the Encrypt button', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app());

    await tester.enterText(find.byType(EditableText).at(0), 'bo');
    await tester.enterText(find.byType(EditableText).at(1), 'Meet me at block 980,000.');
    await tester.tap(find.widgetWithText(SailButton, 'Encrypt'));
    await tester.pumpAndSettle();

    expect(find.text('cipher:enc1bo:Meet me at block 980,000.'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('cipher:enc1bo:Meet me at block 980,000.')).dy,
      greaterThan(tester.getBottomLeft(find.widgetWithText(SailButton, 'Encrypt')).dy),
    );
  });

  testWidgets('a phone stacks Decrypt under Encrypt', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SailStyleValues.phoneLayoutOverride = true;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    await tester.pumpWidget(_app());

    expect(
      tester.getTopLeft(find.text('Decrypt a message using your pubkey')).dy,
      greaterThan(tester.getBottomLeft(find.widgetWithText(SailButton, 'Encrypt')).dy),
    );
  });

  group('Modern', () {
    setUpAll(loadModernFonts);

    Finder button(String label) => find.widgetWithText(ModernButton, label);

    testWidgets('encrypts for a known name, shows the ciphertext, and copies it', (tester) async {
      var backs = 0;
      final copied = watchClipboard(tester);
      await pumpModern(tester, _view(), shell: true, onBack: () async => backs++);

      await tester.enterText(find.byType(EditableText).at(0), 'bo');
      await tester.enterText(find.byType(EditableText).at(1), 'Meet at noon.');
      await tester.pump();
      expect(find.byKey(const ValueKey('known_Encrypt')), findsOneWidget);
      expect(find.byKey(const ValueKey('known_Decrypt')), findsNothing);
      await tester.tap(button('Encrypt'));
      await tester.pumpAndSettle();
      expect(find.text('cipher:enc1bo:Meet at noon.'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Copy'));
      await tester.pump();
      expect(copied.single, 'cipher:enc1bo:Meet at noon.');
      await tester.pumpAndSettle(const Duration(seconds: 5));

      await tester.tap(find.byKey(const ValueKey('modern_page_back')));
      expect(backs, 1);
    });

    testWidgets('decrypts with a raw pubkey, and shows an error', (tester) async {
      await pumpModern(tester, _view(), shell: true);
      await tester.enterText(find.byType(EditableText).at(3), 'aabb');
      await tester.tap(button('Decrypt'));
      await tester.pumpAndSettle();
      expect(find.text('Must enter a valid pubkey'), findsOneWidget);

      await tester.enterText(find.byType(EditableText).at(2), 'enc1raw');
      await tester.tap(button('Decrypt'));
      await tester.pumpAndSettle();
      expect(find.text('Must enter a valid pubkey'), findsNothing);
      expect(find.text('plain:enc1raw:aabb'), findsOneWidget);

      await tester.enterText(find.byType(EditableText).at(3), 'bad');
      await tester.tap(button('Decrypt'));
      await tester.pumpAndSettle();
      expect(find.text('No key'), findsOneWidget);
      expect(find.text('plain:enc1raw:aabb'), findsNothing);
    });

    for (final MapEntry(key: end, value: window) in modernWindows.entries) {
      testWidgets('fits a $end window', (tester) async {
        await pumpModern(
          tester,
          _view(),
          size: window.size,
          phone: window.phone,
          dark: window.dark,
          shell: true,
          onBack: () async {},
        );
        await tester.enterText(find.byType(EditableText).at(0), 'bo');
        await tester.enterText(find.byType(EditableText).at(1), 'Meet at noon.');
        await tester.tap(button('Encrypt'));
        await tester.pumpAndSettle();
        await modernShot('messaging_$end');
        expect(tester.takeException(), isNull);
      });
    }
  });
}
