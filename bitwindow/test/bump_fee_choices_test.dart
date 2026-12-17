import 'package:bitwindow/pages/wallet/bump_fee_choices.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

wmpb.BumpFeeOutput _output({
  required int vout,
  String address = 'tb1qpayment',
  bool isMine = false,
  bool isChange = false,
  bool spent = false,
}) {
  return wmpb.BumpFeeOutput(vout: vout, address: address, isMine: isMine, isChange: isChange, spent: spent);
}

wmpb.PreviewBumpFeeResponse _preview({
  required bool canReplace,
  bool hasChild = false,
  bool notInMempool = false,
  bool addsInputs = false,
  String reason = '',
  wmpb.BumpFeePlan? plan,
  wmpb.CancelPlan? cancel,
  String cancelReason = '',
  String childReason = '',
  List<wmpb.BumpFeeOutput>? outputs,
}) {
  return wmpb.PreviewBumpFeeResponse(
    canReplace: canReplace,
    hasChild: hasChild,
    notInMempool: notInMempool,
    addsInputs: addsInputs,
    reason: reason,
    plan: plan,
    cancel: cancel,
    cancelReason: cancelReason,
    childReason: childReason,
    outputs:
        outputs ??
        [
          _output(vout: 0),
          _output(vout: 1, address: 'tb1qchange', isMine: true, isChange: true),
        ],
  );
}

