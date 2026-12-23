import 'package:bitwindow/sidechains/sidepot/sidepot_wait.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a node that is catching up shows its progress and no advice to restart', () {
    final wait = sidepotWait('[unknown] catching up: 985980 of 988049 eCash blocks stored');

    expect(wait.title, 'Catching up with eCash');
    expect(wait.detail, '985980 of 988049 eCash blocks stored');
    expect(wait.body, isNot(contains('Stop Sidepot')));
  });

  test('any other error shows the way to restart the node', () {
    final wait = sidepotWait('connection refused');

    expect(wait.title, 'The Sidepot node is not answering');
    expect(wait.body, contains('Stop Sidepot'));
    expect(wait.detail, 'connection refused');
  });

  test('no answer yet is no error', () {
    expect(sidepotWait(null).detail, isNull);
  });
}
