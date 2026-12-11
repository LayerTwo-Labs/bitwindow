//
//  Generated code. Do not modify.
//  source: orchestrator/v1/regtest.proto
//

import "package:connectrpc/connect.dart" as connect;
import "regtest.pb.dart" as orchestratorv1regtest;
import "regtest.connect.spec.dart" as specs;

extension type RegtestServiceClient (connect.Transport _transport) {
  /// Delete the regtest chain and start again at block 0. Stops the sidechains,
  /// the enforcer and Bitcoin Core, deletes their regtest data, then starts Core
  /// and the enforcer. Fails on any network but regtest. Streams one message
  /// per step.
  Stream<orchestratorv1regtest.ResetRegtestResponse> resetRegtest(
    orchestratorv1regtest.ResetRegtestRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).server(
      specs.RegtestService.resetRegtest,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// The BTC guest: a stock Bitcoin Core regtest node CoinShift tracks by headers.
  /// GetBtcGuest always answers (configured=false when off). The others need a configured
  /// guest on regtest; otherwise FAILED_PRECONDITION.
  Future<orchestratorv1regtest.BtcGuestStatus> getBtcGuest(
    orchestratorv1regtest.BtcGuestRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.RegtestService.getBtcGuest,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  Future<orchestratorv1regtest.BtcGuestStatus> startBtcGuest(
    orchestratorv1regtest.BtcGuestRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.RegtestService.startBtcGuest,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Mines `blocks` blocks on the guest.
  Future<orchestratorv1regtest.BtcGuestStatus> mineBtcGuest(
    orchestratorv1regtest.BtcGuestRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.RegtestService.mineBtcGuest,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }

  /// Invalidates the last `depth` blocks and mines `blocks` (> depth), so the new branch has more work.
  Future<orchestratorv1regtest.BtcGuestStatus> reorgBtcGuest(
    orchestratorv1regtest.BtcGuestRequest input, {
    connect.Headers? headers,
    connect.AbortSignal? signal,
    Function(connect.Headers)? onHeader,
    Function(connect.Headers)? onTrailer,
  }) {
    return connect.Client(_transport).unary(
      specs.RegtestService.reorgBtcGuest,
      input,
      signal: signal,
      headers: headers,
      onHeader: onHeader,
      onTrailer: onTrailer,
    );
  }
}
