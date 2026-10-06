//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/validator.proto
//

import "package:connectrpc/connect.dart" as connect;
import "validator.pb.dart" as cusfmainchainv1validator;

abstract final class ValidatorService {
  /// Fully-qualified name of the ValidatorService service.
  static const name = 'cusf.mainchain.v1.ValidatorService';

  /// Fetches information about a specific mainchain block header,
  /// and optionally, it's ancestors
  static const getBlockHeaderInfo = connect.Spec(
    '/$name/GetBlockHeaderInfo',
    connect.StreamType.unary,
    cusfmainchainv1validator.GetBlockHeaderInfoRequest.new,
    cusfmainchainv1validator.GetBlockHeaderInfoResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  /// Fetches information about a specific mainchain block (and optionally,
  /// it's ancestors).
  static const getBlockInfo = connect.Spec(
    '/$name/GetBlockInfo',
    connect.StreamType.unary,
    cusfmainchainv1validator.GetBlockInfoRequest.new,
    cusfmainchainv1validator.GetBlockInfoResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  static const getChainInfo = connect.Spec(
    '/$name/GetChainInfo',
    connect.StreamType.unary,
    cusfmainchainv1validator.GetChainInfoRequest.new,
    cusfmainchainv1validator.GetChainInfoResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  static const getChainTip = connect.Spec(
    '/$name/GetChainTip',
    connect.StreamType.unary,
    cusfmainchainv1validator.GetChainTipRequest.new,
    cusfmainchainv1validator.GetChainTipResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  static const subscribeEvents = connect.Spec(
    '/$name/SubscribeEvents',
    connect.StreamType.server,
    cusfmainchainv1validator.SubscribeEventsRequest.new,
    cusfmainchainv1validator.SubscribeEventsResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  /// Stream header sync progress updates
  static const subscribeHeaderSyncProgress = connect.Spec(
    '/$name/SubscribeHeaderSyncProgress',
    connect.StreamType.server,
    cusfmainchainv1validator.SubscribeHeaderSyncProgressRequest.new,
    cusfmainchainv1validator.SubscribeHeaderSyncProgressResponse.new,
    idempotency: connect.Idempotency.noSideEffects,
  );

  /// Safely shutdown the validator. This is equivalent to sending a SIGINT
  /// to the validator process, and can be used to trigger a graceful shutdown
  /// in cases where you don't have access to the validator process.
  static const stop = connect.Spec(
    '/$name/Stop',
    connect.StreamType.unary,
    cusfmainchainv1validator.StopRequest.new,
    cusfmainchainv1validator.StopResponse.new,
    idempotency: connect.Idempotency.idempotent,
  );
}
