import 'dart:async';

import 'package:bitwindow/providers/check_provider.dart';
import 'package:bitwindow/widgets/modern_checks.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' show PreviewSendResponse;

import 'modern_harness.dart';
import 'modern_wallet_fakes.dart';
import 'test_utils.dart';

const _wif = 'cVt4o7BGAig1UXywgGSmARhxMdzP5qvQsxKkSsc1XEkw3tDTQFpy';

Cheque _check(
  int id, {
  String address = ownAddress,
  int sats = 5000000,
  int? funded,
  int onCheck = 0,
  int cashed = 0,
  String swept = '',
  String wif = _wif,
}) => Cheque(
  id: Int64(id),
  address: address,
  expectedAmountSats: Int64(sats),
  actualAmountSats: funded == null ? null : Int64(funded),
  funded: funded != null && funded >= sats,
  fundedTxids: funded == null ? null : ['ab' * 32],
  onCheckSats: Int64(onCheck),
  cashedSats: Int64(cashed),
  sweptTxid: swept.isEmpty ? null : swept,
  privateKeyWif: onCheck > 0 ? wif : null,
  createdAt: Timestamp.fromDateTime(DateTime(2026, 12, 12, 9, 14)),
);

class _Checks extends ChangeNotifier implements CheckProvider {
  @override
  List<Cheque> checks = [
    _check(1, sats: 1000000),
    _check(2, sats: 2000000, funded: 500000, onCheck: 500000, address: rentAddress, wif: 'partly-funded-key'),
    _check(3, funded: 5000000, onCheck: 5000000),
    _check(4, sats: 1000000, funded: 1000000, cashed: 1000000, swept: 'cd' * 32, address: rentAddress),
  ];

  @override
  String? modelError;
  @override
  bool isLoading = false;

  Completer<void>? holdRead;
  String? failure;
  final calls = <String>[];

  void _fail() {
    if (failure case final failure?) {
      throw Exception(failure);
    }
  }

  @override
  Future<void> fetch() async => await holdRead?.future;

  @override
  Future<Cheque> getCheck(int id) async =>
      checks.firstWhere((check) => check.id.toInt() == id, orElse: () => throw Exception('cheque not found'));

  @override
  Future<Cheque> createCheck(int sats) async {
    calls.add('create $sats');
    _fail();
    final check = _check(9, sats: sats);
    checks = [check, ...checks];
    notifyListeners();
    return check;
  }

  @override
  Future<FundQuote> quoteFunding(Cheque check) async => FundQuote(
    walletId: 'w1',
    address: check.address,
    amountSats: checkMissingSats(check),
    feeRateSatPerVbyte: 1,
    preview: PreviewSendResponse(feeSats: Int64(141)),
  );

  @override
  Future<String> fundCheck(FundQuote quote) async {
    calls.add('fund ${quote.amountSats}');
    _fail();
    return 'cd' * 32;
  }

  @override
  Future<SweepQuote> quoteSweep(String wif) async {
    calls.add('quote $wif');
    final onKey = checks.where((check) => check.privateKeyWif == wif).firstOrNull?.onCheckSats.toInt() ?? 0;
    return SweepQuote(
      privateKeyWif: wif,
      destinationAddress: ownAddress,
      preview: SweepPreview(
        address: ownAddress,
        addressKind: SweepAddressKind.values.first,
        amountSats: onKey,
        outputCount: 1,
        feeSatPerVbyte: 1,
        feeSats: 110,
        receiveSats: onKey == 0 ? 0 : onKey - 110,
      ),
    );
  }

  @override
  Future<SweepChequeResult> sweepCheck(SweepQuote quote) async {
    calls.add('sweep ${quote.privateKeyWif}');
    _fail();
    return SweepChequeResult(txid: 'ef' * 32, amountSats: 5000000, receiveSats: 4999890);
  }

