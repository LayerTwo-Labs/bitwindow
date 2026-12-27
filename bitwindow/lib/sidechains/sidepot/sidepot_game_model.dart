import 'dart:async';

import 'package:bitwindow/sidechains/sidepot/sidepot_fee.dart';
import 'package:bitwindow/sidechains/sidepot/sidepot_pending.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The title of the page while the node gives no game.
String sidepotWaitTitle(String? error) =>
    error == null ? 'Waiting for the Sidepot node' : 'The Sidepot node is not answering';

/// What to do while the node gives no game.
String sidepotWaitText(String? error) => error == null
    ? 'The first start takes about 15 minutes while it reads the eCash headers.'
    : 'Stop Sidepot and start it again. If Stop does nothing, close BitWindow, end sidepot-node in the '
          'task manager, and open BitWindow again.';

const _coin = 100000000;

/// An amount of sats in ECX, with no zeros at the end.
String sidepotEcx(num sats) {
  final negative = sats < 0;
  final whole = sats.abs() ~/ _coin;
  var part = (sats.abs() % _coin).toInt().toString().padLeft(8, '0');
  part = part.replaceFirst(RegExp(r'0+$'), '');
  return '${negative ? '-' : ''}$whole${part.isEmpty ? '' : '.$part'}';
}

/// A typed amount of ECX in sats, or null when it isn't one.
int? _sats(String text) {
  final match = RegExp(r'^(\d{0,8})(?:[.,](\d{0,8}))?$').firstMatch(text.trim());
  if (match == null || ((match.group(1) ?? '').isEmpty && (match.group(2) ?? '').isEmpty)) {
    return null;
  }
  final whole = int.parse((match.group(1) ?? '').isEmpty ? '0' : match.group(1)!);
  final part = int.parse((match.group(2) ?? '').padRight(8, '0'));
  return whole * _coin + part;
}

/// The game, the game account of this wallet, and the moves that this install sent.
class SidepotGameModel extends ChangeNotifier {
  SidepotRPC get _rpc => GetIt.I.get<SidepotRPC>();

  Timer? _timer;
  bool _reading = false;

  /// The game and the account of the last Sidepot block.
  Map<String, dynamic>? finalGame;
  Map<String, dynamic>? finalAccount;
  String? readError;

  /// The moves this install sent whose outcome is not final yet, for every game account it has used.
  List<PendingMove> _pending = [];
  bool _pendingLoaded = false;

  /// This wallet's eCash transactions that are in a block, and the node's waiting Sidepot transactions.
  Map<String, int> _mined = {};
  Set<String>? _sidepotMempool;

  /// The eCash fee rate a move pays when the field is left empty, in sat/vB. Null until the wallet gives an estimate.
  int? suggestedFee;
  String? suggestedFeeError;
  DateTime? _suggestedFeeAt;

  final keysField = TextEditingController(text: '1');
  final feeField = TextEditingController();
  final moveField = TextEditingController();
  final cashoutField = TextEditingController();

  /// The name of the move that runs: buy, cashout or move.
  String? busy;
  String? said;

  /// The move that [said] is about.
  String? saidOf;
  bool saidBad = false;

  bool _alive = true;

  /// True when the panel of the running move closed before the move ended.
  bool _panelLeft = false;

