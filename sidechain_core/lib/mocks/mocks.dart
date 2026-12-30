import 'dart:io';
import 'dart:ui';

import 'package:logger/logger.dart';
import 'package:sidechain_core/gen/cusf/mainchain/v1/block_producer.connect.client.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as explorer_pb;
import 'package:sidechain_core/gen/notification/v1/notification.pb.dart';
import 'package:sidechain_core/sidechain_core.dart';

class MockBitcoindConnection extends BitcoindConnection {
  MockBitcoindConnection() : super();

  bool _connected = false;
  bool _initializing = false;
  bool _stopping = false;
  String? _error;

  @override
  bool get connected => _connected;
  @override
  bool get initializingBinary => _initializing;
  @override
  bool get stoppingBinary => _stopping;
  @override
  String? get connectionError => _error;

  void setConnected(bool value) {
    _connected = value;
    notifyListeners();
  }

  void setInitializing(bool value) {
    _initializing = value;
    notifyListeners();
  }

  void setStopping(bool value) {
    _stopping = value;
    notifyListeners();
  }

  void setError(String? value) {
    _error = value;
    notifyListeners();
  }

  @override
  Future<void> stopRPC() async {}

  @override
  Future<(double, double)> balance() {
    return Future.value((0.0, 0.0));
  }

  @override
  Future<List<String>> binaryArgs() {
    return Future.value([]);
  }
}

class MockEnforcerRPC extends EnforcerRPC {
  MockEnforcerRPC() : super(binaryType: BinaryType.BINARY_TYPE_ENFORCER);

  bool _connected = false;
  bool _initializing = false;
  bool _stopping = false;
  String? _error;

  @override
  bool get connected => _connected;
  @override
  bool get initializingBinary => _initializing;
  @override
  bool get stoppingBinary => _stopping;
  @override
  String? get connectionError => _error;

  void setConnected(bool value) {
    _connected = value;
    notifyListeners();
  }

  void setInitializing(bool value) {
    _initializing = value;
    notifyListeners();
  }

  void setStopping(bool value) {
    _stopping = value;
    notifyListeners();
  }

  void setError(String? value) {
    _error = value;
    notifyListeners();
  }

  @override
  Future<void> stopRPC() async {}

  @override
  Future<(double, double)> balance() {
    return Future.value((0.0, 0.0));
  }

  @override
  Future<List<String>> binaryArgs() {
    return Future.value([]);
  }

  @override
  ValidatorServiceClient get validator => throw UnimplementedError();
  @override
  MiningServiceClient get mining => throw UnimplementedError();
  @override
  BlockProducerServiceClient get blockProducer => throw UnimplementedError();

  @override
  Future<BlockchainInfo> getBlockchainInfo() {
    throw UnimplementedError();
  }

  @override
  Future<dynamic> callRAW(String url, [String body = '{}']) {
    return Future.value(null);
  }

  @override
  List<String> getMethods() {
    return [];
  }

  @override
  Future<Map<String, dynamic>> getBlockTemplate() {
    return Future.value({
      'version': 4,
      'height': 100,
      'transactions': [],
      'coinbasevalue': 5000000000,
    });
  }
}

class MockBitwindowRPC extends BitwindowRPC {
  MockBitwindowRPC() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  bool _connected = false;
  bool _initializing = false;
  bool _stopping = false;
  String? _error;

  @override
  WalletAPI get wallet => throw UnimplementedError();
  @override
  BitwindowAPI get bitwindowd => throw UnimplementedError();
  @override
  DrivechainAPI get drivechain => throw UnimplementedError();
  @override
  MiscAPI get misc => throw UnimplementedError();
  @override
  M4API get m4 => throw UnimplementedError();
  @override
  NotificationAPI get notifications => throw UnimplementedError();
  @override
  BitDriveAPI get bitdrive => throw UnimplementedError();
  @override
  MultisigAPI get multisig => throw UnimplementedError();
  @override
  WalletPsbtAPI get walletpsbt => throw UnimplementedError();
  @override
  ConsolidationAPI get consolidation => throw UnimplementedError();
  @override
  UtilsAPI get utils => throw UnimplementedError();
  @override
  Stream<WatchResponse> get notificationStream =>
      Stream.periodic(const Duration(seconds: 1)).map((_) => WatchResponse());

  @override
  bool get connected => _connected;
  @override
  bool get initializingBinary => _initializing;
  @override
  bool get stoppingBinary => _stopping;
  @override
  String? get connectionError => _error;

  void setConnected(bool value) {
    _connected = value;
    notifyListeners();
  }

  void setInitializing(bool value) {
    _initializing = value;
    notifyListeners();
  }

  void setStopping(bool value) {
    _stopping = value;
    notifyListeners();
  }

  void setError(String? value) {
    _error = value;
    notifyListeners();
  }

  @override
  Future<void> stopRPC() async {}

  @override
  Future<(double, double)> balance() {
    return Future.value((0.0, 0.0));
  }

  @override
  Future<List<String>> binaryArgs() {
    return Future.value([]);
  }

  @override
  Future<BlockchainInfo> getBlockchainInfo() {
    throw UnimplementedError();
  }

  @override
  Future<dynamic> callRAW(String url, [String body = '{}']) {
    return Future.value(null);
  }

  @override
  List<String> getMethods() {
    return [];
  }
}

class MockBbcRPC extends BbcRPC {
  MockBbcRPC() : super(binaryType: BinaryType.BINARY_TYPE_BBC);

  bool _connected = false;

  @override
  bool get connected => _connected;

  void setConnected(bool value) {
    _connected = value;
    notifyListeners();
  }

  @override
  Future<BbcPegInfo> getPegInfo() async => const BbcPegInfo(synced: false);

  @override
  Future<String> getMainchainTip() async => '';

  @override
  Future<String?> getBmmCommitment(String mainchainBlockHash) async => null;

  @override
  Future<(double, double)> balance() async => (0.0, 0.0);

  @override
  Future<List<String>> binaryArgs() async => [];

  @override
  Future<int> getBlockCount() async => 0;

  @override
  Future<BlockchainInfo> getBlockchainInfo() async => BlockchainInfo(
    chain: 'regtest',
    blocks: 0,
    headers: 0,
    bestBlockHash: '',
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

  @override
  List<String> getMethods() => [];

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async => null;

  @override
  Future<void> stopRPC() async {}

  @override
  Future<String> getDepositAddress() async => formatDepositAddress('bcrt1qmock', 1);

  @override
  Future<String> getSideAddress() async => 'bcrt1qmock';

  @override
  Future<double> sideEstimateFee() async => 0.00001;

  @override
  Future<String> sideSend(String address, double amount, bool subtractFeeFromAmount) async => '';

  @override
  Future<List<SidechainUTXO>> listUTXOs() async => [];

  @override
  Future<List<SidechainUTXO>> listAllUTXOs() async => [];

  @override
  Future<List<CoreTransaction>> listTransactions() async => [];

  @override
  Future<BmmResult> mine(int feeSats) async => throw UnsupportedError('blind-merge-mined');

  @override
  Future<PendingWithdrawalBundle?> getPendingWithdrawalBundle() async => throw UnsupportedError('withdrawals unwired');

  @override
  Future<int?> getLatestFailedWithdrawalBundleHeight() async => throw UnsupportedError('withdrawals unwired');

  @override
  Future<String> withdraw(String address, int amountSats, int sidechainFeeSats, int mainchainFeeSats) async =>
      throw UnsupportedError('withdrawals unwired');
}

class MockThunderRPC extends ThunderRPC {
  MockThunderRPC({super.binaryType = BinaryType.BINARY_TYPE_THUNDER});

  bool _connected = false;
  bool _initializing = false;
  bool _stopping = false;
  String? _error;

  @override
  bool get connected => _connected;
  @override
  bool get initializingBinary => _initializing;
  @override
  bool get stoppingBinary => _stopping;
  @override
  String? get connectionError => _error;

  void setConnected(bool value) {
    _connected = value;
    notifyListeners();
  }

  void setInitializing(bool value) {
    _initializing = value;
    notifyListeners();
  }

  void setStopping(bool value) {
    _stopping = value;
    notifyListeners();
  }

  void setError(String? value) {
    _error = value;
    notifyListeners();
  }

  @override
  Future<void> stopRPC() async {}

  @override
  Future<(double, double)> balance() {
    return Future.value((0.0, 0.0));
  }

  @override
  Future<List<String>> binaryArgs() {
    return Future.value([]);
  }

  @override
  Future<int> getBlockCount() {
    return Future.value(0);
  }

  @override
  Future<BlockchainInfo> getBlockchainInfo() {
    throw UnimplementedError();
  }

  @override
  List<String> getMethods() {
    return thunderRPCMethods;
  }

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    return;
  }

  @override
  Future<String> getDepositAddress() {
    return Future.value('tb1qxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx');
  }

  @override
  Future<String> getSideAddress() {
    return Future.value('tb1qyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy');
  }

  @override
  Future<List<CoreTransaction>> listTransactions() {
    return Future.value([]);
  }

  @override
  Future<String> withdraw(
    String address,
    int amountSats,
    int sidechainFeeSats,
    int mainchainFeeSats,
  ) {
    return Future.value('txid_mainchain_send_1234');
  }