  @override
  Future<void> deleteCheck(int id) async {
    calls.add('delete $id');
    checks = [
      for (final check in checks)
        if (check.id.toInt() != id) check,
    ];
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conf extends FakeConf {
  @override
  String get ecashEsploraUrl => '';

  @override
  String get ecashExplorerHost => '';
}

void main() {
  late _Checks checks;
  final copied = <String>[];

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    registerWalletFakes();
    checks = _Checks();
    GetIt.I
      ..unregister<BitcoinConfProvider>()
      ..registerSingleton<BitcoinConfProvider>(_Conf())
      ..registerSingleton<CheckProvider>(checks);
    copied.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return call.method == 'Clipboard.getData' ? {'text': _wif} : null;
      },
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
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
        child: ModernBack(
          onBack: () async {},
          child: const QtPage(child: ChecksView()),
        ),
      ),
      size: size,
      phone: phone,
      dark: dark,
    );
    await settle(tester);
  }

  Finder key(String value) => find.byKey(ValueKey(value));
  Finder main(String label) => find.widgetWithText(ModernButton, label);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  /// Lets the notices and the clipboard timer end.
  Future<void> finish(WidgetTester tester) => tester.pump(const Duration(seconds: 61));

  testWidgets('a funded check hides its key until the user shows it', (tester) async {
    await show(tester);
    await tap(tester, key('check_3'));
    expect(main('Sweep to Wallet'), findsOneWidget);
    expect(find.bySemanticsLabel(_wif), findsNothing);
    await modernShot('checks');

    await tap(tester, key('check_show_key'));
    expect(key('private_key_panel'), findsOneWidget);
    expect(find.textContaining('Share this private key with the recipient'), findsOneWidget);
    await modernShot('check_key');
    await tap(tester, main('Copy'));
    expect(copied, [_wif]);
    await finish(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sweep shows its numbers, sends the key and closes', (tester) async {
    await show(tester);
    await tap(tester, key('check_3'));
    expect(find.text('0.0499,9890 ECX'), findsOneWidget);

    checks.failure = 'no peers';
    await tap(tester, main('Sweep to Wallet'));
    expect(find.textContaining('Failed to sweep check'), findsOneWidget);

    checks.failure = null;
    await tap(tester, main('Sweep to Wallet'));
    await tap(tester, main('Sweep to Wallet'));
    expect(checks.calls.last, 'sweep $_wif');
    expect(key('check_panel'), findsNothing);
    await finish(tester);
  });

  testWidgets('an unfunded check shows its code and takes a payment', (tester) async {
    await show(tester);
    await tap(tester, key('check_1'));
    expect(find.byType(ModernQr), findsOneWidget);
    expect(find.text('0.0100,0141 ECX'), findsOneWidget);
    await modernShot('check_unfunded');

    await tap(tester, main('Fund with Wallet'));
    expect(checks.calls, ['fund 1000000']);
    expect(key('check_panel'), findsNothing);
    await finish(tester);
  });

  testWidgets('a partly funded check takes the rest in a step', (tester) async {
    await show(tester);
    await tap(tester, key('check_2'));
    expect(main('Sweep to Wallet'), findsOneWidget);
    expect(find.text('0.0049,9890 ECX'), findsOneWidget);
    await modernShot('check_partly');
    await tap(tester, key('check_fund_rest'));
    await modernShot('check_fund_rest');
    await tap(tester, main('Fund the Rest with Wallet'));
    expect(checks.calls.last, 'fund 1500000');
    expect(key('check_panel'), findsNothing);
    await finish(tester);
  });

  testWidgets('a swept check has no key and no main button', (tester) async {
    await show(tester);
    await tap(tester, key('check_4'));
    expect(find.byType(ModernButton), findsNothing);
    expect(key('check_show_key'), findsNothing);
    await tap(tester, find.text('Sweep Transaction'));
    expect(copied, ['cd' * 32]);
    await finish(tester);
  });

  testWidgets('delete asks first, and keeps a check with coins', (tester) async {
    await show(tester);
    await tap(tester, key('check_3'));
    await tap(tester, key('check_delete'));
    expect(find.textContaining('Sweep the funds first'), findsOneWidget);

    await tap(tester, key('check_1'));
    await tap(tester, key('check_delete'));
    expect(checks.calls.where((call) => call.startsWith('delete')), isEmpty);
    expect(key('confirm_panel'), findsOneWidget);
    expect(find.byType(SailDialog), findsNothing);
    await modernShot('check_delete');
    await tap(tester, key('modern_panel_back'));
    expect(key('check_panel'), findsOneWidget);
    expect(checks.calls.where((call) => call.startsWith('delete')), isEmpty);

    await tap(tester, key('check_delete'));
    await tap(tester, key('confirm_action'));
    expect(checks.calls.last, 'delete 1');
    expect(key('check_1'), findsNothing);
    expect(key('check_panel'), findsNothing);
    await finish(tester);
  });

  testWidgets('a new check shows in place of the form', (tester) async {
    await show(tester);
    await tap(tester, key('check_write'));
    await tap(tester, main('Create'));
    expect(find.text('Please enter an amount'), findsOneWidget);
    await tester.enterText(key('amount_field'), '0.000005');
    await tap(tester, main('Create'));
    expect(find.text('Please enter a valid amount'), findsOneWidget);
    expect(checks.calls, isEmpty);

    await tester.enterText(key('amount_field'), '0.01');
    await settle(tester);
    expect(find.text('Please enter a valid amount'), findsNothing);
    await modernShot('check_write');
    checks.failure = 'disk full';
    await tap(tester, main('Create'));
    expect(find.textContaining('Disk full'), findsOneWidget);
    checks.failure = null;
    await tap(tester, main('Create'));
    expect(checks.calls.last, 'create 1000000');
    expect(key('check_panel'), findsOneWidget);
    expect(main('Fund with Wallet'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('cash a check reads the pasted key, then sweeps it', (tester) async {
    await show(tester);
    await tap(tester, key('check_cash'));
    expect(tester.widget<ModernButton>(main('Cash Check')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'other key');
    await settle(tester);
    expect(find.text('This key holds no coins.'), findsOneWidget);

    await tap(tester, find.byType(ModernFieldButton));
    expect(find.text('0.0499,9890 ECX'), findsOneWidget);
    await modernShot('check_cash');
    checks.failure = 'no peers';
    await tap(tester, main('Cash Check'));
    expect(find.textContaining('Failed to cash check'), findsOneWidget);
    checks.failure = null;
    await tap(tester, main('Cash Check'));
    expect(checks.calls.last, 'sweep $_wif');
    expect(find.text('Your Check Was Cashed'), findsOneWidget);
    await modernShot('check_cashed');
    await tap(tester, main('Done'));
    expect(find.text('Your Check Was Cashed'), findsNothing);
  });

  testWidgets('the list shows a load, no checks, and an error', (tester) async {
    checks
      ..checks = []
      ..holdRead = Completer();
    await show(tester);
    expect(find.byType(ModernSkeletonRows), findsOneWidget);
    checks.holdRead!.complete();
    await settle(tester);
    expect(find.textContaining('Checks let you transfer'), findsOneWidget);
    checks.modelError = 'no server';
    checks.notifyListeners();
    await settle(tester);
    expect(find.text('No server'), findsOneWidget);
    await modernShot('checks_empty');
  });

  for (final (name, size, dark) in [
    ('checks_wide', const Size(1920, 1080), false),
    ('checks_narrow_dark', const Size(760, 900), true),
  ]) {
    testWidgets('$name fits', (tester) async {
      await show(tester, size: size, dark: dark);
      await tap(tester, key('check_3'));
      await modernShot(name);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a phone opens a check over the whole screen', (tester) async {
    await show(tester, size: const Size(390, 844), phone: true);
    await modernShot('checks_phone');
    await tap(tester, key('check_3'));
    await modernShot('check_phone');
    expect(find.byType(ModernPage), findsOneWidget);
    await tap(tester, key('modern_panel_close'));
    await tap(tester, key('check_write'));
    await modernShot('check_write_phone');
    expect(tester.takeException(), isNull);
  });
}
