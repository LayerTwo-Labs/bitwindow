import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:bitwindow/pages/wallet/coin_hold.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/fast_withdrawal_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/utils/deposit_fee.dart';
import 'package:bitwindow/utils/wallet_amount.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_receipt.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// A sidechain that coins can move to or from.
typedef MoveChain = ({int slot, String name, BinaryType? type});

/// The votes a withdrawal bundle must exceed on [network], as the enforcer counts them.
int withdrawalVoteThreshold(BitcoinNetwork network) => switch (network) {
  BitcoinNetwork.BITCOIN_NETWORK_MAINNET => 13150,
  BitcoinNetwork.BITCOIN_NETWORK_ECASH => 6048,
  _ => 5,
};

/// The active sidechains, by slot. The name of a known chain comes from the app.
List<MoveChain> moveChains() => [
  for (final overview in GetIt.I.get<SidechainProvider>().sidechains)
    if (overview != null) moveChainOf(overview.info.slot, overview.info.title),
];

MoveChain moveChainOf(int slot, String title) {
  final module = hostedModules.firstWhereOrNull((m) => m.chain.slot == slot);
  return (slot: slot, name: module?.appName ?? title, type: module?.chain.type);
}

/// The name of [chain]. A chain that the app does not know also shows its slot, because its title is not unique.
String moveChainLabel(MoveChain chain) => chain.type == null ? '${chain.name} · Slot ${chain.slot}' : chain.name;

/// The [moveChainLabel] of the sidechain in [slot].
String slotLabel(int slot) => switch (moveChains().firstWhereOrNull((chain) => chain.slot == slot)) {
  final chain? => moveChainLabel(chain),
  null => chainName(slot),
};

/// A BitNames nickname and the address that holds it.
typedef NicknamePay = ({String name, String ownerAddress});

/// L1 blocks before BitNames lets a deposit spend.
const int nicknameDepositMaturity = 50;

/// A move of coins between L1 and a sidechain, before the user sends it.
class MoveModel extends BaseViewModel {
  static const String defaultPayoutFee = '0.0001';

  final BinaryProvider _binaries = GetIt.I.get<BinaryProvider>();
  final AccountsProvider _accounts = GetIt.I.get<AccountsProvider>();
  final WalletReaderProvider _wallets = GetIt.I.get<WalletReaderProvider>();
  final SidechainProvider _sidechains = GetIt.I.get<SidechainProvider>();
  final TransactionProvider _transactions = GetIt.I.get<TransactionProvider>();
  final FastWithdrawalProvider fastWithdrawal = GetIt.I.get<FastWithdrawalProvider>();
  final FundingWalletBalances fundingBalances = FundingWalletBalances();

  final AmountController amount = AmountController();

  /// The address on the other chain that gets the coins.
  final TextEditingController address = TextEditingController();

  /// The mainchain fee that a withdrawal pays to the miners, in BTC.
  final TextEditingController payoutFee = TextEditingController(text: defaultPayoutFee);

  /// The mainchain fee of a deposit, in BTC.
  final TextEditingController depositFeeText = TextEditingController();
  late final DepositFeeEstimate depositFee = DepositFeeEstimate(depositFeeText);

  MoveChain? _chain;
  bool _deposit;
  bool _fast;
  String? _walletId;
  int? _sidechainFeeSats;

  /// The coins of ZSide that a withdrawal can spend, or null while they are not known.
  int? _transparentSats;

  /// The balance at the last read of [_transparentSats].
  int? _poolBalance;

  /// The node that the form follows, also while it does not run.
  SidechainRPC? _node;
  bool _nodeRuns = false;

  /// Counts the fee estimates, so an old one does not end the wait for a new one.
  int _feeReads = 0;

  /// Counts the changes of the chain, the direction and the node, so an old answer does not land.
  int _run = 0;

  /// The active wallet of the form.
  late String? _activeWalletId = _wallets.activeWalletId;

  /// The address that the form filled in, which follows the wallet until the user types another one.
  String _filledAddress = '';

  /// Why the sidechain gave no address, or null.
  String? addressReadError;
  bool readingAddress = false;

  /// Why the last move did not go out, until the user changes the form.
  String? moveError;
  Object? _failedForm;
  Object get _form => (address.text, amount.sats, payoutFee.text, depositFeeText.text, walletId);

  /// Why a fee or a balance of the sidechain is not known, or null.
  String? readError;

  /// The transaction of the move that went out, with the sats that the other chain gets, or null.
  ({String txid, int sats, String to, String arrives})? moved;

  /// A nickname that the move pays: a deposit to the BitNames address of its owner.
  final NicknamePay? nickname;

