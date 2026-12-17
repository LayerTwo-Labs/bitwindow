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

  test('a cancel before the response leaves no error', () async {
    final uncaught = <Object>[];
    await runZonedGuarded(() async {
      Stream<int> call(connectrpc.AbortSignal signal) async* {
        final response = Completer<Stream<int>>();
        signal.future.then((err) => response.completeError(err)).ignore();
        yield* await response.future;
      }

      final sub = abortOnCancel<int>(call).listen((_) {});
      await Future<void>.delayed(Duration.zero);
      unawaited(sub.cancel());
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }, (error, _) => uncaught.add(error));

    expect(uncaught, isEmpty);
  });

  test('a cancel keeps an error that is not the abort', () async {
    Stream<int> call(connectrpc.AbortSignal signal) async* {
      final response = Completer<Stream<int>>();
      signal.future
          .then((_) => response.completeError(connectrpc.ConnectException(connectrpc.Code.internal, 'boom')))
          .ignore();
      yield* await response.future;
    }

    final sub = abortOnCancel<int>(call).listen((_) {});
    await Future<void>.delayed(Duration.zero);

    await expectLater(sub.cancel(), throwsA(isA<connectrpc.ConnectException>()));
  });
}