  @override
  Future<double> sideEstimateFee() {
    return Future.value(0.00001);
  }

  @override
  Future<String> sideSend(
    String address,
    double amount,
    bool subtractFeeFromAmount,
  ) {
    return Future.value('txid_sidechain_send_5678');
  }

  @override
  Future<void> connectPeer(String peerAddress) async {
    return;
  }

  @override
  Future<String> createDeposit(String address, double amount, double fee) {
    return Future.value('txid_create_deposit_1234');
  }

  @override
  Future<String> generateMnemonic() {
    return Future.value('mnemonic_generate_1234');
  }

  @override
  Future<String> getBMMInclusions(String blockHash) {
    return Future.value('txid_get_bmm_inclusions_1234');
  }

  @override
  Future<String?> getBestMainchainBlockHash() {
    return Future.value('blockhash_get_best_mainchain_1234');
  }

  @override
  Future<String?> getBestSidechainBlockHash() {
    return Future.value('blockhash_get_best_sidechain_1234');
  }

  @override
  Future<Map<String, dynamic>?> getBlock(String hash) {
    return Future.value({'block': 'block_get_1234'});
  }

  @override
  Future<int?> getLatestFailedWithdrawalBundleHeight() {
    return Future.value(1234);
  }

  @override
  Future<PendingWithdrawalBundle?> getPendingWithdrawalBundle() {
    return Future.value(PendingWithdrawalBundle.empty());
  }

  @override
  Future<double> getSidechainWealth() {
    return Future.value(1234.56);
  }

  @override
  Future<List<Map<String, dynamic>>> listPeers() {
    return Future.value([]);
  }

  @override
  Future<List<SidechainUTXO>> listUTXOs() {
    return Future.value([]);
  }

  @override
  Future<List<SidechainUTXO>> listAllUTXOs() {
    return Future.value([]);
  }

  @override
  Future<BmmResult> mine(int feeSats) async {
    return BmmResult.empty();
  }

  @override
  Future<void> removeFromMempool(String txid) async {
    return;
  }

  @override
  Future<void> setSeedFromMnemonic(String mnemonic) async {
    return;
  }
}

class MockTruthcoinRPC extends TruthcoinRPC {
  MockTruthcoinRPC() : super(binaryType: BinaryType.BINARY_TYPE_TRUTHCOIN);

  bool _connected = false;
  bool _initializing = false;
  bool _stopping = false;
  String? _error;

  @override
  bool get connected => _connected;
  @override
  bool get initializingBinary => _initializing;
  @override
  bool get stoppingBinary => _stopping;
  @override
  String? get connectionError => _error;

  void setConnected(bool value) {
    _connected = value;
    notifyListeners();
  }

  void setInitializing(bool value) {
    _initializing = value;
    notifyListeners();
  }

  void setStopping(bool value) {
    _stopping = value;
    notifyListeners();
  }

  void setError(String? value) {
    _error = value;
    notifyListeners();
  }

  @override
  Future<void> stopRPC() async {}

  @override
  Future<(double, double)> balance() {
    return Future.value((0.0, 0.0));
  }

  @override
  Future<List<String>> binaryArgs() {
    return Future.value([]);
  }

  @override
  Future<int> getBlockCount() {
    return Future.value(0);
  }

  @override
  Future<BlockchainInfo> getBlockchainInfo() {
    throw UnimplementedError();
  }

  @override
  List<String> getMethods() {
    return truthcoinRPCMethods;
  }

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    return;
  }

  @override
  Future<String> getDepositAddress() {
    return Future.value('tb1qxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx');
  }

  @override
  Future<String> getSideAddress() {
    return Future.value('tb1qyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy');
  }

  @override
  Future<List<CoreTransaction>> listTransactions() {
    return Future.value([]);
  }

  @override
  Future<String> withdraw(
    String address,
    int amountSats,
    int sidechainFeeSats,
    int mainchainFeeSats,
  ) {
    return Future.value('txid_mainchain_send_1234');
  }

  @override
  Future<String> sideSend(
    String address,
    double amount,
    bool subtractFeeFromAmount,
  ) {
    return Future.value('txid_sidechain_send_5678');
  }

  @override
  Future<void> connectPeer(String peerAddress) async {
    return;
  }

  @override
  Future<String> createDeposit(String address, double amount, double fee) {
    return Future.value('txid_create_deposit_1234');
  }

  @override
  Future<String> generateMnemonic() {
    return Future.value('mnemonic_generate_1234');
  }

  @override
  Future<String> getBMMInclusions(String blockHash) {
    return Future.value('txid_get_bmm_inclusions_1234');
  }

  @override
  Future<String?> getBestMainchainBlockHash() {
    return Future.value('blockhash_get_best_mainchain_1234');
  }

  @override
  Future<String?> getBestSidechainBlockHash() {
    return Future.value('blockhash_get_best_sidechain_1234');
  }

  @override
  Future<Map<String, dynamic>?> getBlock(String hash) {
    return Future.value({'block': 'block_get_1234'});
  }

  @override
  Future<int?> getLatestFailedWithdrawalBundleHeight() {
    return Future.value(1234);
  }

  @override
  Future<PendingWithdrawalBundle?> getPendingWithdrawalBundle() {
    return Future.value(PendingWithdrawalBundle.empty());
  }

  @override
  Future<double> getSidechainWealth() {
    return Future.value(1234.56);
  }

  @override
  Future<List<Map<String, dynamic>>> listPeers() {
    return Future.value([]);
  }

  @override
  Future<List<SidechainUTXO>> listUTXOs() {
    return Future.value([]);
  }

  @override
  Future<List<SidechainUTXO>> listAllUTXOs() {
    return Future.value([]);
  }

  @override
  Future<BmmResult> mine(int feeSats) async {
    return BmmResult.empty();
  }

  @override
  Future<void> removeFromMempool(String txid) async {
    return;
  }

  @override
  Future<void> setSeedFromMnemonic(String mnemonic) async {
    return;
  }

  // Prediction Markets
  @override
  Future<Map<String, dynamic>> calculateInitialLiquidity({
    required double beta,
    int? numOutcomes,
    String? dimensions,
  }) {
    return Future.value({'liquidity': 0});
  }

  @override
  Future<String> marketCreate({
    required String title,
    required String description,
    required String dimensions,
    int? feeRate,
    double? beta,
    int? initialLiquidity,
    double? tradingFee,
    List<String>? tags,
    List<String>? categoryTxids,
    List<String>? residualNames,
    int? maxListingFeeSats,
  }) {
    return Future.value('market_create_1234');
  }

  @override
  Future<List<Map<String, dynamic>>> marketList() {
    return Future.value([]);
  }

  @override
  Future<Map<String, dynamic>?> marketGet(String marketId) {
    return Future.value(null);
  }

  @override
  Future<List<Map<String, dynamic>>?> marketPriceHistory(String marketId) {
    return Future.value(null);
  }

  @override
  Future<Map<String, dynamic>> marketBuy({
    required String marketId,
    required int outcomeIndex,
    required double sharesAmount,
    bool? dryRun,
    int? maxCost,
  }) {
    return Future.value({'txid': 'market_buy_1234'});
  }

  @override
  Future<Map<String, dynamic>> marketSell({
    required String marketId,
    required int outcomeIndex,
    required int sharesAmount,
    required String sellerAddress,
    bool? dryRun,
    int? minProceeds,
  }) {
    return Future.value({'txid': 'market_sell_1234'});
  }

  @override
  Future<Map<String, dynamic>> marketPositions({
    String? address,
    String? marketId,
  }) {
    return Future.value({});
  }

  @override
  Future<String> marketAmplifyBeta({
    required String marketId,
    required int amountSats,
  }) {
    return Future.value('market_amplify_beta_1234');
  }

  // Slots
  @override
  Future<Map<String, dynamic>> slotStatus() {
    return Future.value({});
  }

  @override
  Future<List<Map<String, dynamic>>> slotList({int? period, String? status}) {
    return Future.value([]);
  }

  @override
  Future<Map<String, dynamic>?> slotGet(String slotId) {
    return Future.value(null);
  }

  @override
  Future<String> slotClaim({
    int? feeRate,
    required int periodIndex,
    required int slotIndex,
    required String question,
    required bool isStandard,
    bool? isScaled,
    int? min,
    int? max,
  }) {
    return Future.value('slot_claim_1234');
  }

  @override
  Future<String> slotClaimCategory({
    required List<Map<String, dynamic>> slots,
    required bool isStandard,
    int? feeRate,
  }) {
    return Future.value('slot_claim_category_1234');
  }

  // Voting
  @override
  Future<String> getVoterAddress() {
    return Future.value('');
  }

  @override
  Future<Map<String, dynamic>?> voteVoter(String address) {
    return Future.value(null);
  }

  @override
  Future<List<Map<String, dynamic>>> voteVoters() {
    return Future.value([]);
  }

  @override
  Future<String> voteSubmit({
    required List<Map<String, dynamic>> votes,
    int? feeRate,
    String? voter,
  }) {
    return Future.value('vote_submit_1234');
  }

  @override
  Future<List<Map<String, dynamic>>> voteList({
    String? voter,
    String? decisionId,
    int? periodId,
  }) {
    return Future.value([]);
  }

  @override
  Future<Map<String, dynamic>?> votePeriod({int? periodId}) {
    return Future.value(null);
  }

  @override
  Future<Map<String, dynamic>> voteSimulate(Map<String, dynamic> scenario) {
    return Future.value({});
  }

  // Votecoin
  @override
  Future<String> votecoinTransfer({
    required String dest,
    required int amount,
    int? feeRate,
    String? memo,
  }) {
    return Future.value('votecoin_transfer_1234');
  }

  @override
  Future<int> votecoinBalance(String address) {
    return Future.value(0);
  }

  @override
  Future<String> transferVotecoin({
    required String dest,
    required int amount,
    int? feeRate,
    String? memo,
    String? sender,
  }) {
    return Future.value('transfer_votecoin_1234');
  }

  @override
  Future<String> importPrivateKey(String privateKeyHex) => Future.value('imported_address_1234');

  @override
  Future<List<Map<String, dynamic>>> voterAddresses() => Future.value([]);

  @override
  Future<String> voteReveal({required int votingPeriod, int? feeRate, String? voter}) =>
      Future.value('vote_reveal_1234');

  @override
  Future<String> marketSendShares({
    required String marketId,
    required int outcomeIndex,
    required int shares,
    required String sender,
    required String dest,
    int? feeRate,
  }) => Future.value('send_shares_1234');

  @override
  Future<Map<String, dynamic>> channelListMine() => Future.value({'channels': [], 'pending_opens': []});

  @override
  Future<Map<String, dynamic>> channelOpen({
    required String marketId,
    required List<String> parties,
    required List<Map<String, dynamic>> opening,
    required int window,
    int? feeRate,
  }) => Future.value({'channel_id': 'channel_1234', 'transaction': {}, 'txid': 'channel_open_1234'});

  @override
  Future<dynamic> channelSignActor({
    required Map<String, dynamic> transaction,
    required String party,
    required Map<String, dynamic> balance,
  }) => Future.value({});

  @override
  Future<String> channelSendOpen({required String channelId, required dynamic actorProof}) =>
      Future.value('channel_open_1234');

  @override
  Future<void> channelForget(String channelId) => Future.value();

  @override
  Future<List<dynamic>> channelExport() => Future.value([]);

  @override
  Future<int> channelImport(List<dynamic> records) => Future.value(records.length);

  @override
  Future<Map<String, dynamic>> channelPropose({
    required String channelId,
    required String party,
    required Map<String, dynamic> trade,
  }) => Future.value({'update': {}, 'lock_in': {}});

  @override
  Future<Map<String, dynamic>> channelSign({required Map<String, dynamic> state, required String signer}) =>
      Future.value({'state': state, 'authorization': {}});

  @override
  Future<bool> channelStore(Map<String, dynamic> signedState) => Future.value(false);

  @override
  Future<String> channelClose({
    required String channelId,
    required String closer,
    Map<String, dynamic>? state,
    bool accept = false,
    int? feeRate,
  }) => Future.value('channel_close_1234');

  @override
  Future<String> channelPunish({
    required String channelId,
    Map<String, dynamic>? first,
    required Map<String, dynamic> second,
    int? feeRate,
  }) => Future.value('channel_punish_1234');

  // Crypto utilities
  @override
  Future<String> getNewEncryptionKey() {
    return Future.value('encryption_key_1234');
  }

  @override
  Future<String> getNewVerifyingKey() {
    return Future.value('verifying_key_1234');
  }

  @override
  Future<String> encryptMsg({
    required String msg,
    required String encryptionPubkey,
  }) {
    return Future.value('encrypted_msg_1234');
  }

  @override
  Future<String> decryptMsg({
    required String ciphertext,
    required String encryptionPubkey,
  }) {
    return Future.value('decrypted_msg_1234');
  }

  @override
  Future<String> signArbitraryMsg({
    required String msg,
    required String verifyingKey,
  }) {
    return Future.value('signature_1234');
  }

  @override
  Future<Map<String, dynamic>> signArbitraryMsgAsAddr({
    required String address,
    required String msg,
  }) {
    return Future.value({'verifying_key': 'key', 'signature': 'sig'});
  }

  @override
  Future<bool> verifySignature({
    required String msg,
    required String signature,
    required String verifyingKey,
    required String dst,
  }) {
    return Future.value(true);
  }

  @override
  Future<Map<String, dynamic>?> getTransaction(String txid) {
    return Future.value(null);
  }

  @override
  Future<Map<String, dynamic>?> getTransactionInfo(String txid) {
    return Future.value(null);
  }

  @override
  Future<List<String>> getWalletAddresses() {
    return Future.value([]);
  }

  @override
  Future<List<SidechainUTXO>> myUnconfirmedUtxos() {
    return Future.value([]);
  }

  @override
  Future<List<SidechainUTXO>> myUtxos() {
    return Future.value([]);
  }

  @override
  Future<void> refreshWallet() async {
    return;
  }
}

