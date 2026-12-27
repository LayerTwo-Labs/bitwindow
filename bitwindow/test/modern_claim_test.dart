import 'dart:async';

import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/widgets/fork_mode_banner.dart';
import 'package:bitwindow/widgets/modern_claim.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as bwpb;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import '../../sail_ui/test/modern_harness.dart';
import 'modern_harness.dart' show registerModernFakes;

class _Fork extends ForkProvider {
  final claimed = <Set<String>>[];
  final drafted = <Set<String>>[];
  late Completer<String> answer;

  @override
  Future<String> claim(String walletId, {Set<String>? outpoints}) {
    claimed.add(outpoints!);
    answer = Completer();
    return answer.future;
  }

  @override
  Future<String> createSplitDraft(String walletId, {Set<String>? outpoints}) {
    drafted.add(outpoints!);
    answer = Completer();
    return answer.future;
  }
}

void main() {
  late _Fork fork;

  setUpAll(loadModernFonts);

  WalletClaim claim({int coins = 2, int sats = 50000, wmpb.MultisigInfo? multisig}) => WalletClaim(
    walletId: 'w1',
    walletName: 'Main wallet',
    claimableSats: coins * sats,
    multisig: multisig,
    utxos: [
      for (var i = 0; i < coins; i++)
        bwpb.UnspentOutput(output: 'coin$i:0', valueSats: Int64(sats + i), height: 963650 + i),
    ],
  );

  void give(WalletClaim claim) => fork.claims = [
    WalletClaim(
      walletId: GetIt.I.get<WalletReaderProvider>().activeWalletId!,
      walletName: claim.walletName,
      claimableSats: claim.claimableSats,
      multisig: claim.multisig,
      utxos: claim.utxos,
    ),
  ];

  setUp(() async {
    final fakes = await registerModernFakes();
    addTearDown(fakes.sync.dispose);
    if (GetIt.I.isRegistered<ForkProvider>()) {
      GetIt.I.unregister<ForkProvider>();
    }
    fork = _Fork()..hasFundsToClaim = true;
    GetIt.I.registerSingleton<ForkProvider>(fork);
    if (!GetIt.I.isRegistered<TransactionProvider>()) {
      GetIt.I.registerSingleton<TransactionProvider>(TransactionProvider());
    }
    give(claim());
  });

  tearDown(() async => GetIt.I.reset());

  Future<void> pump(WidgetTester tester, [String window = 'desktop']) async {
    final (:size, :phone, :dark) = modernWindows[window]!;
    await pumpModern(
      tester,
      size: size,
      phone: phone,
      dark: dark,
      shell: true,
      const ModernColumns(
        child: Column(
          children: [
            ForkModeBanner(),
            Expanded(child: SizedBox()),
          ],
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester, [String window = 'desktop']) async {
    await pump(tester, window);
    await tester.tap(find.text('You Have eCash to Claim'));
    await tester.pumpAndSettle();
  }

  for (final window in modernWindows.keys) {
    testWidgets('the claim on $window', (tester) async {
      await open(tester, window);
      await modernShot('claim-$window');
      expect(tester.takeException(), isNull);
      expect(find.text('Coins to Split'), findsOneWidget);
      expect(find.byType(ModernChoiceRow), findsNWidgets(2));
      expect(find.text('To Main wallet'), findsOneWidget);
      expect(find.text('Signatures'), findsNothing);
      expect(find.textContaining('do not control the receiving eCash wallet'), findsOneWidget);
    });
  }

  testWidgets('× hides the card', (tester) async {
    await pump(tester);
    await modernShot('claim-card');
    await tester.tap(find.byType(ModernRoundButton));
    await tester.pumpAndSettle();
    expect(find.byType(ModernClaimCard), findsNothing);
  });

  testWidgets('a coin leaves the split on a tap, and no coin leaves nothing to split', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('claim_coin0:0')));
    await tester.pumpAndSettle();
    expect(find.text('Total to Split'), findsOneWidget);
    expect(tester.widget<ModernChoiceRow>(find.byKey(const ValueKey('claim_coin0:0'))).selected, isFalse);
    await tester.tap(find.byKey(const ValueKey('claim_coin1:0')));
    await tester.pumpAndSettle();
    expect(tester.widget<ModernButton>(find.byType(ModernButton)).onPressed, isNull);
  });

  testWidgets('a split sends the selected coins, holds the panel, then closes it', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('claim_coin0:0')));
    await tester.pump();
    await tester.tap(find.byType(ModernButton));
    await tester.pump();
    expect(fork.claimed, [
      {'coin1:0'},
    ]);
    fork
      ..claims = []
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      ..notifyListeners();
    await tester.pump();
    await modernShot('claim-run');
    expect(find.text('Creating Transaction'), findsOneWidget);
    expect(find.byType(ModernChoiceRow), findsNWidgets(2), reason: 'the panel keeps its coins while it runs');
    await tester.tap(find.byKey(const ValueKey('modern_panel_close')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ClaimPanel), findsOneWidget);

    fork.answer.complete('txid');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ClaimPanel), findsNothing);
    expect(find.text('Claimed eCash in 1 transaction.'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a failed split shows why and stays open', (tester) async {
    await open(tester);
    await tester.tap(find.byType(ModernButton));
    await tester.pump();
    fork.answer.completeError('the coins are spent');
    await tester.pumpAndSettle();
    await modernShot('claim-error');
    expect(find.text('Claimed 0 of 1 wallet. First error: the coins are spent'), findsOneWidget);
    expect(find.byType(ClaimPanel), findsOneWidget);
  });

  testWidgets('a multisig wallet shows its policy and creates a draft', (tester) async {
    give(claim(multisig: wmpb.MultisigInfo(m: 2, n: 3)));
    await open(tester);
    await modernShot('claim-multisig');
    expect(find.text('2-of-3 multisig'), findsOneWidget);
    expect(find.text('2 of 3 keys'), findsOneWidget);
    expect(find.textContaining('nothing is broadcast until the cosigners sign it'), findsOneWidget);
    await tester.tap(find.text('Create Split Transaction'));
    await tester.pump();
    expect(fork.claimed, isEmpty);
    expect(fork.drafted, hasLength(1));
    fork.answer.completeError('stop');
    await tester.pumpAndSettle();
  });

  testWidgets('forty coins scroll', (tester) async {
    give(claim(coins: 40));
    await open(tester, 'phone');
    expect(tester.takeException(), isNull);
  });
}
