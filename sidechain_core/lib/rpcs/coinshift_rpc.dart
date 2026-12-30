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
import 'package:sidechain_core/models/swap.dart';

/// API to the CoinShift server, a fork of Thunder.
abstract class CoinShiftRPC extends ThunderRPC {
  CoinShiftRPC({required super.binaryType});

  @override
  bool get listsTransactions => false;

  /// The tip of the BTC header chain.
  Future<BtcHeaderInfo> getBtcHeaderTip();

  /// Which BTC header chain this node tracks (test or real) and its source's tip.
  Future<BtcChainInfo> getBtcChainInfo();

  /// Best-chain BTC headers from [startHeight], ascending.
  Future<List<BtcHeaderInfo>> listBtcHeaders(int startHeight, int maxCount);

  /// Relays the source's new BTC headers in one bare transaction: no inputs, no outputs, no fee.
  Future<RelayBtcHeadersResult> relayBtcHeaders({int? maxHeaders});

  /// Submits raw 80-byte headers in one bare transaction (no fee) and returns its txid.
  Future<String> submitBtcHeaders(List<String> headersHex);

  /// The tip of the LTC header chain.
  Future<BtcHeaderInfo> getLtcHeaderTip();

  /// Which LTC header chain this node tracks (test or real) and its source's tip.
  Future<BtcChainInfo> getLtcChainInfo();

  /// Best-chain LTC headers from [startHeight], ascending.
  Future<List<BtcHeaderInfo>> listLtcHeaders(int startHeight, int maxCount);

  /// Relays new real LTC headers from the node's source, or in test mode forges [maxHeaders] (default 6) and
  /// relays them, in one transaction.
  Future<RelayBtcHeadersResult> relayLtcHeaders({int? maxHeaders});

  /// The tip of the BCH header chain.
  Future<BtcHeaderInfo> getBchHeaderTip();

  /// Which BCH header chain this node tracks (test or real) and its source's tip.
  Future<BtcChainInfo> getBchChainInfo();

  /// Best-chain BCH headers from [startHeight], ascending.
  Future<List<BtcHeaderInfo>> listBchHeaders(int startHeight, int maxCount);

  /// Relays new real BCH headers from the node's source, or in test mode forges [maxHeaders] (default 6) and
  /// relays them, in one transaction.
  Future<RelayBtcHeadersResult> relayBchHeaders({int? maxHeaders});

  /// The tip of the XMR header chain.
  Future<XmrHeaderInfo> getXmrHeaderTip();

  /// CoinShift's XMR header chain (real Monero headers from a checkpoint) and its monerod's tip.
  Future<BtcChainInfo> getXmrChainInfo();

  /// Best-chain XMR headers from [startHeight], ascending.
  Future<List<XmrHeaderInfo>> listXmrHeaders(int startHeight, int maxCount);

  /// Relays new real XMR headers from the node's monerod (at most 100) in one transaction.
  Future<RelayBtcHeadersResult> relayXmrHeaders({int? maxHeaders});

  /// The wallet balance with its swap parts.
  Future<CoinShiftWalletBalance> getWalletBalance();

  Future<SwapParams> getSwapParams();

  /// Every unreserved offer.
  Future<List<SwapOffer>> listSwapOffers();

  /// Every reservation in state.
  Future<List<SwapReservation>> listSwapReservations();

  Future<SwapReservation?> getSwapReservation(String id);

  /// Every reservation this wallet has seen, newest first.
  Future<List<SwapHistoryEntry>> listSwapHistory();

  Future<SwapTxResult> createSwapOffer({
    required int escrowSats,
    required int btcSats,
    int? reserveUntil,
    int? bondSats,
    int? window,
    int? minConfs,
    int? feeSats,
  });

  Future<SwapTxResult> cancelSwapOffer(String id, {int? feeSats});

  Future<SwapTxResult> modifySwapOffer(
    String id, {
    int? btcSats,
    int? bondSats,
    int? window,
    int? minConfs,
    int? reserveUntil,
    int? feeSats,
  });

  /// Reserves an offer; the result id is the reservation id.
  Future<SwapTxResult> reserveSwapOffer(
    String id, {
    int? payDeadline,
    int? maxProveFeeSats,
    int? feeSats,
    bool? rush,
    bool? acceptDust,
  });

  /// The only source of a reservation's payment address.
  Future<SwapPaymentInstructions> getSwapPaymentInstructions(String id, {int? realBtcTip, bool? rush});