class MockPhotonRPC extends PhotonRPC {
  MockPhotonRPC() : super(binaryType: BinaryType.BINARY_TYPE_PHOTON);

  bool _connected = false;
  bool _initializing = false;
  bool _stopping = false;
  String? _error;

  @override
  bool get connected => _connected;
  @override
  bool get initializingBinary => _initializing;
  @override
  bool get stoppingBinary => _stopping;
  @override
  String? get connectionError => _error;

  void setConnected(bool value) {
    _connected = value;
    notifyListeners();
  }

  void setInitializing(bool value) {
    _initializing = value;
    notifyListeners();
  }

  void setStopping(bool value) {
    _stopping = value;
    notifyListeners();
  }

  void setError(String? value) {
    _error = value;
    notifyListeners();
  }

  @override
  Future<void> stopRPC() async {}

  @override
  Future<(double, double)> balance() {
    return Future.value((0.0, 0.0));
  }

  @override
  Future<List<String>> binaryArgs() {
    return Future.value([]);
  }

  @override
  Future<int> getBlockCount() {
    return Future.value(0);
  }

  @override
  Future<BlockchainInfo> getBlockchainInfo() {
    throw UnimplementedError();
  }

  @override
  List<String> getMethods() {
    return photonRPCMethods;
  }

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    return;
  }

  @override
  Future<String> getDepositAddress() {
    return Future.value('tb1qxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx');
  }

  @override
  Future<String> getSideAddress() {
    return Future.value('tb1qyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy');
  }

  @override
  Future<List<CoreTransaction>> listTransactions() {
    return Future.value([]);
  }

  @override
  Future<String> withdraw(
    String address,
    int amountSats,
    int sidechainFeeSats,
    int mainchainFeeSats,
  ) {
    return Future.value('txid_mainchain_send_1234');
  }

  @override
  Future<double> sideEstimateFee() {
    return Future.value(0.00001);
  }

  @override
  Future<String> sideSend(
    String address,
    double amount,
    bool subtractFeeFromAmount,
  ) {
    return Future.value('txid_sidechain_send_5678');
  }

  @override
  Future<void> connectPeer(String peerAddress) async {
    return;
  }

  @override
  Future<void> forgetPeer(String peerAddress) async {
    return;
  }

  @override
  Future<String> createDeposit(String address, double amount, double fee) {
    return Future.value('txid_create_deposit_1234');
  }

  @override
  Future<String> generateMnemonic() {
    return Future.value('mnemonic_generate_1234');
  }

  @override
  Future<String> getBMMInclusions(String blockHash) {
    return Future.value('txid_get_bmm_inclusions_1234');
  }

  @override
  Future<String?> getBestMainchainBlockHash() {
    return Future.value('blockhash_get_best_mainchain_1234');
  }

  @override
  Future<String?> getBestSidechainBlockHash() {
    return Future.value('blockhash_get_best_sidechain_1234');
  }

  @override
  Future<Map<String, dynamic>?> getBlock(String hash) {
    return Future.value({'block': 'block_get_1234'});
  }

  @override
  Future<int?> getLatestFailedWithdrawalBundleHeight() {
    return Future.value(1234);
  }

  @override
  Future<PendingWithdrawalBundle?> getPendingWithdrawalBundle() {
    return Future.value(PendingWithdrawalBundle.empty());
  }

  @override
  Future<double> getSidechainWealth() {
    return Future.value(1234.56);
  }

  @override
  Future<List<Map<String, dynamic>>> listPeers() {
    return Future.value([]);
  }

  @override
  Future<List<SidechainUTXO>> listUTXOs() {
    return Future.value([]);
  }

  @override
  Future<List<SidechainUTXO>> listAllUTXOs() {
    return Future.value([]);
  }

  @override
  Future<List<String>> getWalletAddresses() {
    return Future.value([]);
  }

  @override
  Future<BmmResult> mine(int feeSats) async {
    return BmmResult.empty();
  }

  @override
  Future<void> removeFromMempool(String txid) async {
    return;
  }

  @override
  Future<void> setSeedFromMnemonic(String mnemonic) async {
    return;
  }
}

class MockBitnamesRPC extends BitnamesRPC {
  MockBitnamesRPC() : super(binaryType: BinaryType.BINARY_TYPE_BITNAMES);

  bool _connected = false;
  bool _initializing = false;
  bool _stopping = false;
  String? _error;