  MoveModel({MoveChain? chain, this._deposit = false, this._fast = false, this.nickname})
    : _chain = chain ?? moveChains().firstOrNull {
    if (fastWithdrawal.stage == FastWithdrawalStage.error && fastWithdrawal.withdrawalHash == null) {
      fastWithdrawal.reset();
    }
    _takeFast();
    for (final source in _sources) {
      source.addListener(_onChange);
    }
    fastWithdrawal.addListener(_followChains);
    _wallets.addListener(_followWallets);
    _transactions.addListener(_followAddress);
    _sidechains.addListener(_followChains);
    _followWallets();
    _watchNode();
    unawaited(_load());
  }

  late final List<Listenable> _sources = [
    _binaries,
    if (GetIt.I.isRegistered<DownloadProvider>()) GetIt.I.get<DownloadProvider>(),
    _accounts,
    _wallets,
    _transactions,
    fastWithdrawal,
    fundingBalances,
    amount,
    address,
    payoutFee,
    depositFeeText,
  ];

  /// Selects the fast withdrawal that the server knows, also one that another page asked for. Returns true when the
  /// form changed.
  bool _takeFast() {
    if (nickname != null || fastWithdrawal.withdrawalHash == null) {
      return false;
    }
    final chain = moveChains().firstWhereOrNull((c) => _serverName(c) == fastWithdrawal.layer2Chain);
    if (_fast && !_deposit && chain == _chain) {
      return false;
    }
    _chain = chain;
    _deposit = false;
    _fast = true;
    return true;
  }

  /// Shows the fast withdrawal of the server, or the first sidechain once the list arrives.
  void _followChains() {
    if (_takeFast()) {
      _reset();
    } else if (fastWithdrawal.withdrawalHash == null) {
      _takeFirst();
    }
  }

  void _takeFirst() {
    if (_chain != null) {
      return;
    }
    if (moveChains().firstOrNull case final first?) {
      _chain = first;
      _reset();
    }
  }

  void _watchNode() {
    final node = _chain == null ? null : sidechainRPC(_chain!.slot);
    if (node != _node) {
      _node?.removeListener(_followNode);
      _node = node;
      node?.addListener(_followNode);
    }
    _nodeRuns = node?.connected ?? false;
  }

  /// A node that comes back can hold another wallet, so its address and its fee go.
  void _followNode() {
    if (_node!.connected == _nodeRuns) {
      return;
    }
    _nodeRuns = _node!.connected;
    _run++;
    moveError = null;
    readError = null;
    readingAddress = false;
    _sidechainFeeSats = null;
    if (!_deposit) {
      unawaited(_load());
    } else if (addressFilledIn) {
      _filledAddress = '';
      address.clear();
      unawaited(readAddress());
    }
    notifyListeners();
  }

  void _followWallets() {
    fundingBalances.follow(_wallets.fundingWallets().map((w) => w.id));
    if (_activeWalletId != _wallets.activeWalletId) {
      _activeWalletId = _wallets.activeWalletId;
      _reset();
    }
  }

  void _followAddress() {
    if (!_deposit && addressFilledIn) {
      _filledAddress = displayAddress(_transactions.address);
      address.text = _filledAddress;
    }
  }

  /// True while the form holds the address that it filled in.
  bool get addressFilledIn => address.text == _filledAddress;

  /// Null while no sidechain is active.
  MoveChain? get chain => _chain;
  bool get deposit => _deposit;

  /// The node of [chain], or null while it does not run.
  SidechainRPC? get rpc => _chain == null ? null : connectedSidechainRPC(_chain!.slot);

  /// The name of [chain] on the fast withdrawal server, or null when the server does not serve it.
  /// A sidechain that the app does not know can have the name of a known one.
  static String? _serverName(MoveChain? chain) => chain?.type == null
      ? null
      : FastWithdrawalProvider.supportedLayer2Chains.firstWhereOrNull(
          (name) => name.toLowerCase() == chain!.name.toLowerCase(),
        );

  /// True when the fast withdrawal server serves [chain].
  static bool servesFast(MoveChain chain) => _serverName(chain) != null;

  bool get canBeFast => !_deposit && _serverName(_chain) != null;
  bool get fast => _fast && canBeFast;

  set fast(bool value) {
    _fast = value;
    moveError = null;
    amount.dropMax();
    if (!value) {
      fastWithdrawal.reset();
    }
    notifyListeners();
  }

  String? get walletId => _wallets.resolveFundingWalletId(_walletId);
  WalletData? get wallet => _wallets.fundingWallets().firstWhereOrNull((w) => w.id == walletId);