  /// Stores the BTC payment; the wallet then relays and proves on its own.
  Future<void> markSwapPaid(String id, String btcTxid, {int? vout});

  Future<SwapTxResult> proveSwapPayment(String id, String btcTxid, {int? vout, int? feeSats});

  Future<SwapTxResult> reclaimSwap(String id, {SwapReclaimMode? mode, int? reserveUntil, int? feeSats});

  Future<SwapBtcBalance> getSwapBtcBalance();

  Future<SwapDescriptorExport> exportSwapOfferDescriptor(String id);

  /// Regtest: pays the reservation from the BTC guest wallet.
  Future<SwapGuestTxResult> payFromBtcGuest(String id, {bool? force});

  /// Regtest: sweeps the offer account's BTC into the guest wallet.
  Future<SwapGuestTxResult> sweepToBtcGuest(String id);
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
  Future<BtcChainInfo> getBtcChainInfo() async =>
      BtcChainInfo.fromJson(await callRAW('btc_chain_info', []) as Map<String, dynamic>);

  @override
  Future<List<BtcHeaderInfo>> listBtcHeaders(int startHeight, int maxCount) async {
    final rows = await callRAW('btc_headers', [startHeight, maxCount]) as List<dynamic>? ?? [];
    return [for (final row in rows) BtcHeaderInfo.fromJson(row as Map<String, dynamic>)];
  }

  @override
  Future<RelayBtcHeadersResult> relayBtcHeaders({int? maxHeaders}) async => RelayBtcHeadersResult.fromJson(
    await callRAW('relay_btc_headers', [maxHeaders]) as Map<String, dynamic>,
  );

  @override
  Future<String> submitBtcHeaders(List<String> headersHex) async =>
      await callRAW('submit_btc_headers', [headersHex]) as String;

  @override
  Future<BtcHeaderInfo> getLtcHeaderTip() async =>
      BtcHeaderInfo.fromJson(await callRAW('ltc_header_tip', []) as Map<String, dynamic>);

  @override
  Future<BtcChainInfo> getLtcChainInfo() async =>
      BtcChainInfo.fromJson(await callRAW('ltc_chain_info', []) as Map<String, dynamic>);

  @override
  Future<List<BtcHeaderInfo>> listLtcHeaders(int startHeight, int maxCount) async {
    final rows = await callRAW('ltc_headers', [startHeight, maxCount]) as List<dynamic>? ?? [];
    return [for (final row in rows) BtcHeaderInfo.fromJson(row as Map<String, dynamic>)];
  }

  @override
  Future<RelayBtcHeadersResult> relayLtcHeaders({int? maxHeaders}) async => RelayBtcHeadersResult.fromJson(
    await callRAW('relay_ltc_headers', [maxHeaders]) as Map<String, dynamic>,
  );

  @override
  Future<BtcHeaderInfo> getBchHeaderTip() async =>
      BtcHeaderInfo.fromJson(await callRAW('bch_header_tip', []) as Map<String, dynamic>);

  @override
  Future<BtcChainInfo> getBchChainInfo() async =>
      BtcChainInfo.fromJson(await callRAW('bch_chain_info', []) as Map<String, dynamic>);

  @override
  Future<List<BtcHeaderInfo>> listBchHeaders(int startHeight, int maxCount) async {
    final rows = await callRAW('bch_headers', [startHeight, maxCount]) as List<dynamic>? ?? [];
    return [for (final row in rows) BtcHeaderInfo.fromJson(row as Map<String, dynamic>)];
  }

  @override
  Future<RelayBtcHeadersResult> relayBchHeaders({int? maxHeaders}) async => RelayBtcHeadersResult.fromJson(
    await callRAW('relay_bch_headers', [maxHeaders]) as Map<String, dynamic>,
  );

  @override
  Future<XmrHeaderInfo> getXmrHeaderTip() async =>
      XmrHeaderInfo.fromJson(await callRAW('xmr_header_tip', []) as Map<String, dynamic>);

  @override
  Future<BtcChainInfo> getXmrChainInfo() async =>
      BtcChainInfo.fromJson(await callRAW('xmr_chain_info', []) as Map<String, dynamic>);

  @override
  Future<List<XmrHeaderInfo>> listXmrHeaders(int startHeight, int maxCount) async {
    final rows = await callRAW('xmr_headers', [startHeight, maxCount]) as List<dynamic>? ?? [];
    return [for (final row in rows) XmrHeaderInfo.fromJson(row as Map<String, dynamic>)];
  }