  @override
  bool get connected => _connected;
  @override
  bool get initializingBinary => _initializing;
  @override
  bool get stoppingBinary => _stopping;
  @override
  String? get connectionError => _error;

  void setConnected(bool value) {
    _connected = value;
    notifyListeners();
  }

  void setInitializing(bool value) {
    _initializing = value;
    notifyListeners();
  }

  void setStopping(bool value) {
    _stopping = value;
    notifyListeners();
  }

  void setError(String? value) {
    _error = value;
    notifyListeners();
  }

  @override
  Future<void> stopRPC() async {}

  @override
  Future<(double, double)> balance() {
    return Future.value((0.0, 0.0));
  }

  @override
  Future<List<String>> binaryArgs() {
    return Future.value([]);
  }

  @override
  Future<BlockchainInfo> getBlockchainInfo() {
    throw UnimplementedError();
  }

  @override
  List<String> getMethods() {
    return [];
  }

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    return;
  }

  @override
  Future<String> getDepositAddress() {
    return Future.value('tb1qxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx');
  }

  @override
  Future<String> getSideAddress() {
    return Future.value('tb1qyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy');
  }

  @override
  Future<List<CoreTransaction>> listTransactions() {
    return Future.value([]);
  }

  @override
  Future<String> withdraw(
    String address,
    int amountSats,
    int sidechainFeeSats,
    int mainchainFeeSats,
  ) {
    return Future.value('txid_mainchain_send_1234');
  }

  @override
  Future<double> sideEstimateFee() {
    return Future.value(0.00001);
  }

  @override
  Future<String> sideSend(
    String address,
    double amount,
    bool subtractFeeFromAmount,
  ) {
    return Future.value('txid_sidechain_send_5678');
  }

  @override
  Future<void> connectPeer(String address) async {
    return Future.value();
  }

  @override
  Future<BalanceResponse> getBalance() {
    return Future.value(BalanceResponse(totalSats: 0, availableSats: 0));
  }

  @override
  Future<BitNameData?> getBitNameData(String name) {
    return Future.value(null);
  }

  @override
  Future<List<BitnameEntry>> listBitNames() {
    return Future.value([]);
  }

  @override
  Future<List<BitnamesPeerInfo>> listPeers() {
    return Future.value([]);
  }

  @override
  Future<String> registerBitName(String plainName, BitNameData? data) {
    return Future.value('mock_txid_register_bitname');
  }

  @override
  Future<String> reserveBitName(String name) {
    return Future.value('mock_txid_reserve_bitname');
  }

  @override
  Future<List<SidechainUTXO>> listUTXOs() async {
    return [];
  }

  @override
  Future<List<SidechainUTXO>> listAllUTXOs() async {
    return [];
  }

  @override
  Future<String> generateMnemonic() {
    return Future.value('mock_mnemonic_generate_1234');
  }

  @override
  Future<String> getBMMInclusions(String blockHash) {
    return Future.value('mock_bmm_inclusions_1234');
  }

  @override
  Future<String?> getBestMainchainBlockHash() {
    return Future.value('mock_best_mainchain_block_hash_1234');
  }

  @override
  Future<String?> getBestSidechainBlockHash() {
    return Future.value('mock_best_sidechain_block_hash_1234');
  }

  @override
  Future<Map<String, dynamic>?> getBlock(String hash) {
    return Future.value({'block': 'mock_block_1234'});
  }

  @override
  Future<int?> getLatestFailedWithdrawalBundleHeight() {
    return Future.value(1234);
  }

  @override
  Future<PendingWithdrawalBundle?> getPendingWithdrawalBundle() {
    return Future.value(PendingWithdrawalBundle.empty());
  }

  @override
  Future<int> getSidechainWealth() {
    return Future.value(1234);
  }

  @override
  Future<void> setSeedFromMnemonic(String mnemonic) {
    return Future.value();
  }

  @override
  Future<String> createDeposit({
    required String address,
    required int feeSats,
    required int valueSats,
  }) async {
    return Future.value('mock_txid_create_deposit_1234');
  }

  @override
  Future<String> decryptMsg({
    required String ciphertext,
    required String pubkey,
  }) async {
    return Future.value('mock_decrypted_msg_1234');
  }

  @override
  Future<String> encryptMsg({
    required String msg,
    required String pubkey,
  }) async {
    return Future.value('mock_encrypted_msg_1234');
  }

  @override
  Future<int> getBlockCount() async {
    return Future.value(1234);
  }

  @override
  Future<String> getNewAddress() async {
    return Future.value('mock_new_address_1234');
  }

  @override
  Future<String> getNewXpubkey() async {
    return 'BNsXPubMock';
  }

  @override
  Future<bool> verifySignature({
    required String msg,
    required String signature,
    required String pubkey,
  }) async {
    return true;
  }

  @override
  Future<String> getBitNameOwner(String bitname) async {
    return 'mock_bitname_owner_address';
  }

  @override
  Future<PendingPaymail> getPendingPaymail() async {
    return const PendingPaymail(entries: {}, mempoolTxids: {});
  }

  @override
  Future<Map<String, dynamic>> getPaymail() async {
    return Future.value({'paymail': 'mock_paymail_1234'});
  }

  @override
  Future<List<String>> getWalletAddresses() async {
    return Future.value(['mock_wallet_address_1234']);
  }

  @override
  Future<List> getWalletUTXOs() async {
    return Future.value([
      SidechainUTXO(
        valueSats: 1000,
        address: 'mock_address_1234',
        outpoint: 'mock_outpoint_1234',
        type: OutpointType.regular,
      ),
    ]);
  }

  @override
  Future<List> myUTXOs() async {
    return Future.value([
      SidechainUTXO(
        valueSats: 1000,
        address: 'mock_address_1234',
        outpoint: 'mock_outpoint_1234',
        type: OutpointType.regular,
      ),
    ]);
  }

  @override
  Future<Map<String, dynamic>> openapiSchema() async {
    return Future.value({'openapi_schema': 'mock_openapi_schema_1234'});
  }

  @override
  Future<ResolveCommitResult> resolveCommit(String bitname) async {
    return Future.value(
      ResolveCommitResult(
        commitment: 'mock_resolve_commit_1234',
        dataJson: '{"email":"mock@example.com"}',
        matches: true,
      ),
    );
  }

  @override
  Future<ReadCommitmentResult> readCommitment(String address) async {
    return Future.value(
      ReadCommitmentResult(
        dataJson: '{"email":"mock@example.com"}',
        commitment: 'mock_commitment_1234',
      ),
    );
  }

  @override
  Future<String> signArbitraryMsg({
    required String msg,
    required String pubkey,
  }) async {
    return Future.value('mock_signed_msg_1234');
  }

  @override
  Future<Map<String, String>> signArbitraryMsgAsAddr({
    required String msg,
    required String address,
  }) async {
    return Future.value({'signed_msg': 'mock_signed_msg_1234'});
  }

  @override
  Future<String> transfer({
    required String dest,
    required int value,
    required int fee,
    String? memo,
  }) async {
    return Future.value('mock_txid_transfer_1234');
  }

  @override
  Future<BmmResult> mine(int feeSats) async {
    return BmmResult.empty();
  }
}

class MockCoinShiftRPC extends MockThunderRPC implements CoinShiftRPC {
  MockCoinShiftRPC() : super(binaryType: BinaryType.BINARY_TYPE_COINSHIFT);

  @override
  bool get listsTransactions => false;

  /// The headers the mock serves, ascending from height 0.
  List<BtcHeaderInfo> btcHeaders = [];

  @override
  Future<BtcHeaderInfo> getBtcHeaderTip() async {
    if (btcHeaders.isEmpty) {
      throw Exception('no BTC headers');
    }
    return btcHeaders.last;
  }

  @override
  Future<List<BtcHeaderInfo>> listBtcHeaders(int startHeight, int maxCount) async =>
      btcHeaders.where((h) => h.height >= startHeight).take(maxCount).toList();

  /// What getBtcChainInfo serves; null means test headers from a guest at the mock's tip.
  BtcChainInfo? btcChainInfo;

  @override
  Future<BtcChainInfo> getBtcChainInfo() async =>
      btcChainInfo ??
      BtcChainInfo(
        mode: 'test',
        guestNetwork: 'regtest',
        anchorHeight: 0,
        anchorHash: btcHeaders.isEmpty ? '' : btcHeaders.first.hash,
        tipHeight: btcHeaders.isEmpty ? 0 : btcHeaders.last.height,
        sourceKind: 'core',
        sourceHost: '127.0.0.1:19843',
        sourceTip: btcHeaders.isEmpty ? 0 : btcHeaders.last.height,
      );

  /// How often relayBtcHeaders was called.
  int relayCalls = 0;

  @override
  Future<RelayBtcHeadersResult> relayBtcHeaders({int? maxHeaders}) async {
    relayCalls++;
    final tip = btcHeaders.isEmpty ? null : btcHeaders.last;
    return RelayBtcHeadersResult(count: 0, sourceTipHeight: tip?.height ?? 0, sourceTipHash: tip?.hash ?? '');
  }

  @override
  Future<String> submitBtcHeaders(List<String> headersHex) async => 'mock_txid_btc_headers';

  /// The LTC headers the mock serves, ascending from its anchor.
  List<BtcHeaderInfo> ltcHeaders = [];

