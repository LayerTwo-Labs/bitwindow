import 'dart:async';

import 'package:connectrpc/connect.dart' as connectrpc;
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/rpcs/orchestrator_wallet_rpc.dart';

void main() {
  test('a cancel of the listener aborts the call', () async {
    connectrpc.AbortSignal? signal;
    final source = StreamController<int>();
    final sub = abortOnCancel<int>((s) {
      signal = s;
      return source.stream;
    }).listen((_) {});
    await Future<void>.delayed(Duration.zero);

    var aborted = false;
    unawaited(signal!.future.then((_) => aborted = true));
    await sub.cancel();
    await Future<void>.delayed(Duration.zero);

    expect(aborted, isTrue);
    expect(source.hasListener, isFalse);
  });

  test('frames, errors and the end pass through', () async {
    final source = StreamController<int>();
    final got = <Object>[];
    final done = Completer<void>();
    abortOnCancel<int>((_) => source.stream).listen(got.add, onError: got.add, onDone: done.complete);

    source
      ..add(1)
      ..addError('boom')
      ..add(2);
    await source.close();
    await done.future;

    expect(got, [1, 'boom', 2]);
  });
}
