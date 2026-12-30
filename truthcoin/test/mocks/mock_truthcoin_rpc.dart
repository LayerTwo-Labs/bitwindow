import 'dart:async';

import 'package:sail_ui/sail_ui.dart';

/// A controllable mock for TruthcoinRPC that allows tests to configure
/// specific responses for market and voting operations.
class TestTruthcoinRPC extends TruthcoinRPC {
  TestTruthcoinRPC() : super(binaryType: BinaryType.BINARY_TYPE_TRUTHCOIN);

  // Connection state
  bool _connected = true;
  final bool _initializing = false;
  final bool _stopping = false;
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

  void setError(String? value) {
    _error = value;
    notifyListeners();
  }

  // Configurable responses
  List<Map<String, dynamic>> marketListResponse = [];
  Map<String, dynamic>? marketGetResponse;
  Map<String, dynamic> marketBuyResponse = {'txid': 'test_buy_txid'};
  Map<String, dynamic> marketSellResponse = {'txid': 'test_sell_txid'};
  Map<String, dynamic> marketPositionsResponse = {};

  /// Positions per address, for a wallet test with several addresses.
  Map<String, Map<String, dynamic>> marketPositionsByAddress = {};
  bool shouldThrowOnMarketPositions = false;
  bool shouldThrowOnVotecoinBalance = false;
  bool shouldThrowOnWalletAddresses = false;

  /// Address of the last market_positions call.
  String? lastPositionsAddress;
  String marketCreateResponse = 'test_create_txid';
  String? lastMarketCreateDimensions;
  int? lastMarketCreateInitialLiquidity;
  int? lastMarketCreateMaxListingFeeSats;
  int? lastMarketCreateFeeRate;
  int? lastVoteSubmitFeeRate;
  String? lastVoteSubmitVoter;
  List<Map<String, dynamic>>? lastVotes;
  bool shouldThrowOnReveal = false;

  /// When set, vote_reveal fails with this message.
  String? revealError;
  int? lastRevealPeriod;
  String? lastRevealVoter;
  String? lastVotecoinSender;
  String? lastImportedKey;
  String importedAddress = 'tb1qimportedaddress';
  bool shouldThrowOnImportKey = false;
  bool shouldThrowOnChannel = false;
  List<Map<String, dynamic>> voterAddressesResponse = [];
  Map<String, dynamic> channelListMineResponse = {'channels': [], 'pending_opens': []};
  Map<String, dynamic> channelOpenResponse = {'channel_id': 'aabbccdd', 'transaction': {}, 'txid': 'channel_open_txid'};
  Map<String, dynamic> channelProposeResponse = {'update': {}, 'lock_in': {}};
  List<dynamic> channelExportResponse = [];
  bool channelStoreResponse = false;
  Map<String, dynamic>? lastChannelOpen;
  Map<String, dynamic>? lastChannelTrade;
  Map<String, dynamic>? lastChannelStored;
  List<Map<String, dynamic>> channelStored = [];
  Map<String, dynamic>? lastChannelClose;
  String? lastChannelForgotten;
  String? marketCreateError;

  List<Map<String, dynamic>> openPeriodsResponse = [];
  String? openPeriodsError;

  /// Arguments of the last market_amplify_beta call.
  String? lastAmplifyMarketId;
  int? lastAmplifyAmountSats;

  /// Holds market_amplify_beta until it completes.
  Completer<void>? amplifyGate;

  /// Arguments of the last transfer_votecoin call.
  String? lastVotecoinDest;
  int? lastVotecoinFeeRate;
  int? lastVotecoinAmount;

  /// market_get answers per market id, in place of [marketGetResponse].
  Map<String, Map<String, dynamic>> marketGetById = {};

  String voterAddressResponse = 'tb1qvoter';
  List<Map<String, dynamic>> voteListResponse = [];

  /// vote_period answers per period id, in place of [votePeriodResponse].
  Map<int, Map<String, dynamic>> votePeriodById = {};

