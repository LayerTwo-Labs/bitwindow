import 'package:bitnames/utils/nickname.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final reservedAt = DateTime(2027, 1, 1, 12);
  NicknameClaim claim({String? registered}) => NicknameClaim(
    name: 'tickets',
    reservationTxid: 'f' * 64,
    reservedAt: reservedAt,
    postageSats: 1000,
    registrationTxid: registered,
  );

  group('nicknameDeposit', () {
    test('none without coins or pegs', () {
      expect(nicknameDeposit(0, []), isA<DepositNone>());
    });

    test('ready from the claim cost', () {
      expect((nicknameDeposit(claimSats, []) as DepositReady).sats, claimSats);
      expect(nicknameDeposit(claimSats - 1, []), isA<DepositNone>());
    });

    test('waiting for the peg that matures first', () {
      final waiting = nicknameDeposit(0, [
        (txid: 'a', address: 'x', sats: 100, confirmations: 0),
        (txid: 'b', address: 'x', sats: 200, confirmations: 11),
      ]) as DepositWaiting;
      expect(waiting.sats, 200);
      expect(waiting.blocks, depositMaturity - 10);
    });
  });

  group('claimState', () {
    ClaimState state(
      NicknameClaim c, {
      bool taken = false,
      bool owned = false,
      bool mined = false,
      int? tip,
      DateTime? now,
    }) => claimState(c, taken: taken, owned: owned, reservationMined: mined, l1Tip: tip, now: now ?? reservedAt);

    test('confirms the reservation, then the registration', () {
      expect((state(claim()) as ClaimConfirming).confirmations, 0);
      expect((state(claim(), mined: true) as ClaimConfirming).confirmations, 1);
      expect((state(claim(registered: 'e')) as ClaimConfirming).confirmations, 1);
    });

    test('waits for the registration while another wallet holds the name', () {
      expect((state(claim(), taken: true, mined: true) as ClaimConfirming).confirmations, 1);
      expect(state(claim(registered: 'e'), taken: true), isA<ClaimLost>());
      expect(
        state(
          NicknameClaim(name: 'tickets', reservationTxid: 'f', reservedAt: reservedAt, postageSats: null, lost: true),
        ),
        isA<ClaimLost>(),
      );
    });

    test('is final 432 L1 blocks after the reservation', () {
      final owned = claim(registered: 'e').copyWith(reservationL1Height: 1000);
      expect((state(owned, taken: true, owned: true, tip: 1001) as ClaimNotFinal).daysLeft, 3);
      expect((state(owned, taken: true, owned: true, tip: 1432) as ClaimNotFinal).daysLeft, 1);
      expect(state(owned, taken: true, owned: true, tip: 1433), isA<ClaimFinal>());
    });

    test('is never final by the clock alone', () {
      final owned = claim(registered: 'e');
      final later = reservedAt.add(const Duration(days: 30));
      expect((state(owned, taken: true, owned: true, now: later) as ClaimNotFinal).daysLeft, 1);
      expect(
        (state(
          owned,
          taken: true,
          owned: true,
          now: reservedAt.add(const Duration(hours: 1)),
        ) as ClaimNotFinal).daysLeft,
        3,
      );
    });
  });

  test('findResult', () {
    expect(findResult(taken: false, owned: false), isA<FindAvailable>());
    expect(findResult(taken: true, owned: false), isA<FindTaken>());
    expect(findResult(taken: true, owned: true), isA<FindYours>());
    expect(findResult(taken: false, owned: false, claim: const ClaimConfirming(1)), isA<FindConfirming>());
  });
}
