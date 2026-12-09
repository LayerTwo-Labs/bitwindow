import 'dart:io' as io;

import 'package:connectrpc/connect.dart';
import 'package:connectrpc/protobuf.dart';
import 'package:connectrpc/protocol/grpc.dart' as grpc;
import 'package:flutter_test/flutter_test.dart';
import 'package:http2/http2.dart' as h2;
import 'package:sidechain_core/gen/cusf/mainchain/v1/validator.connect.client.dart';
import 'package:sidechain_core/gen/cusf/mainchain/v1/validator.pb.dart';
import 'package:sidechain_core/rpcs/keepalive_http_client.dart';

/// Serves one gRPC reply over h2c, with the status in the trailers.
Future<io.ServerSocket> _grpcServer(GetChainTipResponse reply) async {
  final server = await io.ServerSocket.bind(io.InternetAddress.loopbackIPv4, 0);
  server.listen((socket) {
    final conn = h2.ServerTransportConnection.viaSocket(socket);
    conn.incomingStreams.listen((stream) async {
      await stream.incomingMessages.drain<void>();
      final body = reply.writeToBuffer();
      final frame = [
        0,
        (body.length >> 24) & 0xff,
        (body.length >> 16) & 0xff,
        (body.length >> 8) & 0xff,
        body.length & 0xff,
        ...body,
      ];
      stream.sendHeaders([
        h2.Header.ascii(':status', '200'),
        h2.Header.ascii('content-type', 'application/grpc+proto'),
      ]);
      stream.sendData(frame);
      stream.sendHeaders([h2.Header.ascii('grpc-status', '0')], endStream: true);
    });
  });
  return server;
}

ValidatorServiceClient _client(int port, HttpClient http) => ValidatorServiceClient(
  grpc.Transport(
    baseUrl: 'http://127.0.0.1:$port',
    codec: const ProtoCodec(),
    httpClient: http,
    statusParser: const StatusParser(),
  ),
);

void main() {
  // The enforcer bridge speaks gRPC, which puts its status in trailers. The
  // withdrawal history failed with "71 does not match 13" over HTTP/1.1.
  test('the enforcer client reads a gRPC reply with trailers', () async {
    final reply = GetChainTipResponse()..blockHeaderInfo = (BlockHeaderInfo()..height = 986940);
    final server = await _grpcServer(reply);
    addTearDown(server.close);

    final tip = await _client(server.port, enforcerHttpClient()).getChainTip(GetChainTipRequest());

    expect(tip.blockHeaderInfo.height, 986940);
  });
}