  /// Period ids of every vote_period call, null for a call without one.
  List<int?> votePeriodCalls = [];
  List<String> voteVoterCalls = [];

  Map<String, dynamic> slotStatusResponse = {};
  List<Map<String, dynamic>> slotListResponse = [];
  Map<String, dynamic>? slotGetResponse;

  Map<String, dynamic>? voteVoterResponse;
  List<Map<String, dynamic>> voteVotersResponse = [];
  Map<String, dynamic>? votePeriodResponse;
  String voteSubmitResponse = 'test_submit_txid';

  /// Scenarios of every vote_simulate call.
  List<Map<String, dynamic>> voteSimulateCalls = [];
  String? voteSimulateError;
  Map<String, dynamic> Function(Map<String, dynamic> scenario) voteSimulateResponse = (_) => {};

  List<String> walletAddresses = ['tb1qtest1234567890'];
  int votecoinBalanceResponse = 250000;

  // Error simulation
  bool shouldThrowOnMarketList = false;
  bool shouldThrowOnMarketGet = false;
  bool shouldThrowOnMarketBuy = false;

  /// Cost limit of the last buy the app sent, so a test can read it.
  int? lastBuyMaxCost;

  /// Proceeds floor of the last sell the app sent.
  int? lastSellMinProceeds;
  bool shouldThrowOnMarketSell = false;
  bool shouldThrowOnVotePeriod = false;
  bool shouldThrowOnSlotStatus = false;
  bool shouldThrowOnSlotList = false;
  String errorMessage = 'Test error';

  @override
  Future<void> stopRPC() async {}

  @override
  Future<(double, double)> balance() async => (1.0, 0.5);

  @override
  Future<List<String>> binaryArgs() async => [];

  @override
  Future<int> getBlockCount() async => 100;

  @override
  Future<BlockchainInfo> getBlockchainInfo() async {
    return BlockchainInfo(
      chain: 'testnet',
      blocks: 100,
      headers: 100,
      bestBlockHash: 'testhash',
      difficulty: 1.0,
      time: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      medianTime: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      verificationProgress: 1.0,
      initialBlockDownload: false,
      chainWork: '',
      sizeOnDisk: 1000000,
      pruned: false,
      warnings: [],
    );
  }