  @override
  Future<BtcHeaderInfo> getLtcHeaderTip() async {
    if (ltcHeaders.isEmpty) {
      throw Exception('no LTC headers');
    }
    return ltcHeaders.last;
  }

  @override
  Future<List<BtcHeaderInfo>> listLtcHeaders(int startHeight, int maxCount) async =>
      ltcHeaders.where((h) => h.height >= startHeight).take(maxCount).toList();

  /// What getLtcChainInfo serves; null means forged test headers at the mock's LTC tip.
  BtcChainInfo? ltcChainInfo;

  @override
  Future<BtcChainInfo> getLtcChainInfo() async =>
      ltcChainInfo ??
      BtcChainInfo(
        chain: 'ltc',
        mode: 'test',
        guestNetwork: 'regtest',
        anchorHeight: ltcHeaders.isEmpty ? 0 : ltcHeaders.first.height,
        anchorHash: ltcHeaders.isEmpty ? '' : ltcHeaders.first.hash,
        tipHeight: ltcHeaders.isEmpty ? 0 : ltcHeaders.last.height,
        sourceKind: 'forge',
      );

  /// The arguments of each relayLtcHeaders call.
  List<int?> ltcRelayCalls = [];

  /// What relayLtcHeaders answers; null relays nothing.
  RelayBtcHeadersResult? ltcRelayResult;

  @override
  Future<RelayBtcHeadersResult> relayLtcHeaders({int? maxHeaders}) async {
    ltcRelayCalls.add(maxHeaders);
    final tip = ltcHeaders.isEmpty ? null : ltcHeaders.last;
    return ltcRelayResult ??
        RelayBtcHeadersResult(count: 0, sourceTipHeight: tip?.height ?? 0, sourceTipHash: tip?.hash ?? '');
  }

  /// The BCH headers the mock serves, ascending from its anchor.
  List<BtcHeaderInfo> bchHeaders = [];

  @override
  Future<BtcHeaderInfo> getBchHeaderTip() async {
    if (bchHeaders.isEmpty) {
      throw Exception('no BCH headers');
    }
    return bchHeaders.last;
  }

  @override
  Future<List<BtcHeaderInfo>> listBchHeaders(int startHeight, int maxCount) async =>
      bchHeaders.where((h) => h.height >= startHeight).take(maxCount).toList();

  /// What getBchChainInfo serves; null means forged test headers at the mock's BCH tip.
  BtcChainInfo? bchChainInfo;

  @override
  Future<BtcChainInfo> getBchChainInfo() async =>
      bchChainInfo ??
      BtcChainInfo(
        chain: 'bch',
        mode: 'test',
        guestNetwork: 'regtest',
        anchorHeight: bchHeaders.isEmpty ? 0 : bchHeaders.first.height,
        anchorHash: bchHeaders.isEmpty ? '' : bchHeaders.first.hash,
        tipHeight: bchHeaders.isEmpty ? 0 : bchHeaders.last.height,
        sourceKind: 'forge',
      );

  /// The arguments of each relayBchHeaders call.
  List<int?> bchRelayCalls = [];

  /// What relayBchHeaders answers; null relays nothing.
  RelayBtcHeadersResult? bchRelayResult;

  @override
  Future<RelayBtcHeadersResult> relayBchHeaders({int? maxHeaders}) async {
    bchRelayCalls.add(maxHeaders);
    final tip = bchHeaders.isEmpty ? null : bchHeaders.last;
    return bchRelayResult ??
        RelayBtcHeadersResult(count: 0, sourceTipHeight: tip?.height ?? 0, sourceTipHash: tip?.hash ?? '');
  }

  /// The XMR headers the mock serves, ascending from its checkpoint.
  List<XmrHeaderInfo> xmrHeaders = [];

  @override
  Future<XmrHeaderInfo> getXmrHeaderTip() async {
    if (xmrHeaders.isEmpty) {
      throw Exception('no XMR headers');
    }
    return xmrHeaders.last;
  }

  @override
  Future<List<XmrHeaderInfo>> listXmrHeaders(int startHeight, int maxCount) async =>
      xmrHeaders.where((h) => h.height >= startHeight).take(maxCount).toList();

  /// What getXmrChainInfo serves; null means real headers in sync with a monerod.
  BtcChainInfo? xmrChainInfo;

  @override
  Future<BtcChainInfo> getXmrChainInfo() async =>
      xmrChainInfo ??
      BtcChainInfo(
        chain: 'xmr',
        mode: 'real',
        guestNetwork: 'monero',
        anchorHeight: xmrHeaders.isEmpty ? 0 : xmrHeaders.first.height,
        anchorHash: xmrHeaders.isEmpty ? '' : xmrHeaders.first.id,
        tipHeight: xmrHeaders.isEmpty ? 0 : xmrHeaders.last.height,
        sourceKind: 'monerod',
        sourceHost: 'xmr-node.cakewallet.com:18081',
        sourceTip: xmrHeaders.isEmpty ? 0 : xmrHeaders.last.height,
      );

  /// The arguments of each relayXmrHeaders call.
  List<int?> xmrRelayCalls = [];

  /// What relayXmrHeaders answers; null relays nothing.
  RelayBtcHeadersResult? xmrRelayResult;

  @override
  Future<RelayBtcHeadersResult> relayXmrHeaders({int? maxHeaders}) async {
    xmrRelayCalls.add(maxHeaders);
    final tip = xmrHeaders.isEmpty ? null : xmrHeaders.last;
    return xmrRelayResult ??
        RelayBtcHeadersResult(count: 0, sourceTipHeight: tip?.height ?? 0, sourceTipHash: tip?.id ?? '');
  }

  CoinShiftWalletBalance walletBalance = const CoinShiftWalletBalance();
  SwapParams swapParams = SwapParams.regtest;
  List<SwapOffer> swapOffers = [];
  List<SwapReservation> swapReservations = [];
  List<SwapHistoryEntry> swapHistory = [];
  SwapBtcBalance swapBtcBalance = const SwapBtcBalance(network: 'regtest');

  /// Scripted instructions by id; others are computed from the mock state as the node does.
  Map<String, SwapPaymentInstructions> paymentInstructions = {};
  SwapDescriptorExport swapDescriptorExport = mockSwapDescriptorExport;

  /// Reservations whose Reserve is only in the mempool.
  Map<String, SwapReservation> pendingSwapReservations = {};

  /// New offers whose tx is only in the mempool; the node lists them after [confirmSwapOffer].
  Map<String, SwapOffer> pendingSwapOffers = {};

  // The reservation each reserved offer became.
  final Map<String, String> _reservedOffers = {};

  /// The real BTC guest tip; null means the BTC tip in CoinShift.
  int? btcGuestTip;
  bool btcGuestConnected = true;

  /// Per-poll scripts: each read takes the next step, then keeps returning the last.
  List<List<SwapReservation>> reservationPolls = [];
  List<List<SwapHistoryEntry>> historyPolls = [];
  Map<String, List<SwapPaymentInstructions>> instructionPolls = {};

  /// Every swap call as (RPC method, positional params).
  final List<(String, List<Object?>)> swapCalls = [];

  /// Errors a swap call throws, by RPC method.
  final Map<String, Object> swapErrors = {};

  /// A reclaim waits for this before it answers.
  Future<void>? reclaimGate;

  int _swapCount = 0;

  int get _btcTip => btcHeaders.isEmpty ? 0 : btcHeaders.last.height;

  int? _guestTip(int? realBtcTip) => btcGuestConnected ? (btcGuestTip ?? _btcTip) : realBtcTip;

  /// Mines a pending Reserve into a block with [l2Burials] burials.
  void confirmSwapReservation(String id, {int l2Burials = 3}) {
    final pending = pendingSwapReservations.remove(id);
    if (pending == null) throw Exception('no pending reservation $id');
    swapReservations = [...swapReservations, pending.copyWith(l2Burials: l2Burials)];
    _updateHistory(id, (e) => e.copyWith(status: SwapHistoryStatus.reserved));
  }

  /// Mines a pending offer into a block with [l2Burials] burials.
  void confirmSwapOffer(String id, {int l2Burials = 0}) {
    final pending = pendingSwapOffers.remove(id);
    if (pending == null) throw Exception('no pending offer $id');
    swapOffers = [...swapOffers, pending.copyWith(l2Burials: l2Burials)];
  }

  /// The node's first failing safe-to-pay check, or null when safe.
  String? _unsafeReason(String id, SwapReservation res, SwapHistoryEntry? entry, int? guest, bool rush) {
    final p = swapParams;
    final inState = swapReservations.where((r) => r.id == id).firstOrNull;
    final tip = _btcTip;
    if (!res.isTaker && !(entry?.isTaker ?? false)) return 'not your reservation';
    if (inState == null) {
      return pendingSwapReservations.containsKey(id)
          ? 'the reservation is not in an L2 block yet'
          : 'the reservation no longer exists';
    }
    if (inState.state != SwapReservationState.reserved) return 'already proven';
    if (!rush && inState.l2Burials < p.l2Burials) {
      return 'wait ${p.l2Burials - inState.l2Burials} more L2 blocks (or use rush)';
    }
    if (guest == null) return 'unknown real BTC tip; configure --btc-rpc-url or enter the tip';
    if (guest - tip > p.maxTipLag) return 'CoinShift is ${guest - tip} BTC blocks behind; relay headers first';
    if (entry?.paid != null) return 'already paid in ${entry!.paid}';
    if (res.payDeadline - tip < p.payMargin || res.payDeadline - guest < p.payMargin) {
      return 'the pay deadline has passed';
    }
    return null;
  }

