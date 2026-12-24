import 'package:bitwindow/utils/error_text.dart';
import 'package:connectrpc/connect.dart' show Code, ConnectException;
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  test('a server error gives its message as a sentence, with no class name', () {
    expect(
      errorText(BitwindowException('could not create topic: topic already exists')),
      'Could not create topic: topic already exists',
    );
  });

  test('each backend error gives its message as a sentence, with no class name', () {
    expect(errorText(WalletException('slot 9 holds no active sidechain')), 'Slot 9 holds no active sidechain');
    expect(errorText(MultisigException('could not sign')), 'Could not sign');
  });

  test('a backend error in a text shows only its message', () {
    expect('Failed: ${UtilsException('bad uri')}', 'Failed: bad uri');
  });

  test('another error gives its text', () {
    expect(errorText(StateError('no wallet')), 'Bad state: no wallet');
  });

  test('an empty message stays empty', () {
    expect(errorText(BitwindowException('')), '');
  });

  test('an RPC error gives its message with no code', () {
    final error = ConnectException(Code.failedPrecondition, 'not enough coins. The send costs 101000 sats.');

    expect(errorReason(error), 'not enough coins. The send costs 101000 sats.');
    expect(errorText(error), 'Not enough coins. The send costs 101000 sats.');
  });

  test('an RPC error with no message keeps its code', () {
    expect(errorReason(ConnectException(Code.unavailable, '')), '[unavailable]');
  });
}