  @override
  Future<RelayBtcHeadersResult> relayXmrHeaders({int? maxHeaders}) async => RelayBtcHeadersResult.fromJson(
    await callRAW('relay_xmr_headers', [maxHeaders]) as Map<String, dynamic>,
  );

  Future<Map<String, dynamic>> _object(String method, List<Object?> params) async =>
      await callRAW(method, params) as Map<String, dynamic>;

  Future<List<Map<String, dynamic>>> _rows(String method) async =>
      (await callRAW(method, []) as List<dynamic>? ?? []).cast<Map<String, dynamic>>();

  Future<SwapTxResult> _tx(String method, List<Object?> params) async =>
      SwapTxResult.fromJson(await _object(method, params));

  @override
  Future<CoinShiftWalletBalance> getWalletBalance() async =>
      CoinShiftWalletBalance.fromJson(await _object('balance', []));

  @override
  Future<SwapParams> getSwapParams() async => SwapParams.fromJson(await _object('swap_params', []));

  @override
  Future<List<SwapOffer>> listSwapOffers() async => (await _rows('swap_offers')).map(SwapOffer.fromJson).toList();

  @override
  Future<List<SwapReservation>> listSwapReservations() async =>
      (await _rows('swap_reservations')).map(SwapReservation.fromJson).toList();

  @override
  Future<SwapReservation?> getSwapReservation(String id) async {
    final json = await callRAW('swap_reservation', [id]);
    return json == null ? null : SwapReservation.fromJson(json as Map<String, dynamic>);
  }

  @override
  Future<List<SwapHistoryEntry>> listSwapHistory() async =>
      (await _rows('swap_history')).map(SwapHistoryEntry.fromJson).toList();

  @override
  Future<SwapTxResult> createSwapOffer({
    required int escrowSats,
    required int btcSats,
    int? reserveUntil,
    int? bondSats,
    int? window,
    int? minConfs,
    int? feeSats,
  }) => _tx('swap_create_offer', [escrowSats, btcSats, reserveUntil, bondSats, window, minConfs, feeSats]);

  @override
  Future<SwapTxResult> cancelSwapOffer(String id, {int? feeSats}) => _tx('swap_cancel_offer', [id, feeSats]);

  @override
  Future<SwapTxResult> modifySwapOffer(
    String id, {
    int? btcSats,
    int? bondSats,
    int? window,
    int? minConfs,
    int? reserveUntil,
    int? feeSats,
  }) => _tx('swap_modify_offer', [id, btcSats, bondSats, window, minConfs, reserveUntil, feeSats]);

  @override
  Future<SwapTxResult> reserveSwapOffer(
    String id, {
    int? payDeadline,
    int? maxProveFeeSats,
    int? feeSats,
    bool? rush,
    bool? acceptDust,
  }) => _tx('swap_reserve', [id, payDeadline, maxProveFeeSats, feeSats, rush, acceptDust]);

  @override
  Future<SwapPaymentInstructions> getSwapPaymentInstructions(String id, {int? realBtcTip, bool? rush}) async =>
      SwapPaymentInstructions.fromJson(await _object('swap_payment_instructions', [id, realBtcTip, rush]));

  @override
  Future<void> markSwapPaid(String id, String btcTxid, {int? vout}) async {
    await callRAW('swap_mark_paid', [id, btcTxid, vout]);
  }

  @override
  Future<SwapTxResult> proveSwapPayment(String id, String btcTxid, {int? vout, int? feeSats}) =>
      _tx('swap_prove', [id, btcTxid, vout, feeSats]);

  @override
  Future<SwapTxResult> reclaimSwap(String id, {SwapReclaimMode? mode, int? reserveUntil, int? feeSats}) =>
      _tx('swap_reclaim', [id, mode?.name, reserveUntil, feeSats]);

  @override
  Future<SwapBtcBalance> getSwapBtcBalance() async => SwapBtcBalance.fromJson(await _object('swap_btc_balance', []));

  @override
  Future<SwapDescriptorExport> exportSwapOfferDescriptor(String id) async =>
      SwapDescriptorExport.fromJson(await _object('swap_export_offer_descriptor', [id]));

  @override
  Future<SwapGuestTxResult> payFromBtcGuest(String id, {bool? force}) async =>
      SwapGuestTxResult.fromJson(await _object('swap_regtest_pay_from_guest', [id, force]));

  @override
  Future<SwapGuestTxResult> sweepToBtcGuest(String id) async =>
      SwapGuestTxResult.fromJson(await _object('swap_regtest_sweep_to_guest', [id]));
}