  /// True when the active wallet does not pay for the deposit.
  bool get paidByOther => walletId != null && walletId != _wallets.activeWalletId;

  /// The balance of the wallet on [chain], or null while it is not known.
  int? get chainSats => _chain == null
      ? null
      : _accounts.ownAccounts.firstWhereOrNull((a) => a.slot == _chain!.slot && a.balanceKnown)?.balanceSats;

  /// The L1 balance: of the paying wallet for a deposit, else of the active wallet.
  int? get l1Sats => _deposit
      ? (walletId == null ? null : fundingBalances.satsFor(walletId!))
      : _accounts.accounts.firstWhereOrNull((a) => a.isBitcoin && a.balanceKnown)?.balanceSats;

  static int? _btcSats(String text) => switch (double.tryParse(text)) {
    final btc? => btcToSatoshi(btc),
    null => null,
  };

  /// Why the deposit pays the minimum fee, or null. A typed fee ends it.
  String? get depositFeeError => depositFee.failed && mainchainFeeSats == depositFee.feeSats ? depositFee.hint : null;

  int? get mainchainFeeSats => _btcSats((_deposit ? depositFeeText : payoutFee).text);

  /// The fee the sidechain takes from a withdrawal, or null while it is not known. A deposit pays none.
  int? get sidechainFeeSats => _deposit ? null : _sidechainFeeSats;

  /// The fee rate of the sidechain, which takes the place of [sidechainFeeSats], or null.
  String? get sidechainFeeRate => switch (_deposit ? null : rpc?.feeRateSatPerByte) {
    final rate? => '$rate sat/byte',
    null => null,
  };

  /// The most that can move, or null while a balance or a fee is not known.
  int? get maxSats {
    final fee = mainchainFeeSats;
    if (_deposit) {
      final available = l1Sats;
      return available == null || fee == null ? null : max(available - _heldSats - fee, 0);
    }
    final available = rpc is ZSideRPC ? _transparentSats : chainSats;
    final sidechainFee = _sidechainFeeSats;
    if (available == null || sidechainFee == null || (!fast && fee == null)) {
      return null;
    }
    return max(available - sidechainFee - btcToSatoshi(rpc?.feeRateReserve ?? 0) - (fast ? 0 : fee!), 0);
  }

  /// The coins in the balance of the paying wallet that no new transaction may spend, such as the change of an open
  /// BMM bid. Only the coins of the active wallet are known.
  int get _heldSats {
    if (paidByOther) {
      return 0;
    }
    final holds = CoinHolds.current();
    final waiting = _transactions.walletTransactions.where((tx) => tx.confirmations == 0);
    final bids = {
      for (final tx in waiting)
        if (tx.hasBmmBid()) tx.txid,
    };
    final sent = {
      for (final tx in waiting)
        if (walletNetSats(tx) < 0) tx.txid,
    };
    return _transactions.utxos
        .where((u) {
          final txid = u.output.split(':').first;
          return u.safe &&
              (u.confirmations > 0
                  ? holds.isHeld(u.output)
                  : bids.contains(txid) || ((u.isChange || sent.contains(txid)) && holds.isHeld(u.output)));
        })
        .map((u) => u.valueSats.toInt())
        .sum;
  }

  /// True while a move or a request to the server runs.
  bool get working => isBusy || fastWithdrawal.stage == FastWithdrawalStage.requesting;

  /// Why the coins of this wallet cannot pay the open fast withdrawal, or null.
  String? get fastBlocker {
    if (fastWithdrawal.l2Txid != null) {
      return null;
    }
    if (fastWithdrawal.otherOwner ?? seedlessNote(chain?.name) case final text?) {
      return text;
    }
    final (max, total, fee) = (maxSats, _btcSats(fastWithdrawal.l2Amount ?? ''), fastWithdrawal.serverFeeSats);
    if (fastWithdrawal.paidTxid == null && max != null && total != null && fee != null && total > max) {
      final most = GetIt.I.get<FormatterProvider>().formatSats(max > fee ? max - fee : 0);
      return 'Your balance does not pay the server fee too. You can move $most at most.';
    }
    return null;
  }

  Future<void> fillMax() async {
    if (maxSats case final max?) {
      amount.fillMax(max);
    }
  }

  void _onChange() {
    if (moveError != null && !isBusy && _form != _failedForm) {
      moveError = null;
    }
    if (!_deposit && _poolBalance != chainSats) {
      unawaited(_readPool());
    }
    if (!working && amount.followMax(maxSats)) {
      return;
    }
    notifyListeners();
  }

