import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

WalletMetadata _wallet(String id, String name) => WalletMetadata(
  id: id,
  name: name,
  gradient: WalletGradient(
    backgroundSvg: 'background_northern.svg',
    colors: const ['#f7931a', '#e85d04', '#9d0208'],
    stops: const [0, 0.5, 1],
    centerX: 0,
    centerY: 0,
    radius: 1.2,
    seed: 1,
  ),
  createdAt: DateTime(2026),
  lastUsed: DateTime(2026),
);

final String? _shotDir = Platform.environment['ACCOUNTS_SHOT_DIR'];

Future<void> _shot(WidgetTester tester, String name) async {
  final dir = _shotDir;
  if (dir == null) {
    return;
  }
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
  final view = tester.binding.renderViews.first;
  final dpr = tester.view.devicePixelRatio;
  await tester.runAsync(() async {
    final image = await (view.debugLayer! as OffsetLayer).toImage(Offset.zero & view.size * dpr, pixelRatio: 1 / dpr);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    if (_shotDir == null) {
      return;
    }
    for (final (family, file) in [
      ('Roboto', 'Inter'),
      (SailFonts.inter, 'Inter'),
      (SailFonts.specialGothic, 'SpecialGothic'),
      (SailFonts.mono, 'IBMPlexMono'),
    ]) {
      final loader = FontLoader(family);
      for (final weight in ['Regular', 'Medium', 'Bold']) {
        loader.addFont(rootBundle.load('packages/sail_ui/assets/fonts/$file-$weight.ttf'));
      }
      await loader.load();
    }
  });

  for (final light in [true, false]) {
    testWidgets('the menu lists each wallet with its line, total and Edit, light $light', (tester) async {
      await tester.binding.setSurfaceSize(const Size(700, 500));
      final picked = <String>[];
      final edited = <String>[];
      final wallets = [_wallet('a', 'Main'), _wallet('b', 'Cold'), _wallet('c', 'Watch')];
      final theme = light
          ? SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter, SailThemeStyle.bitwindowV2)
          : SailThemeData.darkTheme(SailColorScheme.orange, true, SailFontValues.inter, SailThemeStyle.bitwindowV2);
      await tester.pumpWidget(
        SailTheme(
          data: theme,
          child: MaterialApp(
            home: Scaffold(
              backgroundColor: theme.colors.background,
              body: Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    height: 32,
                    child: WalletDropdown(
                      currentWallet: wallets.first,
                      availableWallets: wallets,
                      onWalletSelected: picked.add,
                      onCreateWallet: () => picked.add('create'),
                      onEditWallet: (wallet) async => edited.add(wallet.id),
                      summaries: const {
                        'a': WalletMenuSummary(subtitle: 'Bitcoin and 2 sidechains', total: '1.27350000', unit: 'ECX'),
                        'b': WalletMenuSummary(subtitle: 'Bitcoin only', total: '0.50000000', unit: 'ECX'),
                        'c': WalletMenuSummary(subtitle: 'Watch-only · Bitcoin only'),
                      },
                      moreActions: [
                        WalletMenuAction(
                          icon: SailSVGAsset.arrowDown,
                          label: 'Import descriptor',
                          onSelected: () => picked.add('import'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(WalletDropdown));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _shot(tester, light ? 'built-E' : 'built-E-dark');

      expect(find.text('Bitcoin and 2 sidechains'), findsOneWidget);
      expect(find.text('Watch-only · Bitcoin only'), findsOneWidget);
      expect(find.text('1.27350000'), findsOneWidget);
      expect(find.text('Edit'), findsNWidgets(3));
      expect(find.text('Create new wallet'), findsOneWidget);
      expect(find.text('Import descriptor'), findsOneWidget);

      await tester.tap(find.text('Edit').at(1));
      await tester.pumpAndSettle();
      expect(edited, ['b']);

      await tester.tap(find.text('Import descriptor'));
      await tester.pumpAndSettle();
      expect(picked, ['import']);
    });
  }
}
