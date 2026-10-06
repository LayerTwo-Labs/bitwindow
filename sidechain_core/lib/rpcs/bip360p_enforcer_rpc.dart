import 'package:connectrpc/connect.dart';
import 'package:connectrpc/protobuf.dart';
import 'package:connectrpc/protocol/connect.dart' as connect;
import 'package:get_it/get_it.dart';
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/bip360.connect.client.dart' as b360;
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/validator.connect.client.dart' as b360;
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/validator.pb.dart' as b360;
import 'package:sidechain_core/sidechain_core.dart';

/// Path bitwindowd serves the BIP360+ enforcer under. Its services share
/// names with the bip300301 enforcer's, so they cannot sit at the root.
const bip360pBridgePrefix = '/bip360p';

/// API to the BIP360+ enforcer.
abstract class Bip360pEnforcerRPC extends RPCConnection {
  Bip360pEnforcerRPC() : super(binaryType: BinaryType.BINARY_TYPE_BIP360P_ENFORCER);

  b360.ValidatorServiceClient get validator;
  b360.Bip360ServiceClient get bip360;
}

class Bip360pEnforcerLive extends Bip360pEnforcerRPC {
  @override
  late b360.ValidatorServiceClient validator;
  @override
  late b360.Bip360ServiceClient bip360;

  ({HttpClient client, void Function() close}) _pool = closableUnaryHttpClient();

  /// [host]/[port] point at bitwindowd, which bridges the enforcer.
  Bip360pEnforcerLive({required String host, required int port}) {
    // Connect protocol, not gRPC: the bridge is an HTTP/1.1 reverse proxy and
    // gRPC trailers do not survive it.
    final transport = connect.Transport(
      baseUrl: 'http://$host:$port$bip360pBridgePrefix',
      codec: const ProtoCodec(),
      httpClient: (req) => _pool.client(req),
      interceptors: [LocalAuth.interceptor()],
    );
    validator = b360.ValidatorServiceClient(transport);
    bip360 = b360.Bip360ServiceClient(transport);
  }

  /// The orchestrator assembles the launch args from the node config.
  @override
  Future<List<String>> binaryArgs() async => [];

  @override
  Future<(double, double)> balance() async => (0.0, 0.0);

  @override
  Future<void> stopRPC() async {
    await validator.stop(b360.StopRequest());
  }

  @override
  Future<BlockchainInfo> getBlockchainInfo() async {
    final res = await validator.getChainTip(b360.GetChainTipRequest());
    return BlockchainInfo(
      chain: GetIt.I.get<BitcoinConfProvider>().network.toReadableNet(),
      blocks: res.blockHeaderInfo.height,
      headers: res.blockHeaderInfo.height,
      bestBlockHash: res.blockHeaderInfo.blockHash.hex.value,
      difficulty: 0,
      time: 0,
      medianTime: 0,
      verificationProgress: 0,
      initialBlockDownload: false,
      chainWork: '',
      sizeOnDisk: 0,
      pruned: false,
      warnings: [],
    );
  }

  /// Replace the socket pool so a dead HTTP/2 connection is not reused.
  void recreateConnection() {
    final previous = _pool;
    _pool = closableUnaryHttpClient();
    previous.close();
  }
}