  /// Scripted instructions, else what the node would answer now.
  SwapPaymentInstructions _instructions(String id, {int? realBtcTip, bool rush = false}) {
    final scripted = paymentInstructions[id];
    if (scripted != null) return scripted;
    final entry = swapHistory.where((e) => e.id == id).firstOrNull;
    final res = swapReservations.where((r) => r.id == id).firstOrNull ?? pendingSwapReservations[id];
    if (res == null) throw Exception('unknown reservation $id');
    final guest = _guestTip(realBtcTip);
    final reason = _unsafeReason(id, res, entry, guest, rush);
    final tip = _btcTip;
    return SwapPaymentInstructions(
      id: id,
      safeToPay: reason == null,
      reason: reason,
      rush: rush,
      warning: rush ? swapRushWarning : null,
      address: reason == null ? mockSwapAddress : null,
      btcSats: res.terms.btcSats,
      payDeadline: res.payDeadline,
      timeoutAt: res.timeoutAt,
      btcTipL2: tip,
      btcTipGuest: guest,
      blocksLeft: res.payDeadline > tip ? res.payDeadline - tip : 0,
      minConfs: res.terms.minConfs,
      l2Burials: swapReservations.where((r) => r.id == id).firstOrNull?.l2Burials ?? 0,
      l2BurialsNeeded: swapParams.l2Burials,
      paid: entry?.paid,
    );
  }

  void _call(String method, List<Object?> params) {
    swapCalls.add((method, params));
    final error = swapErrors[method];
    if (error != null) throw error;
  }

  T _poll<T>(List<T> polls, T current) =>
      polls.isEmpty ? current : (polls.length > 1 ? polls.removeAt(0) : polls.first);

  String _newId(String method) => 'mock_txid_$method:${_swapCount++}';

  void _updateHistory(String id, SwapHistoryEntry Function(SwapHistoryEntry) update) =>
      swapHistory = [for (final e in swapHistory) e.id == id ? update(e) : e];

  void _requireReservation(String id) {
    if (!swapReservations.any((r) => r.id == id) &&
        !pendingSwapReservations.containsKey(id) &&
        !swapHistory.any((e) => e.id == id)) {
      throw Exception('unknown reservation $id');
    }
  }

  // An offer in state, else the node's error for it.
  SwapOffer _offer(String id) {
    final offer = swapOffers.where((o) => o.id == id).firstOrNull;
    if (offer != null) return offer;
    if (pendingSwapOffers.containsKey(id)) throw Exception('offer $id is not in an L2 block yet');
    final resId = _reservedOffers[id];
    if (swapReservations.any((r) => r.id == resId && r.state != SwapReservationState.finalized)) {
      throw Exception('offer $id is reserved by $resId: wait for the swap to end');
    }
    throw Exception('swap output $id is not in the UTXO set (spent or unknown)');
  }

  @override
  Future<CoinShiftWalletBalance> getWalletBalance() async => walletBalance;

  @override
  Future<SwapParams> getSwapParams() async {
    _call('swap_params', []);
    return swapParams;
  }

  @override
  Future<List<SwapOffer>> listSwapOffers() async {
    _call('swap_offers', []);
    return swapOffers;
  }

  @override
  Future<List<SwapReservation>> listSwapReservations() async {
    _call('swap_reservations', []);
    return swapReservations = _poll(reservationPolls, swapReservations);
  }

  @override
  Future<SwapReservation?> getSwapReservation(String id) async {
    _call('swap_reservation', [id]);
    return swapReservations.where((r) => r.id == id).firstOrNull;
  }

  @override
  Future<List<SwapHistoryEntry>> listSwapHistory() async {
    _call('swap_history', []);
    return swapHistory = _poll(historyPolls, swapHistory);
  }

  @override
  Future<SwapTxResult> createSwapOffer({
    required int escrowSats,
    required int btcSats,
    int? reserveUntil,
    int? bondSats,
    int? window,
    int? minConfs,
    int? feeSats,
  }) async {
    _call('swap_create_offer', [escrowSats, btcSats, reserveUntil, bondSats, window, minConfs, feeSats]);
    final id = _newId('swap_create_offer');
    pendingSwapOffers[id] = SwapOffer(
      id: id,
      maker: mockSwapMaker,
      escrowSats: escrowSats,
      terms: SwapTerms(
        account: mockSwapAccount,
        btcSats: btcSats,
        bondSats: bondSats ?? (escrowSats + 99) ~/ 100,
        window: window ?? swapParams.defaultWindow,
        minConfs: minConfs ?? swapParams.defaultMinConfs,
        reserveUntil: reserveUntil ?? _btcTip + swapParams.defaultLifetime,
      ),
      mine: true,
      dustWarning: btcSats < swapParams.dustSats,
    );
    return SwapTxResult(txid: id.split(':').first, id: id);
  }

  @override
  Future<SwapTxResult> cancelSwapOffer(String id, {int? feeSats}) async {
    _call('swap_cancel_offer', [id, feeSats]);
    if (!_offer(id).mine) throw Exception('not our offer: $id');
    swapOffers = swapOffers.where((o) => o.id != id).toList();
    return const SwapTxResult(txid: 'mock_txid_swap_cancel_offer');
  }

  @override
  Future<SwapTxResult> modifySwapOffer(
    String id, {
    int? btcSats,
    int? bondSats,
    int? window,
    int? minConfs,
    int? reserveUntil,
    int? feeSats,
  }) async {
    _call('swap_modify_offer', [id, btcSats, bondSats, window, minConfs, reserveUntil, feeSats]);
    final old = _offer(id);
    if (!old.mine) throw Exception('not our offer: $id');
    final newId = _newId('swap_modify_offer');
    final modified = SwapOffer(
      id: newId,
      maker: old.maker,
      escrowSats: old.escrowSats,
      terms: SwapTerms(
        account: old.terms.account,
        btcSats: btcSats ?? old.terms.btcSats,
        bondSats: bondSats ?? old.terms.bondSats,
        window: window ?? old.terms.window,
        minConfs: minConfs ?? old.terms.minConfs,
        reserveUntil: reserveUntil ?? old.terms.reserveUntil,
      ),
      nextChild: old.nextChild,
      mine: true,
      dustWarning: (btcSats ?? old.terms.btcSats) < swapParams.dustSats,
    );
    swapOffers = swapOffers.where((o) => o.id != id).toList();
    pendingSwapOffers[newId] = modified;
    return SwapTxResult(txid: newId.split(':').first, id: newId);
  }

  @override
  Future<SwapTxResult> reserveSwapOffer(
    String id, {
    int? payDeadline,
    int? maxProveFeeSats,
    int? feeSats,
    bool? rush,
    bool? acceptDust,
  }) async {
    _call('swap_reserve', [id, payDeadline, maxProveFeeSats, feeSats, rush, acceptDust]);
    final offer = _offer(id);
    final p = swapParams;
    final guest = _guestTip(null);
    if (offer.addressInUse) {
      final user = [
        ...swapReservations,
        ...pendingSwapReservations.values,
      ].where((r) => r.offerAccount == offer.terms.account.pubkey).firstOrNull;
      throw Exception('the payment address is already used by reservation ${user?.id ?? '?'}');
    }
    if (rush != true && offer.l2Burials < p.l2Burials) {
      throw Exception('offer too new: wait ${p.l2Burials - offer.l2Burials} more L2 blocks, or use rush');
    }
    if (guest != null && guest - _btcTip > p.maxTipLag) throw Exception('relay first');
    if (acceptDust != true && offer.terms.btcSats < p.dustSats) {
      throw Exception(
        'standard BTC nodes do not relay a payment this small; you may be unable to pay and then lose the bond',
      );
    }
    if (_btcTip > offer.terms.reserveUntil) {
      throw Exception('offer closed: reserved tip $_btcTip is past reserve_until ${offer.terms.reserveUntil}');
    }
    final resId = _newId('swap_reserve');
    final deadline = payDeadline ?? _btcTip + offer.terms.window;
    final roles = {SwapRole.taker, if (offer.mine) SwapRole.maker};
    swapOffers = swapOffers.where((o) => o.id != id).toList();
    _reservedOffers[id] = resId;
    pendingSwapReservations[resId] = SwapReservation(
      id: resId,
      offerAccount: offer.terms.account.pubkey,
      maker: offer.maker,
      payout: 'mock_payout_address',
      escrowSats: offer.escrowSats,
      terms: offer.terms,
      child: offer.nextChild,
      reservedTip: _btcTip,
      payDeadline: deadline,
      timeoutAt: deadline + 1,
      maxProveFeeSats:
          maxProveFeeSats ?? [1000, offer.escrowSats, swapParams.maxProveFeeCapSats].reduce((a, b) => a < b ? a : b),
      state: SwapReservationState.reserved,
      watchAddress: offer.mine ? mockSwapAddress : null,
      btcTipL2: _btcTip,
      btcTipGuest: guest,
      roles: roles,
    );
    swapHistory = [
      SwapHistoryEntry(
        id: resId,
        roles: roles,
        escrowSats: offer.escrowSats,
        terms: offer.terms,
        child: offer.nextChild,
        reservedTip: _btcTip,
        payDeadline: deadline,
        timeoutAt: deadline + 1,
        status: SwapHistoryStatus.pendingL2,
        minConfs: offer.terms.minConfs,
        watchAddress: offer.mine ? mockSwapAddress : null,
      ),
      ...swapHistory,
    ];
    return SwapTxResult(txid: resId.split(':').first, id: resId);
  }

