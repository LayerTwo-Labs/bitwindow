import 'package:connectrpc/connect.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';

void main() {
  testWidgets('an error shows its message with no exception class name and no RPC code', (tester) async {
    await pumpModern(
      tester,
      Column(
        children: [
          ModernCardError('${StateError('block 99 not found')}'),
          ModernFormError('Could not send transaction: ${Exception('peer refused')}'),
          ModernCardError('${const FormatException('bad hex')}'),
          ModernCardError('Could not read: ${ConnectException(Code.unavailable, 'the node is off')}'),
          ModernLabelled(error: '${Exception('no server')}', child: const SizedBox()),
        ],
      ),
    );

    expect(find.text('Block 99 not found'), findsOneWidget);
    expect(find.text('Could not send transaction: peer refused'), findsOneWidget);
    expect(find.text('Bad hex'), findsOneWidget);
    expect(find.text('Could not read: the node is off'), findsOneWidget);
    expect(find.text('No server'), findsOneWidget);
  });

  test('an error starts with a capital letter and drops a bare "Error: "', () {
    expect(plainError('${ConnectException(Code.unavailable, 'the node is off')}'), 'The node is off');
    expect(plainError('bad signature'), 'Bad signature');
    expect(plainError('Error: the disk is full'), 'The disk is full');
    expect(plainError('Could not save: Error: the disk is full'), 'Could not save: the disk is full');
    expect(plainError(''), '');
  });
}
