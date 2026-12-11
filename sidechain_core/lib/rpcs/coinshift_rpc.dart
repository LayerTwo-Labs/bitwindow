import 'dart:convert';

import 'package:connectrpc/protobuf.dart';
import 'package:sidechain_core/rpcs/keepalive_http_client.dart';
import 'package:connectrpc/protocol/connect.dart' as connect;
import 'package:sidechain_core/auth/local_auth.dart';
import 'package:fixnum/fixnum.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/bitcoin.dart';
import 'package:sidechain_core/config/binaries.dart';
import 'package:sidechain_core/gen/coinshift/v1/coinshift.connect.client.dart';
import 'package:sidechain_core/gen/coinshift/v1/coinshift.pb.dart' as pb;
import 'package:sidechain_core/rpcs/orchestrator_rpc.dart';
import 'package:sidechain_core/rpcs/rpc_sidechain.dart';
import 'package:sidechain_core/rpcs/thunder_rpc.dart';
import 'package:sidechain_core/rpcs/thunder_utxo.dart';
import 'package:sidechain_core/models/btc_header.dart';
import 'package:sidechain_core/models/core_transaction.dart';

/// API to the CoinShift server, a fork of Thunder.
abstract class CoinShiftRPC extends ThunderRPC {
  CoinShiftRPC({required super.binaryType});

  @override
  bool get listsTransactions => false;

  /// The tip of the BTC header chain.
  Future<BtcHeaderInfo> getBtcHeaderTip();

  /// Best-chain BTC headers from [startHeight], ascending.
  Future<List<BtcHeaderInfo>> listBtcHeaders(int startHeight, int maxCount);

  /// Relays the new headers of the BTC guest in one transaction.
  Future<RelayBtcHeadersResult> relayBtcHeaders({int? maxHeaders, int? feeSats});

  /// Submits raw 80-byte headers in one transaction and returns its txid.
  Future<String> submitBtcHeaders(List<String> headersHex, {int? feeSats});
}

class CoinShiftLive extends CoinShiftRPC {
  @override
  final log = GetIt.I.get<Logger>();

  late CoinShiftServiceClient _client;

  CoinShiftLive() : super(binaryType: BinaryType.BINARY_TYPE_COINSHIFT) {
    final transport = connect.Transport(
      baseUrl: OrchestratorEndpoint.url,
      codec: const ProtoCodec(),
      httpClient: unaryHttpClient(),
      interceptors: [LocalAuth.interceptor()],
    );
    _client = CoinShiftServiceClient(transport);
  }

  @override
  Future<int> getBlockCount() async {
    final resp = await _client.getBlockCount(pb.GetBlockCountRequest());
    return resp.count.toInt();
  }