  bool get overBalance => switch (maxSats) {
    final max? => (amount.sats ?? 0) > max,
    null => false,
  };

  /// The time a slow withdrawal takes, such as "In 6 to 12 weeks".
  String get slowTime {
    final threshold = withdrawalVoteThreshold(GetIt.I.get<BitcoinConfProvider>().network);
    return 'In ${withdrawalDuration(threshold)}';
  }

  /// What the user must do before a move, or null.
  String? get blocker {
    if (_chain == null) {
      return _sidechains.error ?? 'No sidechain is active.';
    }
    // The user can pay a fast withdrawal from another wallet.
    if (fast) {
      return null;
    }
    if (!_deposit && rpc == null) {
      return '${_chain!.name} must run before you can move coins out of it.';
    }
    if (!_deposit) {
      if (seedlessNote(_chain!.name) case final note?) {
        return note;
      }
    }
    if (_deposit && walletId == null) {
      return 'No wallet can pay for the move.';
    }
    if (overBalance) {
      return 'You can move ${GetIt.I.get<FormatterProvider>().formatSats(maxSats!)} at most.';
    }
    return null;
  }

  /// The sidechain whose stopped node blocks a move out of it, or null.
  Sidechain? get stopped => _deposit || rpc != null
      ? null
      : _binaries.binaries.whereType<Sidechain>().firstWhereOrNull((b) => b.type == _chain?.type);

  bool get canMove =>
      !working &&
      blocker == null &&
      (amount.sats ?? 0) > 0 &&
      (fast || (address.text.trim().isNotEmpty && (_deposit ? !_feeWaits : sidechainFeeSats != null)));

  void selectChain(MoveChain chain) {
    if (chain == _chain) {
      return;
    }
    _chain = chain;
    fastWithdrawal.reset();
    _reset();
  }

  /// Turns the direction around.
  void turn() {
    _deposit = !_deposit;
    fastWithdrawal.reset();
    _reset();
  }

  void selectWallet(String id) {
    amount.dropMax();
    _walletId = id;
    notifyListeners();
    unawaited(setFeeTarget(depositFee.confTarget));
  }

  /// The fee of the target before, while the estimate of the new target runs.
  String? _staleFee;
  bool get _feeWaits => _staleFee == depositFeeText.text;

  Future<void> setFeeTarget(int blocks) async {
    final read = ++_feeReads;
    _staleFee = depositFeeText.text;
    notifyListeners();
    await depositFee.refresh(blocks, walletId: walletId, keepEdits: true);
    if (disposed || read != _feeReads) {
      return;
    }
    _staleFee = null;
    notifyListeners();
  }

  void _reset() {
    amount.dropMax();
    moveError = null;
    readError = null;
    addressReadError = null;
    readingAddress = false;
    _sidechainFeeSats = null;
    _filledAddress = '';
    address.clear();
    _run++;
    _watchNode();
    unawaited(_load());
    notifyListeners();
  }

  Future<void> _load() async {
    if (_deposit) {
      await Future.wait([readAddress(), setFeeTarget(depositFee.confTarget)]);
      return;
    }
    _followAddress();
    final run = _run;
    _transparentSats = null;
    unawaited(_readPool());
    try {
      final fee = await rpc?.sideEstimateFee();
      if (_run == run) {
        _sidechainFeeSats = fee == null ? null : btcToSatoshi(fee);
      }
    } catch (e) {
      if (_run == run) {
        readError = 'Could not read the sidechain fee: $e';
      }
    }
    notifyListeners();
  }

  Future<void> _readPool() async {
    if (rpc case final ZSideRPC zside) {
      final run = _run;
      _poolBalance = chainSats;
      try {
        final pools = await zside.getBalanceBreakdown();
        if (disposed || _run != run) {
          return;
        }
        _transparentSats = pools.availableTransparentSats;
      } catch (e) {
        if (disposed || _run != run) {
          return;
        }
        readError = 'Could not read the transparent coins: $e';
      }
      _onChange();
    }
  }

  /// Asks the sidechain for a deposit address. An address the user types in the meantime wins.
  Future<void> readAddress() async {
    final chain = _chain;
    if ((nickname, chain) case (final pay?, final chain?)) {
      _filledAddress = formatDepositAddress(pay.ownerAddress, chain.slot);
      address.text = _filledAddress;
      notifyListeners();
      return;
    }
    final node = rpc;
    if (chain == null || node == null) {
      addressReadError = chain == null ? null : '${chain.name} is not running. Paste a deposit address.';
      notifyListeners();
      return;
    }
    if (seedlessNote(chain.name) case final note?) {
      addressReadError = '$note Or paste a deposit address.';
      notifyListeners();
      return;
    }
    final run = _run;
    final before = address.text;
    readingAddress = true;
    addressReadError = null;
    notifyListeners();
    try {
      final read = await node.getDepositAddress();
      if (disposed || _run != run) {
        return;
      }
      if (address.text == before) {
        _filledAddress = read;
        address.text = read;
      }
    } catch (e) {
      if (disposed || _run != run) {
        return;
      }
      addressReadError = '$e';
    }
    readingAddress = false;
    notifyListeners();
  }

