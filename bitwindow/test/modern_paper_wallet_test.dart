import 'dart:async';

import 'package:bitwindow/dialogs/paper_wallet_dialog.dart';
import 'package:bitwindow/widgets/modern_paper_wallet.dart';
import 'package:bitwindow/widgets/modern_private_key.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'test_utils.dart';

const _address = '1BgGZ9tcN4rm9KBzDn7KprQz87SZ26SAMH';
const _wif = 'KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn';

class _Utils extends MockUtilsAPI {
  Object? error;
  int calls = 0;
  Completer<void>? wait;
  CreatePaperWalletPdfRequest? pdfRequest;

  @override
  Future<GeneratePaperWalletResponse> generatePaperWallet() async {
    calls++;
    await wait?.future;
    if (error case final error?) {
      throw error;
    }
    return GeneratePaperWalletResponse(publicAddress: _address, privateKeyWif: _wif);
  }

  @override
  Future<List<int>> createPaperWalletPdf(CreatePaperWalletPdfRequest request) async {
    pdfRequest = request;
    throw Exception('printer is off');
  }
}

class _Bitwindow extends MockAPI {
  _Bitwindow() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final _utils = _Utils();

  @override
  _Utils get utils => _utils;
}

void main() {
  late _Utils utils;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    final bitwindow = _Bitwindow();
    utils = bitwindow.utils;
    if (GetIt.I.isRegistered<BitwindowRPC>()) {
      GetIt.I.unregister<BitwindowRPC>();
    }
    GetIt.I.registerSingleton<BitwindowRPC>(bitwindow);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
  }) async {
    await pumpModern(
      tester,
      QtPageInsets(
        insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
        child: QtPage(
          child: ModernToolPage(
            title: 'More',
            children: (context) => [
              Builder(
                builder: (context) => ModernButton('Open', onPressed: () => showPaperWallet(context)),
              ),
            ],
          ),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    await tap(tester, find.text('Open'));
  }

  bool saveEnabled(WidgetTester tester) =>
      tester.widget<ModernButton>(find.widgetWithText(ModernButton, 'Save PDF')).onPressed != null;

  testWidgets('the panel hides the private key until the user shows it', (tester) async {
    await show(tester);

    expect(find.byType(PaperWalletDialog), findsNothing);
    expect(find.byKey(const ValueKey('paper_wallet_panel')), findsOneWidget);
    expect(find.text(paperWalletWarning), findsOneWidget);
    expect(find.text(hiddenKey), findsOneWidget);
    expect(tester.widget<ModernQr>(find.byType(ModernQr)).data, _address);

    await tap(tester, find.byKey(const ValueKey('paper_wallet_show')));
    expect(tester.widget<ModernQr>(find.byType(ModernQr)).data, _wif);
    expect(find.text(paperWalletKeyWarning), findsOneWidget);
    await modernShot('paper_key');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rows copy the address and the key', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await show(tester);
    await tap(tester, find.text('Address'));
    await tap(tester, find.text(hiddenKey));
    expect(copied, [_address, _wif]);
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('no action works while the keys generate', (tester) async {
    utils.wait = Completer();
    await show(tester);

    expect(find.text('Generating secure keypair...'), findsOneWidget);
    expect(saveEnabled(tester), isFalse);
    await tap(tester, find.byKey(const ValueKey('paper_wallet_new')));
    await tap(tester, find.byKey(const ValueKey('paper_wallet_show')));
    expect(utils.calls, 1);
    expect(find.byType(PrivateKeyPanel), findsNothing);

    utils.wait!.complete();
    await settle(tester);
    expect(saveEnabled(tester), isTrue);
  });

  testWidgets('a failed new pair drops the old one and shows why', (tester) async {
    await show(tester);
    utils.error = Exception('bitwindowd is not running');
    await tap(tester, find.byKey(const ValueKey('paper_wallet_new')));

    expect(utils.calls, 2);
    expect(find.textContaining('Could not generate a key: '), findsOneWidget);
    expect(find.text(hiddenKey), findsNothing);
    expect(saveEnabled(tester), isFalse);
    await modernShot('paper_error');
    expect(tester.takeException(), isNull);

    utils.error = null;
    await tap(tester, find.byKey(const ValueKey('paper_wallet_new')));
    expect(find.textContaining('Could not generate a key: '), findsNothing);
    expect(saveEnabled(tester), isTrue);
  });

  testWidgets('Save PDF sends both keys, and shows why it failed', (tester) async {
    await show(tester);
    await tap(tester, find.text('Save PDF'));

    expect(utils.pdfRequest!.publicAddress, _address);
    expect(utils.pdfRequest!.privateKeyWif, _wif);
    expect(utils.pdfRequest!.privateKeyQr.modules, isNotEmpty);
    expect(find.textContaining('Could not print the paper wallet: '), findsOneWidget);
    expect(saveEnabled(tester), isTrue);
  });

  for (final (name, size, phone) in [
    ('desktop', const Size(1256, 900), false),
    ('wide', const Size(1920, 1080), false),
    ('narrow', const Size(760, 900), false),
    ('phone', const Size(390, 844), true),
  ]) {
    testWidgets('$name shows the paper wallet with no overflow', (tester) async {
      await show(tester, size: size, phone: phone, dark: name == 'narrow');
      expect(find.byKey(const ValueKey('paper_wallet_panel')), findsOneWidget);
      await modernShot('paper_$name');
      expect(tester.takeException(), isNull);
    });
  }
}
