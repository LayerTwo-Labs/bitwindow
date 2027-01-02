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
    ClaimState state(NicknameClaim c, {bool taken = false, bool owned = false, bool mined = false, DateTime? now}) =>
        claimState(c, taken: taken, owned: owned, reservationMined: mined, now: now ?? reservedAt);

    test('confirms the reservation, then the registration', () {
      expect((state(claim()) as ClaimConfirming).confirmations, 0);
      expect((state(claim(), mined: true) as ClaimConfirming).confirmations, 1);
      expect((state(claim(registered: 'e')) as ClaimConfirming).confirmations, 1);
    });

    test('is lost when another wallet gets the name', () {
      expect(state(claim(), taken: true, mined: true), isA<ClaimLost>());
      expect(state(claim(registered: 'e'), taken: true), isA<ClaimLost>());
    });

    test('is final 3 days after the reservation', () {
      final owned = claim(registered: 'e');
      expect(
        (state(
          owned,
          taken: true,
          owned: true,
          now: reservedAt.add(const Duration(hours: 1)),
        ) as ClaimNotFinal).daysLeft,
        3,
      );
      expect(state(owned, taken: true, owned: true, now: reservedAt.add(finalDelay)), isA<ClaimFinal>());
    });
  });

  test('findResult', () {
    expect(findResult(taken: false, owned: false), isA<FindAvailable>());
    expect(findResult(taken: true, owned: false), isA<FindTaken>());
    expect(findResult(taken: true, owned: true), isA<FindYours>());
    expect(findResult(taken: false, owned: false, claim: const ClaimConfirming(1)), isA<FindConfirming>());
  });
}