  Future<void> move() async {
    if (fast) {
      moveError = null;
      final form = _form;
      fastWithdrawal.setLayer2Chain(_serverName(_chain)!);
      await fastWithdrawal.requestWithdrawal(amountInput(amount.sats!, BitcoinUnit.btc));
      if (!disposed && fastWithdrawal.stage == FastWithdrawalStage.idle) {
        moveError = fastWithdrawal.errorMessage;
        _failedForm = form;
        notifyListeners();
      }
      return;
    }
    moveError = null;
    setBusy(true);
    final sats = amount.sats!;
    final to = nickname?.name ?? (_deposit ? _chain!.name : activeTicker.name);
    final arrives = nickname != null
        ? 'After $nicknameDepositMaturity ${activeTicker.name} blocks (about 8 hours)'
        : !_deposit
        ? slowTime
        : _chain!.type == null
        ? 'At once, later, or never'
        : 'After about 2 blocks';
    try {
      final sent = _deposit ? null : SentWithdrawals(rpc!, _wallets.activeWalletId!);
      final txid = _deposit ? await _sendDeposit(sats) : await _sendWithdrawal(sats);
      if (txid != null) {
        if (sent != null) {
          await followWithdrawal(sent, txid);
          unawaited(_accounts.readWithdrawals(sent.rpc.chain.registryKey));
        }
        moved = (txid: txid, sats: sats, to: to, arrives: arrives);
        unawaited(_transactions.fetch());
        unawaited(GetIt.I.get<BalanceProvider>().fetch());
        unawaited(GetIt.I.get<SidechainProvider>().fetch());
      }
    } catch (e) {
      moveError = '$e';
    } finally {
      _failedForm = disposed ? null : _form;
      setBusy(false);
    }
    if (moveError case final error? when disposed) {
      GetIt.I.get<NotificationProvider>().add(
        title: 'Could not move the coins to $to',
        content: error,
        dialogType: DialogType.error,
      );
    }
  }

  /// The txid, or null when a field is wrong.
  Future<String?> _sendDeposit(int sats) async {
    final chain = _chain!;
    final btc = amountInput(sats, BitcoinUnit.btc);
    moveError = depositFieldsError(
      address: address.text.trim(),
      amount: btc,
      fee: depositFeeText.text,
      slot: chain.slot,
      name: chain.name,
    );
    if (moveError != null) {
      return null;
    }
    return GetIt.I.get<BitwindowRPC>().wallet.createSidechainDeposit(
      walletId!,
      chain.slot,
      address.text.trim(),
      double.parse(btc),
      double.parse(depositFeeText.text),
    );
  }

  Future<String?> _sendWithdrawal(int sats) async {
    final mainFee = mainchainFeeSats;
    final sidechainFee = _sidechainFeeSats!;
    final node = rpc!;
    final run = _run;
    if (mainFee == null || mainFee <= 0) {
      moveError = 'Enter a mainchain fee';
      return null;
    }
    final payTo = nodeAddressOfNode(address.text);
    final checked = await GetIt.I.get<OrchestratorRPC>().coreRawCall(
      'validateaddress',
      paramsJson: jsonEncode([payTo]),
    );
    if (!isValidAddressResult(checked.resultJson)) {
      moveError = notParentChainAddress;
      return null;
    }
    if (disposed || _run != run) {
      moveError = disposed ? 'You closed the move before it went out.' : 'The move changed. Look at it again.';
      return null;
    }
    return node.withdraw(payTo, sats, sidechainFee, mainFee);
  }

  @override
  void dispose() {
    _node?.removeListener(_followNode);
    for (final source in _sources) {
      source.removeListener(_onChange);
    }
    fastWithdrawal.removeListener(_followChains);
    _wallets.removeListener(_followWallets);
    _transactions.removeListener(_followAddress);
    _sidechains.removeListener(_followChains);
    fundingBalances.dispose();
    amount.dispose();
    address.dispose();
    payoutFee.dispose();
    depositFee.close();
    depositFeeText.dispose();
    super.dispose();
  }
}