  @override
  Future<void> stopRPC() async {
    await _client.stop(pb.StopRequest());
  }

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    final paramsJson = params != null ? jsonEncode(params) : '';
    final resp = await _client.callRaw(pb.CallRawRequest(method: method, paramsJson: paramsJson));
    if (resp.resultJson.isEmpty) {
      return null;
    }
    return jsonDecode(resp.resultJson);
  }

  @override
  Future<String> getDepositAddress() async {
    final resp = await _client.getNewAddress(pb.GetNewAddressRequest());
    return formatDepositAddress(resp.address, chain.slot);
  }

  @override
  Future<String> getSideAddress() async {
    final resp = await _client.getNewAddress(pb.GetNewAddressRequest());
    return resp.address;
  }

  @override
  Future<List<CoreTransaction>> listTransactions() async => [];

  @override
  Future<String> withdraw(String address, int amountSats, int sidechainFeeSats, int mainchainFeeSats) async {
    final resp = await _client.withdraw(
      pb.WithdrawRequest(
        address: address,
        amountSats: Int64(amountSats),
        sideFeeSats: Int64(sidechainFeeSats),
        mainFeeSats: Int64(mainchainFeeSats),
      ),
    );
    return resp.txid;
  }

  @override
  Future<String> sideSend(String address, double amount, bool subtractFeeFromAmount) async {
    final resp = await _client.transfer(
      pb.TransferRequest(
        address: address,
        amountSats: Int64(btcToSatoshi(amount).toInt()),
        feeSats: Int64(btcToSatoshi(0.00001).toInt()),
      ),
    );
    return resp.txid;
  }

  @override
  Future<double> getSidechainWealth() async {
    final resp = await _client.getSidechainWealth(pb.GetSidechainWealthRequest());
    return satoshiToBTC(resp.sats.toInt());
  }

  @override
  Future<String> createDeposit(String address, double amount, double fee) async {
    final resp = await _client.createDeposit(
      pb.CreateDepositRequest(
        address: address,
        valueSats: Int64(btcToSatoshi(amount).toInt()),
        feeSats: Int64(btcToSatoshi(fee).toInt()),
      ),
    );
    return resp.txid;
  }

  @override
  Future<PendingWithdrawalBundle?> getPendingWithdrawalBundle() async {
    final resp = await _client.getPendingWithdrawalBundle(pb.GetPendingWithdrawalBundleRequest());
    if (resp.bundleJson.isEmpty) {
      return null;
    }
    final decoded = jsonDecode(resp.bundleJson);
    if (decoded == null) {
      return null;
    }
    return PendingWithdrawalBundle.fromMap(decoded as Map<String, dynamic>);
  }

  @override
  Future<void> connectPeer(String peerAddress) async {
    await _client.connectPeer(pb.ConnectPeerRequest(address: peerAddress));
  }

  @override
  Future<List<Map<String, dynamic>>> listPeers() async {
    final resp = await _client.listPeers(pb.ListPeersRequest());
    if (resp.peersJson.isEmpty) {
      return [];
    }
    return (jsonDecode(resp.peersJson) as List<dynamic>).cast<Map<String, dynamic>>();
  }

  @override
  Future<BmmResult> mine(int feeSats) async {
    final resp = await _client.mine(pb.MineRequest(feeSats: Int64(feeSats)));
    return BmmResult.fromMap(jsonDecode(resp.bmmResultJson));
  }

  @override
  Future<Map<String, dynamic>?> getBlock(String hash) async {
    final resp = await _client.getBlock(pb.GetBlockRequest(hash: hash));
    if (resp.blockJson.isEmpty) {
      return null;
    }
    return jsonDecode(resp.blockJson) as Map<String, dynamic>;
  }

  @override
  Future<String?> getBestMainchainBlockHash() async {
    final resp = await _client.getBestMainchainBlockHash(pb.GetBestMainchainBlockHashRequest());
    return resp.hash.isEmpty ? null : resp.hash;
  }

  @override
  Future<String?> getBestSidechainBlockHash() async {
    final resp = await _client.getBestSidechainBlockHash(pb.GetBestSidechainBlockHashRequest());
    return resp.hash.isEmpty ? null : resp.hash;
  }

  @override
  Future<String> getBMMInclusions(String blockHash) async {
    final resp = await _client.getBmmInclusions(pb.GetBmmInclusionsRequest(blockHash: blockHash));
    return resp.inclusions;
  }

  @override
  Future<List<SidechainUTXO>> listUTXOs() async {
    final resp = await _client.getWalletUtxos(pb.GetWalletUtxosRequest());
    if (resp.utxosJson.isEmpty) {
      return [];
    }
    return SidechainUTXO.fromJsonList(jsonDecode(resp.utxosJson) as List<dynamic>);
  }

  @override
  Future<List<SidechainUTXO>> listAllUTXOs() async {
    final resp = await _client.listUtxos(pb.ListUtxosRequest());
    if (resp.utxosJson.isEmpty) {
      return [];
    }
    return SidechainUTXO.fromJsonList(jsonDecode(resp.utxosJson) as List<dynamic>);
  }

  @override
  Future<void> removeFromMempool(String txid) async {
    await _client.removeFromMempool(pb.RemoveFromMempoolRequest(txid: txid));
  }

  @override
  Future<int?> getLatestFailedWithdrawalBundleHeight() async {
    final resp = await _client.getLatestFailedWithdrawalBundleHeight(pb.GetLatestFailedWithdrawalBundleHeightRequest());
    return resp.height == 0 ? null : resp.height.toInt();
  }

  @override
  Future<String> generateMnemonic() async {
    final resp = await _client.generateMnemonic(pb.GenerateMnemonicRequest());
    return resp.mnemonic;
  }

  @override
  Future<void> setSeedFromMnemonic(String mnemonic) async {
    await _client.setSeedFromMnemonic(pb.SetSeedFromMnemonicRequest(mnemonic: mnemonic));
  }

  @override
  Future<BtcHeaderInfo> getBtcHeaderTip() async =>
      BtcHeaderInfo.fromJson(await callRAW('btc_header_tip', []) as Map<String, dynamic>);

  @override
  Future<List<BtcHeaderInfo>> listBtcHeaders(int startHeight, int maxCount) async {
    final rows = await callRAW('btc_headers', [startHeight, maxCount]) as List<dynamic>? ?? [];
    return [for (final row in rows) BtcHeaderInfo.fromJson(row as Map<String, dynamic>)];
  }

  @override
  Future<RelayBtcHeadersResult> relayBtcHeaders({int? maxHeaders, int? feeSats}) async =>
      RelayBtcHeadersResult.fromJson(
        await callRAW('relay_btc_headers', [maxHeaders, feeSats]) as Map<String, dynamic>,
      );

  @override
  Future<String> submitBtcHeaders(List<String> headersHex, {int? feeSats}) async =>
      await callRAW('submit_btc_headers', [headersHex, feeSats]) as String;
}