  @override
  Future<SwapPaymentInstructions> getSwapPaymentInstructions(String id, {int? realBtcTip, bool? rush}) async {
    _call('swap_payment_instructions', [id, realBtcTip, rush]);
    final polls = instructionPolls[id];
    if (polls != null && polls.isNotEmpty) {
      return paymentInstructions[id] = _poll(polls, polls.first);
    }
    return _instructions(id, realBtcTip: realBtcTip, rush: rush ?? false);
  }

  void _markPaid(String id, SwapBtcOutPoint paid) {
    _updateHistory(id, (e) => e.copyWith(paid: paid));
    final i = paymentInstructions[id];
    if (i == null) return;
    // A paid reservation is never safe to pay again.
    paymentInstructions[id] = SwapPaymentInstructions(
      id: i.id,
      safeToPay: false,
      reason: 'already paid in $paid',
      rush: i.rush,
      warning: i.warning,
      btcSats: i.btcSats,
      payDeadline: i.payDeadline,
      timeoutAt: i.timeoutAt,
      btcTipL2: i.btcTipL2,
      btcTipGuest: i.btcTipGuest,
      blocksLeft: i.blocksLeft,
      minConfs: i.minConfs,
      l2Burials: i.l2Burials,
      l2BurialsNeeded: i.l2BurialsNeeded,
      paid: paid,
    );
  }

  @override
  Future<void> markSwapPaid(String id, String btcTxid, {int? vout}) async {
    _call('swap_mark_paid', [id, btcTxid, vout]);
    _requireReservation(id);
    _markPaid(id, SwapBtcOutPoint(txid: btcTxid, vout: vout ?? 0));
  }

  @override
  Future<SwapTxResult> proveSwapPayment(String id, String btcTxid, {int? vout, int? feeSats}) async {
    _call('swap_prove', [id, btcTxid, vout, feeSats]);
    _requireReservation(id);
    _markPaid(id, SwapBtcOutPoint(txid: btcTxid, vout: vout ?? 0));
    _updateHistory(id, (e) => e.copyWith(status: SwapHistoryStatus.proving));
    return SwapTxResult(txid: 'mock_txid_swap_prove', id: id);
  }

  @override
  Future<SwapTxResult> reclaimSwap(String id, {SwapReclaimMode? mode, int? reserveUntil, int? feeSats}) async {
    _call('swap_reclaim', [id, mode?.name, reserveUntil, feeSats]);
    await reclaimGate;
    final reservation = swapReservations.where((r) => r.id == id).firstOrNull;
    if (reservation == null) throw Exception('reservation $id is not in state (gone, or only in the mempool)');
    if (!reservation.isMaker) throw Exception('not the maker of $id');
    if (!reservation.reclaimable) {
      throw Exception('timeout not reached: BTC tip $_btcTip, timeout at ${reservation.timeoutAt}');
    }
    const txid = 'mock_txid_swap_reclaim';
    swapReservations = swapReservations.where((r) => r.id != id).toList();
    _updateHistory(id, (e) => e.copyWith(status: SwapHistoryStatus.reclaimed, outcomeTxid: txid));
    _reclaimPayment(id);
    if (mode != SwapReclaimMode.reoffer) return const SwapTxResult(txid: txid);
    final offerId = '$txid:0';
    pendingSwapOffers[offerId] = SwapOffer(
      id: offerId,
      maker: reservation.maker,
      escrowSats: reservation.escrowSats,
      terms: SwapTerms(
        account: reservation.terms.account,
        btcSats: reservation.terms.btcSats,
        bondSats: reservation.terms.bondSats,
        window: reservation.terms.window,
        minConfs: reservation.terms.minConfs,
        reserveUntil: reserveUntil ?? reservation.terms.reserveUntil,
      ),
      nextChild: reservation.child + 1,
      mine: true,
    );
    return SwapTxResult(txid: txid, id: offerId);
  }

  // A reclaimed reservation's payment is `reclaimed`, never counted.
  void _reclaimPayment(String id) {
    final b = swapBtcBalance;
    swapBtcBalance = SwapBtcBalance(
      network: b.network,
      receivedSats: b.receivedSats,
      pendingSats: b.pendingSats,
      offers: [
        for (final o in b.offers)
          SwapBtcOfferBalance(
            accountIndex: o.accountIndex,
            accountKey: o.accountKey,
            offerIds: o.offerIds,
            receivedSats: o.receivedSats,
            pendingSats: o.pendingSats,
            exported: o.exported,
            payments: [
              for (final p in o.payments) p.id == id ? p.copyWith(state: SwapBtcPaymentState.reclaimed) : p,
            ],
          ),
      ],
    );
  }

  @override
  Future<SwapBtcBalance> getSwapBtcBalance() async {
    _call('swap_btc_balance', []);
    return swapBtcBalance;
  }

  @override
  Future<SwapDescriptorExport> exportSwapOfferDescriptor(String id) async {
    _call('swap_export_offer_descriptor', [id]);
    return swapDescriptorExport;
  }

  @override
  Future<SwapGuestTxResult> payFromBtcGuest(String id, {bool? force}) async {
    _call('swap_regtest_pay_from_guest', [id, force]);
    final instructions = _instructions(id);
    if (!instructions.safeToPay && force != true) throw Exception('not safe to pay: ${instructions.reason}');
    const txid = 'mock_btc_txid_pay_from_guest';
    _markPaid(id, const SwapBtcOutPoint(txid: txid, vout: 0));
    return SwapGuestTxResult(txid: txid, sats: instructions.btcSats);
  }

  @override
  Future<SwapGuestTxResult> sweepToBtcGuest(String id) async {
    _call('swap_regtest_sweep_to_guest', [id]);
    return SwapGuestTxResult(txid: 'mock_btc_txid_sweep_to_guest', sats: swapBtcBalance.receivedSats);
  }
}

const mockSwapMaker = 'mock_maker_address';
const mockSwapAddress = 'bcrt1pmockswapaddress';
final mockSwapAccount = SwapAccountKey(pubkey: '02${'11' * 32}', chainCode: '22' * 32);

/// Offer terms with the regtest defaults.
SwapTerms mockSwapTerms({int btcSats = 50000, int bondSats = 1000, int minConfs = 3, int reserveUntil = 210}) =>
    SwapTerms(
      account: mockSwapAccount,
      btcSats: btcSats,
      bondSats: bondSats,
      window: 10,
      minConfs: minConfs,
      reserveUntil: reserveUntil,
    );

/// A reservation in [state]; [confirmations] and [proven] fill its proof.
SwapReservation mockSwapReservation(
  String id, {
  SwapReservationState state = SwapReservationState.reserved,
  Set<SwapRole> roles = const {SwapRole.taker},
  int confirmations = 0,
  bool proven = true,
  bool late = false,
  bool reclaimable = false,
  int payDeadline = 120,
  int escrowSats = 100000,
  SwapTerms? terms,
}) {
  final t = terms ?? mockSwapTerms();
  final hasProof = state != SwapReservationState.reserved;
  return SwapReservation(
    id: id,
    offerAccount: t.account.pubkey,
    maker: mockSwapMaker,
    payout: 'mock_payout_address',
    escrowSats: escrowSats,
    terms: t,
    reservedTip: payDeadline - t.window,
    payDeadline: payDeadline,
    timeoutAt: payDeadline + 1,
    maxProveFeeSats: 1000,
    state: state,
    proof: hasProof
        ? SwapProofInfo(
            btcBlock: 'bb' * 32,
            btcHeight: payDeadline - 7,
            btcTxid: 'cc' * 32,
            vout: 1,
            paidBtcSats: t.btcSats,
            late: late,
            proven: proven,
            confirmations: proven ? confirmations : 0,
            minConfs: t.minConfs,
            isFinal: state == SwapReservationState.finalized,
            amountSats: escrowSats,
          )
        : null,
    reclaimable: reclaimable,
    watchAddress: roles.contains(SwapRole.maker) ? mockSwapAddress : null,
    btcTipL2: payDeadline - 10,
    btcTipGuest: payDeadline - 10,
    l2Burials: 3,
    roles: roles,
  );
}

/// A history entry with [status].
SwapHistoryEntry mockSwapHistoryEntry(
  String id, {
  SwapHistoryStatus status = SwapHistoryStatus.reserved,
  Set<SwapRole> roles = const {SwapRole.taker},
  int? confirmations,
  bool late = false,
  SwapBtcOutPoint? paid,
  String? outcomeTxid,
  int payDeadline = 120,
  int escrowSats = 100000,
  SwapTerms? terms,
}) {
  final t = terms ?? mockSwapTerms();
  return SwapHistoryEntry(
    id: id,
    roles: roles,
    escrowSats: escrowSats,
    terms: t,
    reservedTip: payDeadline - t.window,
    payDeadline: payDeadline,
    timeoutAt: payDeadline + 1,
    status: status,
    confirmations: confirmations,
    minConfs: t.minConfs,
    late: late,
    paid: paid,
    outcomeTxid: outcomeTxid,
    watchAddress: roles.contains(SwapRole.maker) ? mockSwapAddress : null,
  );
}

