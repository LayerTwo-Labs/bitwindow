//
//  Generated code. Do not modify.
//  source: misc/v1/misc.proto
//

import "package:connectrpc/connect.dart" as connect;

import "misc.pb.dart" as miscv1misc;

import "package:protobuf/well_known_types/google/protobuf/empty.pb.dart" as googleprotobufempty;

abstract final class MiscService {
  /// Fully-qualified name of the MiscService service.
  static const name = 'misc.v1.MiscService';

  /// Lists the newest 1000 OP_RETURNs that match the request, in the requested order.
  static const listOPReturn = connect.Spec(
    '/$name/ListOPReturn',
    connect.StreamType.unary,
    miscv1misc.ListOPReturnRequest.new,
    miscv1misc.ListOPReturnResponse.new,
  );

  /// Gives the text of the first OP_RETURN of each transaction that the index holds.
  static const listOPReturnTexts = connect.Spec(
    '/$name/ListOPReturnTexts',
    connect.StreamType.unary,
    miscv1misc.ListOPReturnTextsRequest.new,
    miscv1misc.ListOPReturnTextsResponse.new,
  );

  static const broadcastNews = connect.Spec(
    '/$name/BroadcastNews',
    connect.StreamType.unary,
    miscv1misc.BroadcastNewsRequest.new,
    miscv1misc.BroadcastNewsResponse.new,
  );

  /// Broadcasts a topic creation and subscribes to the topic.
  static const createTopic = connect.Spec(
    '/$name/CreateTopic',
    connect.StreamType.unary,
    miscv1misc.CreateTopicRequest.new,
    miscv1misc.CreateTopicResponse.new,
  );

  /// Lists the topics that the user subscribes to.
  static const listTopics = connect.Spec(
    '/$name/ListTopics',
    connect.StreamType.unary,
    googleprotobufempty.Empty.new,
    miscv1misc.ListTopicsResponse.new,
  );

  /// Lists each topic in a block or in the mempool, subscribed or not.
  static const listChainTopics = connect.Spec(
    '/$name/ListChainTopics',
    connect.StreamType.unary,
    googleprotobufempty.Empty.new,
    miscv1misc.ListTopicsResponse.new,
  );

  /// Subscribes to a topic in a block or in the mempool, or leaves a topic.
  static const setTopicSubscribed = connect.Spec(
    '/$name/SetTopicSubscribed',
    connect.StreamType.unary,
    miscv1misc.SetTopicSubscribedRequest.new,
    googleprotobufempty.Empty.new,
  );

  static const listCoinNews = connect.Spec(
    '/$name/ListCoinNews',
    connect.StreamType.unary,
    miscv1misc.ListCoinNewsRequest.new,
    miscv1misc.ListCoinNewsResponse.new,
  );

  /// Broadcasts a signed Comment (CoinNews Comment, 0x03) on an Item.
  static const commentNews = connect.Spec(
    '/$name/CommentNews',
    connect.StreamType.unary,
    miscv1misc.CommentNewsRequest.new,
    miscv1misc.CommentNewsResponse.new,
  );

  /// Returns the full reply thread rooted at an Item, highest fee first.
  static const listComments = connect.Spec(
    '/$name/ListComments',
    connect.StreamType.unary,
    miscv1misc.ListCommentsRequest.new,
    miscv1misc.ListCommentsResponse.new,
  );

  /// Broadcasts a Reaction (CoinNews Reaction, 0x07) on an Item.
  static const reactNews = connect.Spec(
    '/$name/ReactNews',
    connect.StreamType.unary,
    miscv1misc.ReactNewsRequest.new,
    miscv1misc.ReactNewsResponse.new,
  );

  /// The fee that the active wallet pays for a story, a comment or a topic with no fee
  /// choice. Broadcasts nothing.
  static const estimateNewsFee = connect.Spec(
    '/$name/EstimateNewsFee',
    connect.StreamType.unary,
    miscv1misc.EstimateNewsFeeRequest.new,
    miscv1misc.EstimateNewsFeeResponse.new,
  );

  /// File timestamping
  static const timestampFile = connect.Spec(
    '/$name/TimestampFile',
    connect.StreamType.unary,
    miscv1misc.TimestampFileRequest.new,
    miscv1misc.TimestampFileResponse.new,
  );

  static const listTimestamps = connect.Spec(
    '/$name/ListTimestamps',
    connect.StreamType.unary,
    googleprotobufempty.Empty.new,
    miscv1misc.ListTimestampsResponse.new,
  );

  static const verifyTimestamp = connect.Spec(
    '/$name/VerifyTimestamp',
    connect.StreamType.unary,
    miscv1misc.VerifyTimestampRequest.new,
    miscv1misc.VerifyTimestampResponse.new,
  );
}