void main() {
  group('BumpFeeChoices', () {
    test('a plan offers Replace alone', () {
      final choices = BumpFeeChoices.of(
        _preview(canReplace: true, plan: wmpb.BumpFeePlan(feeFromVout: 1)),
        pickOutput: false,
      );
      expect(choices.showReplace, isTrue);
      expect(choices.showAccelerate, isFalse);
      expect(choices.showOverride, isFalse);
      expect(choices.reason, isEmpty);
    });

    test('a fee rate that is too low keeps Replace, and never points at CPFP', () {
      final choices = BumpFeeChoices.of(
        _preview(canReplace: true, reason: 'fee rate 2 sat/vB does not replace it; use 5 sat/vB or more'),
        pickOutput: false,
      );
      expect(choices.showReplace, isTrue, reason: 'a typed rate must not remove the button');
      expect(choices.showAccelerate, isFalse);
      expect(choices.reason, isNot(contains('CPFP')));
    });

    test('no change output offers the override, and CPFP while the wallet owns an output', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: true,
          reason: 'transaction has no change output',
          outputs: [
            _output(vout: 0),
            _output(vout: 1, address: 'tb1qmine', isMine: true),
          ],
        ),
        pickOutput: false,
      );
      expect(choices.showOverride, isTrue);
      expect(choices.showAccelerate, isTrue);
      expect(choices.reason, contains('We suggest CPFP instead'));
    });

    test('the override stays available after the picker opens, and CPFP does too', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: true,
          reason: 'transaction has no change output',
          outputs: [
            _output(vout: 0),
            _output(vout: 1, address: 'tb1qmine', isMine: true),
          ],
        ),
        pickOutput: true,
      );
      expect(choices.showOverride, isFalse, reason: 'the picker is already open');
      expect(choices.showAccelerate, isTrue, reason: 'the picker must not hide the only other action');
    });

    test('a wallet that cannot sign it offers CPFP alone', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: false,
          reason: 'this wallet signs none of the inputs',
          outputs: [_output(vout: 0, address: 'tb1qmine', isMine: true)],
        ),
        pickOutput: false,
      );
      expect(choices.showReplace, isFalse);
      expect(choices.showOverride, isFalse);
      expect(choices.showAccelerate, isTrue);
      expect(choices.reason, contains('We suggest CPFP instead'));
    });

    test('a payment the node dropped offers no CPFP, and points at Send again', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: false,
          notInMempool: true,
          reason: 'this wallet signs none of the inputs, so it cannot build a replacement',
          outputs: [_output(vout: 0, address: 'tb1qmine', isMine: true)],
        ),
        pickOutput: false,
      );
      expect(choices.showReplace, isFalse);
      expect(choices.showAccelerate, isFalse);
      expect(
        choices.reason,
        'This wallet signs none of the inputs, so it cannot build a replacement. '
        'The node dropped it from its mempool, so CPFP cannot speed it up either. Send it again first.',
      );
    });

    test('a send the node dropped with no change offers Replace, and no CPFP', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: true,
          notInMempool: true,
          outputs: [
            _output(vout: 0),
            _output(vout: 1, address: 'tb1qmine', isMine: true),
          ],
        ),
        pickOutput: false,
      );
      expect(choices.showReplace, isTrue);
      expect(choices.showAccelerate, isFalse);
    });

    test('a transaction the wallet owns no output of offers neither, and says so', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: false,
          reason: 'this wallet signs none of the inputs',
          outputs: [_output(vout: 0)],
        ),
        pickOutput: false,
      );
      expect(choices.showReplace, isFalse);
      expect(choices.showAccelerate, isFalse);
      expect(choices.reason, contains('CPFP cannot speed it up either'));
    });

    test('a transaction with a child offers neither, and points at the child', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: false,
          hasChild: true,
          reason: 'another transaction already spends this one',
          outputs: [_output(vout: 0, address: 'tb1qmine', isMine: true, spent: true)],
        ),
        pickOutput: false,
      );
      expect(choices.showReplace, isFalse);
      expect(choices.showAccelerate, isFalse, reason: 'the child already spent that output');
      expect(choices.reason, contains('Bump the fee of that transaction instead'));
      expect(choices.reason, isNot(contains('We suggest CPFP')));
    });

    test('a recipient that spends the payment leaves CPFP from the change', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: false,
          hasChild: true,
          reason: 'the recipient already spends this payment, so it has no replacement',
        ),
        pickOutput: false,
      );
      expect(choices.showReplace, isFalse);
      expect(choices.showAccelerate, isTrue, reason: 'the change is still unspent');
      expect(choices.reason, endsWith('We suggest CPFP instead.'));
      expect(choices.reason, isNot(contains('Bump the fee of that transaction')));
    });

    test('a recipient that spends a payment with no change leaves no way, and says so', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: false,
          hasChild: true,
          reason: 'the recipient already spends this payment, so it has no replacement',
          outputs: [_output(vout: 0)],
        ),
        pickOutput: false,
      );
      expect(choices.showAccelerate, isFalse);
      expect(choices.reason, contains('owns no output of it'));
    });

    test('a change output too small to pay keeps Replace alive on Core', () {
      // Core adds a coin of its own, so the user presses Replace and it works.
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: true,
          addsInputs: true,
          reason: 'output 1 holds 850 sats, and the higher fee takes 2850 sats',
        ),
        pickOutput: false,
      );
      expect(choices.showReplace, isTrue);
      expect(choices.replaceWithoutPlan, isTrue);
    });

    test('a backend that cannot add a coin leaves Replace disabled', () {
      final choices = BumpFeeChoices.of(
        _preview(canReplace: true, reason: 'output 1 holds 850 sats, and the higher fee takes 2850 sats'),
        pickOutput: false,
      );
      expect(choices.showReplace, isTrue);
      expect(choices.replaceWithoutPlan, isFalse);
    });

    test('a cancel plan offers Cancel next to Replace', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: true,
          plan: wmpb.BumpFeePlan(feeFromVout: 1),
          cancel: wmpb.CancelPlan(recoveredSats: Int64(194668), feeSats: Int64(5332)),
        ),
        pickOutput: false,
      );
      expect(choices.showReplace, isTrue);
      expect(choices.showCancel, isTrue);
    });

    test('a partly owned transaction offers Cancel when Replace is gone', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: false,
          reason: 'this wallet signs only part of the inputs, so it cannot replace the transaction',
          cancel: wmpb.CancelPlan(recoveredSats: Int64(1999000000), feeSats: Int64(1000)),
          outputs: [_output(vout: 0, address: '')],
        ),
        pickOutput: false,
      );
      expect(choices.showReplace, isFalse);
      expect(choices.showAccelerate, isFalse);
      expect(choices.showCancel, isTrue);
    });

    test('a transaction with a child still offers Cancel', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: false,
          hasChild: true,
          reason: 'another transaction already spends this one',
          cancel: wmpb.CancelPlan(recoveredSats: Int64(90000), feeSats: Int64(5000)),
        ),
        pickOutput: false,
      );
      expect(choices.showCancel, isTrue, reason: 'the cancel evicts the child too');
    });

    test('a wallet that signs the inputs offers Cancel with the reason it cannot', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: true,
          reason: 'transaction has no change output',
          cancelReason: 'the inputs of this wallet hold 700 sats, under the 252 sat cancel fee plus dust',
        ),
        pickOutput: false,
      );
      expect(choices.showCancel, isTrue, reason: 'the user must read why no cancel can start');
      expect(choices.cancelReason, contains('cancel fee plus dust'));
    });

    test('a cancel plan leaves no cancel reason', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: true,
          cancel: wmpb.CancelPlan(recoveredSats: Int64(90000), feeSats: Int64(5000)),
        ),
        pickOutput: false,
      );
      expect(choices.showCancel, isTrue);
      expect(choices.cancelReason, isEmpty);
    });

    test('no cancel plan hides Cancel', () {
      final choices = BumpFeeChoices.of(
        _preview(canReplace: false, reason: 'this wallet signs none of the inputs'),
        pickOutput: false,
      );
      expect(choices.showCancel, isFalse);
    });

    test('a wallet that cannot sign a child hides Accelerate and says why', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: false,
          reason: 'this wallet holds fewer keys than the signatures a replacement needs',
          childReason: 'this wallet holds fewer keys than the signatures a child transaction needs',
          outputs: [_output(vout: 0, address: 'tb1qreceive', isMine: true)],
        ),
        pickOutput: false,
      );
      expect(choices.showAccelerate, isFalse);
      expect(
        choices.reason,
        'This wallet holds fewer keys than the signatures a replacement needs. CPFP cannot speed it up either, '
        'because this wallet holds fewer keys than the signatures a child transaction needs.',
      );
    });

    test('every reason the dialog prints matches a button it draws', () {
      for (final preview in [
        _preview(canReplace: true, reason: 'rate too low'),
        _preview(canReplace: false, reason: 'not ours'),
        _preview(canReplace: false, hasChild: true, reason: 'has a child'),
        _preview(
          canReplace: false,
          hasChild: true,
          reason: 'has a child',
          outputs: [_output(vout: 1, address: 'tb1qchange', isMine: true, isChange: true, spent: true)],
        ),
        _preview(canReplace: false, reason: 'not ours', outputs: [_output(vout: 0)]),
      ]) {
        final choices = BumpFeeChoices.of(preview, pickOutput: false);
        if (choices.reason.contains('We suggest CPFP')) {
          expect(choices.showAccelerate, isTrue, reason: 'the text names a button the dialog hides');
        }
      }
    });
  });

  group('reason text', () {
    test('a reason from the node shows as a sentence', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: true,
          reason: 'fee rate 1 sat/vB does not replace a transaction that pays 141 sats; use 3 sat/vB or more',
        ),
        pickOutput: false,
      );
      expect(
        choices.reason,
        'Fee rate 1 sat/vB does not replace a transaction that pays 141 sats; use 3 sat/vB or more.',
      );
    });

    test('a reason with a CPFP hint starts with a capital letter', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: false,
          reason: 'this wallet signs none of the inputs, so it cannot build a replacement',
          outputs: [_output(vout: 0, address: 'tb1qmine', isMine: true)],
        ),
        pickOutput: false,
      );
      expect(
        choices.reason,
        'This wallet signs none of the inputs, so it cannot build a replacement. We suggest CPFP instead.',
      );
    });

    test('the cancel reason shows as a sentence', () {
      final choices = BumpFeeChoices.of(
        _preview(
          canReplace: true,
          cancelReason: 'the inputs of this wallet hold 700 sats, under the 252 sat cancel fee plus dust',
        ),
        pickOutput: false,
      );
      expect(choices.cancelReason, 'The inputs of this wallet hold 700 sats, under the 252 sat cancel fee plus dust.');
    });

    test('reasonSentence keeps a period that is there, and an empty reason empty', () {
      expect(reasonSentence('not enough coins. The send costs 5 sats.'), 'Not enough coins. The send costs 5 sats.');
      expect(reasonSentence(''), '');
    });
  });
}