/// Payment instructions; the address shows only when [safeToPay].
SwapPaymentInstructions mockSwapPaymentInstructions(
  String id, {
  bool safeToPay = true,
  String? reason,
  int btcSats = 50000,
  int payDeadline = 120,
  int btcTip = 110,
  int minConfs = 3,
  SwapBtcOutPoint? paid,
}) => SwapPaymentInstructions(
  id: id,
  safeToPay: safeToPay,
  reason: safeToPay ? null : (reason ?? 'the pay deadline has passed'),
  address: safeToPay ? mockSwapAddress : null,
  btcSats: btcSats,
  payDeadline: payDeadline,
  timeoutAt: payDeadline + 1,
  btcTipL2: btcTip,
  btcTipGuest: btcTip,
  blocksLeft: payDeadline > btcTip ? payDeadline - btcTip : 0,
  minConfs: minConfs,
  l2Burials: 3,
  l2BurialsNeeded: 3,
  paid: paid,
);

const mockSwapDescriptorExport = SwapDescriptorExport(
  accountIndex: 0,
  descriptor: 'tr([1a2b3c4d/86h/1h/1015h/0h]tprvmock/*)#mockchk0',
  rangeStart: 0,
  rangeEnd: 1,
  timestamp: 1765400000,
  network: 'regtest',
  addresses: [SwapExportAddress(child: 0, address: mockSwapAddress, id: 'mock_txid_swap_reserve:0', paidSats: 50000)],
  coreImport: '[{"desc":"tr([1a2b3c4d/86h/1h/1015h/0h]tprvmock/*)#mockchk0","range":[0,1],"timestamp":1765400000,"active":false}]',
  warning: 'This descriptor holds a private key.',
);

class MockSyncProvider implements SyncProvider {
  MockSyncProvider() : super();

  @override
  Future<void> onNetworkChanged() async {}

  @override
  void addListener(VoidCallback listener) {
    return;
  }

  @override
  void dispose() {
    return;
  }

  @override
  Future<void> fetch() async {
    return;
  }

  @override
  void reset() {
    return;
  }

  @override
  void onNewBlock(void Function(int newHeight) cb) {
    return;
  }

  @override
  void offNewBlock(void Function(int newHeight) cb) {
    return;
  }

  @override
  void maybeFireNewBlock(int newBlocks, {String hash = ''}) {
    return;
  }

  @override
  void onNewSidechainBlock(Binary chain, void Function(int newHeight) cb) {
    return;
  }

  @override
  void offNewSidechainBlock(Binary chain, void Function(int newHeight) cb) {
    return;
  }

  @override
  void maybeFireNewSidechainBlock(SidechainType type, SyncInfo sync) {
    return;
  }

  @override
  void applyWatchFrame(WatchSyncStatusResponse frame) {
    return;
  }

  @override
  void applyBitwindowdFrame(WatchSyncInfoResponse frame) {
    return;
  }

  @override
  bool get hasListeners => false;

  @override
  Logger get log => Logger();

  @override
  void notifyListeners() {
    return;
  }

  @override
  void removeListener(VoidCallback listener) {
    return;
  }

  @override
  String? enforcerError;

  @override
  SyncInfo? enforcerSyncInfo;

  @override
  String? mainchainError;

  @override
  SyncInfo? mainchainSyncInfo;

  @override
  String? chainSourceError;

  @override
  SyncInfo? chainSourceSyncInfo;

  @override
  Map<SidechainType, SyncInfo> sidechains = const {};

  @override
  SyncInfo? sidechainSyncInfo(Binary chain) => null;

  @override
  Map<SidechainType, String?> sidechainErrors = const {};

  @override
  String walletSyncStatus = '';

  @override
  SyncInfo? bitwindowdSyncInfo;

  @override
  String? bitwindowdError;

  @override
  SyncConnection? get additionalConnection => throw UnimplementedError();

  @override
  SyncConnection get enforcer => throw UnimplementedError();

  @override
  EnforcerRPC get enforcerRPC => throw UnimplementedError();

  @override
  SyncConnection get mainchain => throw UnimplementedError();

  @override
  BitcoindConnection get mainchainRPC => throw UnimplementedError();

  @override
  void clearState() {}

  @override
  bool get isSynced => true;

  @override
  bool get inHeaderSync => false;
}

class MockBinary extends Binary {
  final BinaryType _type;

  MockBinary({BinaryType type = BinaryType.BINARY_TYPE_BITWINDOWD})
    : _type = type,
      super(
        name: _binaryTypeName(type),
        version: '0.0.0',
        description: 'Mock Binary',
        repoUrl: 'https://mock.test',
        directories: DirectoryConfig(
          binary: allNetworks({
            OS.linux: '.mock',
            OS.macos: 'Mock',
            OS.windows: 'Mock',
          }),
          flutterFrontend: {OS.linux: '', OS.macos: '', OS.windows: ''},
        ),
        metadata: MetadataConfig(
          downloadConfig: DownloadConfig(
            binary: 'mock',
            baseUrls: allNetworksUrl('https://mock.test'),

            files: {
              ...allNetworks({
                OS.linux: 'mock',
                OS.macos: 'mock',
                OS.windows: 'mock',
              }),
            },
          ),
          remoteTimestamp: null,
          downloadedTimestamp: null,
          binaryPath: null,
          updateable: false,
        ),
        port: 8272,
        chainLayer: 0,
      );

  @override
  BinaryType get type => _type;

  @override
  Color get color => SailColorScheme.orange;

  @override
  Binary copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    String? binary,
    int? port,
    int? chainLayer,
    String? walletFile,
    DownloadInfo? downloadInfo,
  }) {
    return MockBinary(type: _type);
  }
}

String _binaryTypeName(BinaryType type) {
  switch (type) {
    case BinaryType.BINARY_TYPE_BITCOIND:
      return 'Bitcoin Core';
    case BinaryType.BINARY_TYPE_ENFORCER:
      return 'Enforcer';
    case BinaryType.BINARY_TYPE_BITWINDOWD:
      return 'BitWindow';
    case BinaryType.BINARY_TYPE_THUNDER:
      return 'Thunder';
    case BinaryType.BINARY_TYPE_BITNAMES:
      return 'Bitnames';
    case BinaryType.BINARY_TYPE_BITNAMES2:
      return 'BitNames II';
    case BinaryType.BINARY_TYPE_BITASSETS:
      return 'BitAssets';
    case BinaryType.BINARY_TYPE_ZSIDE:
      return 'zSide';
    case BinaryType.BINARY_TYPE_GRPCURL:
      return 'grpcurl';
    case BinaryType.BINARY_TYPE_PHOTON:
      return 'Photon';
    case BinaryType.BINARY_TYPE_TRUTHCOIN:
      return 'Truthcoin';
    case BinaryType.BINARY_TYPE_COINSHIFT:
      return 'CoinShift';
    case BinaryType.BINARY_TYPE_SIDEPOT:
      return 'Sidepot';
    case BinaryType.BINARY_TYPE_DRIVECHAIND:
      return 'Drivechaind';
    case BinaryType.BINARY_TYPE_ZSIDED:
      return 'ZSided';
    case BinaryType.BINARY_TYPE_UNSPECIFIED:
    default:
      throw StateError('unsupported BinaryType: $type');
  }
}

class MockBinaryProvider extends BinaryProvider {
  MockBinaryProvider()
    // ignore: invalid_use_of_visible_for_testing_member
    : super.test(
        appDir: Directory('/tmp'),
        binaries: [
          MockBinary(type: BinaryType.BINARY_TYPE_BITWINDOWD),
          MockBinary(type: BinaryType.BINARY_TYPE_ZSIDE),
          MockBinary(type: BinaryType.BINARY_TYPE_THUNDER),
          MockBinary(type: BinaryType.BINARY_TYPE_TRUTHCOIN),
          MockBinary(type: BinaryType.BINARY_TYPE_PHOTON),
          MockBinary(type: BinaryType.BINARY_TYPE_BITNAMES),
          MockBinary(type: BinaryType.BINARY_TYPE_BITASSETS),
          MockBinary(type: BinaryType.BINARY_TYPE_COINSHIFT),
        ],
      );

  @override
  void addListener(listener) {}

  @override
  void removeListener(listener) {}

  @override
  void notifyListeners() {}

  @override
  bool get hasListeners => false;
}

/// Reports no pending withdrawal bundle.
class MockOrchestratorExplorerRPC implements OrchestratorExplorerRPC {
  @override
  Future<explorer_pb.GetWithdrawalsResponse> getWithdrawals(String chain, {String? m6id}) async =>
      explorer_pb.GetWithdrawalsResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockOrchestratorRPC implements OrchestratorRPC {
  @override
  final OrchestratorExplorerRPC explorer = MockOrchestratorExplorerRPC();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