  SidepotGameModel() {
    keysField.addListener(_redraw);
    unawaited(_loadPending().then((_) => _read()));
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_read()));
  }

  @override
  void dispose() {
    _alive = false;
    _timer?.cancel();
    keysField.dispose();
    feeField.dispose();
    moveField.dispose();
    cashoutField.dispose();
    super.dispose();
  }

  void _redraw() => _set(() {});

  void _set(void Function() change) {
    change();
    if (_alive) {
      notifyListeners();
    }
  }

  Future<void> _read() async {
    if (_reading) {
      return;
    }
    _reading = true;
    try {
      final game = await _rpc.callRAW('game_state');
      final account = await _rpc.callRAW('game_my_account');
      final mined = await _minedAt();
      final mempool = await _waitingSidepotTxids();
      await _readSuggestedFee();
      if (!_alive) {
        return;
      }
      _set(() {
        finalGame = game is Map ? Map<String, dynamic>.from(game) : null;
        finalAccount = account is Map ? Map<String, dynamic>.from(account) : null;
        _mined = mined ?? _mined;
        _sidepotMempool = mempool;
        readError = null;
      });
      _settlePending();
    } catch (error) {
      if (_alive) {
        _set(() {
          readError = '$error';
          finalGame = null;
          finalAccount = null;
        });
      }
    } finally {
      _reading = false;
    }
  }

  /// The game as of the newest eCash block the node has read, when it gives one.
  Map<String, dynamic>? get now {
    final game = finalGame;
    if (game == null) {
      return null;
    }
    final preview = game['preview'];
    return preview is Map ? Map<String, dynamic>.from(preview) : game;
  }

  /// The game account as of the newest eCash block the node has read, when it gives one.
  Map<String, dynamic>? get mine {
    final account = finalAccount;
    if (account == null) {
      return null;
    }
    final preview = account['preview'];
    return preview is Map ? Map<String, dynamic>.from(preview) : account;
  }

  int intOf(Map<String, dynamic>? from, String name) => (from?[name] as num?)?.toInt() ?? 0;

  String get address => '${finalAccount?['address'] ?? ''}';

  /// This game account's moves among the pending ones.
  List<PendingMove> get myPending => _pending.where((m) => m.account == address).toList();

  PendingFacts get facts => PendingFacts(
    confirmedNonce: intOf(finalAccount, 'nonce'),
    previewNonce: intOf(mine, 'nonce'),
    clock: intOf(now, 'clock'),
    height: intOf(now, 'l1_height'),
    minedAt: _mined,
    sidepotMempool: _sidepotMempool,
  );

  int get price => intOf(now, 'price_sats');
  int get balance => intOf(mine, 'balance_sats');
  int get finalBalance => intOf(finalAccount, 'balance_sats');
  int get height => intOf(now, 'l1_height');

  /// The eCash block that changes the rules, or 0.
  int get fork => intOf(finalGame, 'fork_height');
  bool get beforeFork => fork > 0 && height < fork;

  /// The number of keys in the field, or 0.
  int get keyCount => int.tryParse(keysField.text.trim()) ?? 0;

  /// This account's pending moves that can still count.
  List<PendingMove> get openMoves => myPending.where((m) => isOpen(stageOf(m, facts))).toList();

  /// About what the account holds after [openMoves].
  int get balanceAfterMoves => balanceAfter(balance, price, myPending, facts);

  ClientSettings get _settings => GetIt.I.get<ClientSettings>();

  Future<void> _loadPending() async {
    try {
      final saved = await _settings.getValue(SidepotPendingSetting());
      _pending = [...SidepotPendingSetting.decode(saved.value), ..._pending];
    } catch (_) {
      // Without the saved list the moves sent from now on are still shown.
    }
    _pendingLoaded = true;
  }

  void _savePending() {
    if (!_pendingLoaded) {
      return;
    }
    unawaited(
      _settings
          .setValue(SidepotPendingSetting(newValue: SidepotPendingSetting.encode(_pending)))
          .then<void>((_) {}, onError: (_) {}),
    );
  }

  void _addPending(PendingMove move) {
    _set(() => _pending = [..._pending, move]);
    _savePending();
  }

  void dismiss(PendingMove move) {
    _set(() => _pending = _pending.where((m) => m.txid != move.txid).toList());
    _savePending();
  }

  /// Drops this account's moves that are final, and notes the ones newly seen in an eCash block.
  void _settlePending() {
    if (finalAccount == null || address.isEmpty || myPending.isEmpty) {
      return;
    }
    final others = _pending.where((m) => m.account != address).toList();
    final mine = settled(myPending, facts);
    final next = [...others, ...mine];
    if (SidepotPendingSetting.encode(next) == SidepotPendingSetting.encode(_pending)) {
      return;
    }
    _set(() => _pending = next);
    _savePending();
  }

  /// This wallet's eCash transactions that are in a block, each with the height of that block, or null when
  /// there is nothing to look for or the wallet could not be read.
  Future<Map<String, int>?> _minedAt() async {
    final walletId = _walletId;
    if (walletId == null || !_pending.any((m) => m.kind != PendingKind.fund && m.minedSeenAt == 0)) {
      return null;
    }
    try {
      final listed = await GetIt.I.get<OrchestratorRPC>().wallet.listTransactions(walletId: walletId);
      final tip = GetIt.I.get<SyncProvider>().mainchainSyncInfo?.progressCurrent.toInt() ?? 0;
      return {
        for (final tx in listed.transactions)
          if (tx.confirmations > 0) tx.txid: tip > 0 ? tip - tx.confirmations + 1 : 0,
      };
    } catch (_) {
      return null;
    }
  }

  /// The Sidepot transactions the node holds for the next Sidepot block, or null when it could not say.
  Future<Set<String>?> _waitingSidepotTxids() async {
    if (!_pending.any((m) => m.kind == PendingKind.fund)) {
      return null;
    }
    try {
      final listed = await _rpc.callRAW('list_mempool');
      if (listed is! List) {
        return null;
      }
      return {
        for (final tx in listed)
          if (tx is Map && tx['txid'] is String) tx['txid'] as String,
      };
    } catch (_) {
      return null;
    }
  }

  /// A signed move's field, as the node returned it.
  int _field(dynamic signed, String name) => signed is Map ? (signed[name] as num?)?.toInt() ?? 0 : 0;

  String? get _walletId => GetIt.I.get<WalletReaderProvider>().activeWalletId;

  Future<void> _run(String what, Future<String> Function() action) async {
    if (busy != null) {
      return;
    }
    _set(() {
      busy = what;
      said = null;
      saidOf = what;
      _panelLeft = false;
    });
    try {
      final result = await action();
      if (_alive) {
        _set(() {
          said = result;
          saidBad = false;
        });
      }
    } catch (error) {
      if (_alive) {
        _set(() {
          said = '$error'.replaceFirst('Exception: ', '');
          saidBad = true;
        });
      }
    } finally {
      if (_alive) {
        _set(() => busy = null);
      }
      unawaited(_read());
    }
  }

  /// Reads the suggested fee rate again when the last reading is a minute old.
  Future<void> _readSuggestedFee() async {
    final at = _suggestedFeeAt;
    if (at != null && DateTime.now().difference(at) < const Duration(minutes: 1)) {
      return;
    }
    _suggestedFeeAt = DateTime.now();
    try {
      final estimate = await GetIt.I.get<OrchestratorRPC>().wallet.estimateFee(1);
      suggestedFee = estimate == null ? null : entryFeeRate(estimate);
      suggestedFeeError = null;
    } catch (error) {
      suggestedFee = null;
      suggestedFeeError = '$error';
    }
  }

  /// Sends one signed move as the data of an eCash transaction from the BitWindow wallet.
  Future<String> _carry(dynamic signed, int? feeRate) async {
    final entry = signed is Map ? signed['entry'] : null;
    if (entry is! String || entry.isEmpty) {
      throw Exception('The node did not sign the move.');
    }
    final walletId = _walletId;
    if (walletId == null) {
      throw Exception('No BitWindow wallet is open to pay the eCash network fee.');
    }
    final wallet = GetIt.I.get<OrchestratorRPC>().wallet;
    final sent = await wallet.sendTransaction(
      walletId: walletId,
      destinations: {},
      opReturnHex: entry,
      feeRateSatPerVbyte: feeRate?.toDouble(),
    );
    return sent.txid;
  }

  Future<void> buy() => _run('buy', () async {
    final count = int.tryParse(keysField.text.trim());
    if (count == null || count < 1 || count > 1000) {
      throw Exception('Give a number of keys from 1 to 1000.');
    }
    // Read before signing: a fee rate that cannot be used must not cost the account a nonce.
    final feeRate = moveFeeRate(feeField.text, suggestedFee);
    final signed = await _rpc.callRAW('game_sign_buy', [count, null]);
    final txid = await _carry(signed, feeRate);
    _addPending(
      PendingMove(
        kind: PendingKind.buy,
        account: address,
        txid: txid,
        nonce: _field(signed, 'nonce'),
        expires: _field(signed, 'expires'),
        keys: count,
        maxPriceSats: _field(signed, 'max_price_sats'),
      ),
    );
    return 'Buy sent in eCash transaction $txid. It counts once that transaction is in a block.';
  });

  Future<void> cashOut() => _run('cashout', () async {
    final typed = cashoutField.text.trim();
    final amount = typed.isEmpty ? 0 : _sats(typed);
    if (amount == null || (typed.isNotEmpty && amount == 0)) {
      throw Exception('Give the amount in ECX, or leave it empty for everything.');
    }
    final feeRate = moveFeeRate(feeField.text, suggestedFee);
    final signed = await _rpc.callRAW('game_sign_cashout', [amount, null]);
    final txid = await _carry(signed, feeRate);
    _addPending(
      PendingMove(
        kind: PendingKind.cashout,
        account: address,
        txid: txid,
        nonce: _field(signed, 'nonce'),
        expires: _field(signed, 'expires'),
        amountSats: amount,
      ),
    );
    return 'Cash-out sent in eCash transaction $txid. The coins arrive in the Sidepot balance of this wallet.';
  });

  Future<void> moveToGame() => _run('move', () async {
    final amount = _sats(moveField.text);
    if (amount == null || amount <= 0) {
      throw Exception('Give the amount in ECX.');
    }
    final txid = await _rpc.callRAW('game_fund', [amount, null, null]);
    if (txid is String && txid.isNotEmpty) {
      _addPending(PendingMove(kind: PendingKind.fund, account: address, txid: txid, amountSats: amount));
    }
    return 'Moved in Sidepot transaction $txid. The game account is credited with the next Sidepot block.';
  });

  /// What a pending move is, in words.
  String moveTitle(PendingMove move, int price) => switch (move.kind) {
    PendingKind.buy =>
      'Buy ${move.keys} ${move.keys == 1 ? 'key' : 'keys'}: about ${sidepotEcx(move.keys * price)} ECX, at most ${sidepotEcx(move.keys * move.maxPriceSats)} ECX',
    PendingKind.cashout => move.amountSats == 0 ? 'Cash out everything' : 'Cash out ${sidepotEcx(move.amountSats)} ECX',
    PendingKind.fund => 'Move ${sidepotEcx(move.amountSats)} ECX into the game',
  };

  /// How far a pending move has got, in words.
  String stageText(PendingMove move, PendingStage stage) => switch (stage) {
    PendingStage.waiting =>
      move.kind == PendingKind.fund ? 'Waiting for the next Sidepot block.' : 'Waiting for an eCash block.',
    PendingStage.mined => 'In an eCash block. Waiting for the node to count it.',
    PendingStage.counted => 'Counted. The next Sidepot block makes it final.',
    PendingStage.passed => 'Settled: a later move of yours has counted, so this one can no longer change anything.',
    PendingStage.rejected => 'Did not count. It is in an eCash block, and the game refused it: the balance or the price limit did not cover it, or a later move counted first.',
    PendingStage.expired => 'Did not count. Its time ran out before it reached a block the game takes it in.',
    PendingStage.done => 'Final.',
  };

  /// The result of a move whose panel closed before the move ended.
  String? get missedResult => _panelLeft && busy == null ? said : null;

  /// Notes that the panel of the move [what] opened. It shows the form again after a move that went out.
  void openPanel(String what) {
    if (saidOf != what) {
      return;
    }
    _panelLeft = false;
    if (busy == null && !saidBad) {
      said = null;
    }
  }

  /// Notes that the panel of the move [what] closed. A result that the panel showed goes away with it.
  void leavePanel(String what) {
    if (saidOf != what) {
      return;
    }
    if (busy != null) {
      _panelLeft = true;
    } else {
      said = null;
    }
  }
}