  @override
  List<String> getMethods() => truthcoinRPCMethods;

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    if (method == 'list_open_periods_with_pricing' && openPeriodsError != null) throw Exception(openPeriodsError);
    return switch (method) {
      'list_open_periods_with_pricing' => openPeriodsResponse,
      _ => null,
    };
  }

  @override
  Future<String> getDepositAddress() async => 'tb1qdeposit';

  @override
  Future<String> getSideAddress() async => 'tb1qside';

  @override
  Future<List<CoreTransaction>> listTransactions() async => [];

  @override
  Future<String> withdraw(String address, int amountSats, int sidechainFeeSats, int mainchainFeeSats) async {
    return 'withdraw_txid';
  }

  @override
  Future<String> sideSend(String address, double amount, bool subtractFeeFromAmount) async {
    return 'send_txid';
  }

  @override
  Future<void> connectPeer(String peerAddress) async {}

  @override
  Future<String> createDeposit(String address, double amount, double fee) async => 'deposit_txid';

  @override
  Future<String> generateMnemonic() async => 'test mnemonic words here';

  @override
  Future<String> getBMMInclusions(String blockHash) async => '';

  @override
  Future<String?> getBestMainchainBlockHash() async => 'mainchain_hash';

  @override
  Future<String?> getBestSidechainBlockHash() async => 'sidechain_hash';

  @override
  Future<Map<String, dynamic>?> getBlock(String hash) async => {'hash': hash};

  @override
  Future<int?> getLatestFailedWithdrawalBundleHeight() async => null;

  @override
  Future<PendingWithdrawalBundle?> getPendingWithdrawalBundle() async => null;

  @override
  Future<double> getSidechainWealth() async => 100.0;

  @override
  Future<List<Map<String, dynamic>>> listPeers() async => [];

  @override
  Future<List<SidechainUTXO>> listUTXOs() async => [];

  @override
  Future<List<SidechainUTXO>> listAllUTXOs() async => [];

  @override
  Future<BmmResult> mine(int feeSats) async => BmmResult.empty();

  @override
  Future<void> removeFromMempool(String txid) async {}

  @override
  Future<void> setSeedFromMnemonic(String mnemonic) async {}

  // Wallet addresses
  @override
  Future<List<String>> getWalletAddresses() async {
    if (shouldThrowOnWalletAddresses) {
      throw Exception(errorMessage);
    }
    return walletAddresses;
  }

  // Prediction Markets
  @override
  Future<Map<String, dynamic>> calculateInitialLiquidity({
    required double beta,
    int? numOutcomes,
    String? dimensions,
  }) async {
    return {'liquidity': 10000};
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
  }) async {
    lastMarketCreateDimensions = dimensions;
    lastMarketCreateInitialLiquidity = initialLiquidity;
    lastMarketCreateMaxListingFeeSats = maxListingFeeSats;
    lastMarketCreateFeeRate = feeRate;
    if (marketCreateError != null) throw Exception(marketCreateError);
    return marketCreateResponse;
  }

  @override
  Future<List<Map<String, dynamic>>> marketList() async {
    if (shouldThrowOnMarketList) {
      throw Exception(errorMessage);
    }
    return marketListResponse;
  }

  /// Number of market_get calls, so a test can count the RPC traffic.
  int marketGetCalls = 0;

  @override
  Future<Map<String, dynamic>?> marketGet(String marketId) async {
    marketGetCalls++;
    if (shouldThrowOnMarketGet) {
      throw Exception(errorMessage);
    }
    return marketGetById[marketId] ?? marketGetResponse;
  }

  /// Null stands for a node without the market_price_history method.
  List<Map<String, dynamic>>? marketPriceHistoryResponse;
  Map<String, List<Map<String, dynamic>>> marketPriceHistoryById = {};

  /// Answers each call in place of [marketPriceHistoryResponse] when set.
  Future<List<Map<String, dynamic>>?> Function()? marketPriceHistoryAnswer;

  @override
  Future<List<Map<String, dynamic>>?> marketPriceHistory(String marketId) async {
    final answer = marketPriceHistoryAnswer;
    if (answer != null) return answer();
    return marketPriceHistoryById[marketId] ?? marketPriceHistoryResponse;
  }

  @override
  Future<Map<String, dynamic>> marketBuy({
    required String marketId,
    required int outcomeIndex,
    required double sharesAmount,
    bool? dryRun,
    int? maxCost,
  }) async {
    if (shouldThrowOnMarketBuy) {
      throw Exception(errorMessage);
    }
    if (dryRun != true) {
      lastBuyMaxCost = maxCost;
    }
    return marketBuyResponse;
  }

  @override
  Future<Map<String, dynamic>> marketSell({
    required String marketId,
    required int outcomeIndex,
    required int sharesAmount,
    required String sellerAddress,
    bool? dryRun,
    int? minProceeds,
  }) async {
    if (shouldThrowOnMarketSell) {
      throw Exception(errorMessage);
    }
    if (dryRun != true) {
      lastSellMinProceeds = minProceeds;
    }
    return marketSellResponse;
  }

  @override
  Future<Map<String, dynamic>> marketPositions({String? address, String? marketId}) async {
    lastPositionsAddress = address;
    if (shouldThrowOnMarketPositions) {
      throw Exception(errorMessage);
    }
    if (address != null && marketPositionsByAddress.containsKey(address)) {
      final holdings = marketPositionsByAddress[address]!;
      if (marketId == null) return holdings;
      return {
        ...holdings,
        'positions': [
          for (final position in holdings['positions'] as List)
            if ((position as Map)['market_id'] == marketId) position,
        ],
      };
    }
    return marketPositionsResponse;
  }

  @override
  Future<String> marketAmplifyBeta({required String marketId, required int amountSats}) async {
    lastAmplifyMarketId = marketId;
    lastAmplifyAmountSats = amountSats;
    await amplifyGate?.future;
    return 'amplify_txid';
  }

  // Slots
  @override
  Future<Map<String, dynamic>> slotStatus() async {
    if (shouldThrowOnSlotStatus) throw Exception('slot status failed');
    return slotStatusResponse;
  }

  @override
  Future<List<Map<String, dynamic>>> slotList({int? period, String? status}) async {
    if (shouldThrowOnSlotList) throw Exception(errorMessage);
    return slotListResponse;
  }

  @override
  Future<Map<String, dynamic>?> slotGet(String slotId) async => slotGetResponse;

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
  }) async {
    return 'slot_claim_txid';
  }

  @override
  Future<String> slotClaimCategory({
    required List<Map<String, dynamic>> slots,
    required bool isStandard,
    int? feeRate,
  }) async {
    return 'slot_claim_category_txid';
  }

  // Voting
  @override
  Future<String> getVoterAddress() async => voterAddressResponse;

  @override
  Future<Map<String, dynamic>?> voteVoter(String address) async {
    voteVoterCalls.add(address);
    return voteVoterResponse;
  }

  @override
  Future<List<Map<String, dynamic>>> voteVoters() async => voteVotersResponse;

  @override
  Future<String> voteSubmit({required List<Map<String, dynamic>> votes, int? feeRate, String? voter}) async {
    lastVoteSubmitFeeRate = feeRate;
    lastVoteSubmitVoter = voter;
    lastVotes = votes;
    return voteSubmitResponse;
  }

  @override
  Future<String> voteReveal({required int votingPeriod, int? feeRate, String? voter}) async {
    lastRevealPeriod = votingPeriod;
    lastRevealVoter = voter;
    if (shouldThrowOnReveal) throw Exception('No sealed ballot for period $votingPeriod');
    if (revealError != null) throw Exception(revealError);
    return 'vote_reveal_txid';
  }

  @override
  Future<List<Map<String, dynamic>>> voterAddresses() async => voterAddressesResponse;

  @override
  Future<String> importPrivateKey(String privateKeyHex) async {
    lastImportedKey = privateKeyHex;
    if (shouldThrowOnImportKey) throw Exception(errorMessage);
    return importedAddress;
  }

  @override
  Future<String> marketSendShares({
    required String marketId,
    required int outcomeIndex,
    required int shares,
    required String sender,
    required String dest,
    int? feeRate,
  }) async => 'send_shares_txid';

  @override
  Future<Map<String, dynamic>> channelListMine() async {
    if (shouldThrowOnChannel) throw Exception(errorMessage);
    return channelListMineResponse;
  }

  @override
  Future<Map<String, dynamic>> channelOpen({
    required String marketId,
    required List<String> parties,
    required List<Map<String, dynamic>> opening,
    required int window,
    int? feeRate,
  }) async {
    lastChannelOpen = {'market_id': marketId, 'parties': parties, 'opening': opening, 'window': window};
    if (shouldThrowOnChannel) throw Exception(errorMessage);
    return channelOpenResponse;
  }

  @override
  Future<dynamic> channelSignActor({
    required Map<String, dynamic> transaction,
    required String party,
    required Map<String, dynamic> balance,
  }) async => {'signature': 'actor_proof'};

  @override
  Future<String> channelSendOpen({required String channelId, required dynamic actorProof}) async => 'channel_open_txid';

  @override
  Future<void> channelForget(String channelId) async {
    lastChannelForgotten = channelId;
  }

  @override
  Future<List<dynamic>> channelExport() async => channelExportResponse;

  @override
  Future<int> channelImport(List<dynamic> records) async => records.length;

  @override
  Future<Map<String, dynamic>> channelPropose({
    required String channelId,
    required String party,
    required Map<String, dynamic> trade,
  }) async {
    lastChannelTrade = trade;
    if (shouldThrowOnChannel) throw Exception(errorMessage);
    return channelProposeResponse;
  }

  @override
  Future<Map<String, dynamic>> channelSign({required Map<String, dynamic> state, required String signer}) async => {
    'state': state,
    'authorization': {'signature': 'sig_$signer'},
  };

  @override
  Future<bool> channelStore(Map<String, dynamic> signedState) async {
    lastChannelStored = signedState;
    channelStored.add(signedState);
    return channelStoreResponse;
  }

  @override
  Future<String> channelClose({
    required String channelId,
    required String closer,
    Map<String, dynamic>? state,
    bool accept = false,
    int? feeRate,
  }) async {
    lastChannelClose = {'channel_id': channelId, 'closer': closer, 'state': state, 'accept': accept};
    if (shouldThrowOnChannel) throw Exception(errorMessage);
    return 'channel_close_txid';
  }

  @override
  Future<String> channelPunish({
    required String channelId,
    Map<String, dynamic>? first,
    required Map<String, dynamic> second,
    int? feeRate,
  }) async => 'channel_punish_txid';

  @override
  Future<List<Map<String, dynamic>>> voteList({String? voter, String? decisionId, int? periodId}) async {
    return voteListResponse;
  }

  @override
  Future<Map<String, dynamic>?> votePeriod({int? periodId}) async {
    votePeriodCalls.add(periodId);
    if (shouldThrowOnVotePeriod) {
      throw Exception(errorMessage);
    }
    return votePeriodById[periodId] ?? votePeriodResponse;
  }

  @override
  Future<Map<String, dynamic>> voteSimulate(Map<String, dynamic> scenario) async {
    voteSimulateCalls.add(scenario);
    if (voteSimulateError != null) throw Exception(voteSimulateError);
    return voteSimulateResponse(scenario);
  }

  // Votecoin
  @override
  Future<String> votecoinTransfer({
    required String dest,
    required int amount,
    int? feeRate,
    String? memo,
  }) async {
    return 'votecoin_transfer_txid';
  }

  @override
  Future<int> votecoinBalance(String address) async {
    if (shouldThrowOnVotecoinBalance) {
      throw Exception(errorMessage);
    }
    return votecoinBalanceResponse;
  }

  @override
  Future<String> transferVotecoin({
    required String dest,
    required int amount,
    int? feeRate,
    String? memo,
    String? sender,
  }) async {
    lastVotecoinSender = sender;
    lastVotecoinDest = dest;
    lastVotecoinAmount = amount;
    lastVotecoinFeeRate = feeRate;
    return 'transfer_votecoin_txid';
  }

  // Additional required methods
  @override
  Future<void> refreshWallet() async {}

  @override
  Future<Map<String, dynamic>?> getTransaction(String txid) async {
    return {'txid': txid};
  }

  @override
  Future<Map<String, dynamic>?> getTransactionInfo(String txid) async {
    return {'txid': txid, 'confirmations': 10};
  }

  @override
  Future<List<SidechainUTXO>> myUtxos() async => [];

  @override
  Future<List<SidechainUTXO>> myUnconfirmedUtxos() async => [];

  @override
  Future<String> getNewEncryptionKey() async => 'test_encryption_key';

  @override
  Future<String> getNewVerifyingKey() async => 'test_verifying_key';

  @override
  Future<String> encryptMsg({required String msg, required String encryptionPubkey}) async {
    return 'encrypted_message';
  }

  @override
  Future<String> decryptMsg({required String ciphertext, required String encryptionPubkey}) async {
    return 'decrypted_message';
  }

  @override
  Future<String> signArbitraryMsg({required String msg, required String verifyingKey}) async {
    return 'signed_message';
  }

  @override
  Future<Map<String, dynamic>> signArbitraryMsgAsAddr({required String address, required String msg}) async {
    return {'signature': 'test_signature', 'address': address};
  }

  @override
  Future<bool> verifySignature({
    required String msg,
    required String signature,
    required String verifyingKey,
    required String dst,
  }) async {
    return true;
  }
}
