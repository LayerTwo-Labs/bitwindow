import 'dart:async';
import 'dart:convert';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

/// One chain of the active wallet: Bitcoin, or one sidechain.
class AccountInfo {
  final String key;
  final String name;

  /// Null for Bitcoin.
  final int? slot;
  final int balanceSats;

  /// True once the balance was read.
  final bool loaded;

  /// Why the last balance read failed, or null.
  final String? balanceError;

  const AccountInfo({
    required this.key,
    required this.name,
    this.slot,
    this.balanceSats = 0,
    this.loaded = true,
    this.balanceError,
  });

  /// True when [balanceSats] comes from a read that worked.
  bool get balanceKnown => loaded && balanceError == null;

  bool get isBitcoin => slot == null;
}

/// The icon of the account with [key].
SailSVGAsset accountIconByKey(String key) =>
    key == bitcoinAccountKey ? accountIcon(null) : accountIcon(hostedModuleByKey(key)?.chain);

/// The icon of the account of [chain].
SailSVGAsset accountIcon(Binary? chain) => switch (chain) {
  null => SailSVGAsset.bitcoin,
  Thunder() => SailSVGAsset.zap,
  BitNames() => SailSVGAsset.atSign,
  BitNamesII() => SailSVGAsset.atSign,
  BitAssets() => SailSVGAsset.gem,
  Truthcoin() => SailSVGAsset.scale,
  ZSide() => SailSVGAsset.shield,
  CoinShift() => SailSVGAsset.shuffle,
  Sidepot() => SailSVGAsset.spade,
  _ => SailSVGAsset.layers,
};

/// "Bitcoin and 2 sidechains", "Bitcoin only", or "Watch-only · Bitcoin only".
String accountsSummary({required int sidechains, bool watchOnly = false}) {
  if (watchOnly) {
    return 'Watch-only · Bitcoin only';
  }
  if (sidechains == 0) {
    return 'Bitcoin only';
  }
  return 'Bitcoin and $sidechains sidechain${sidechains == 1 ? '' : 's'}';
}

/// The last balance of each sidechain account of each wallet, by "network:walletId", then chain key.
class AccountBalancesSetting extends SettingValue<Map<String, Map<String, int>>> {
  @override
  String get key => 'account_last_balances';

  AccountBalancesSetting({super.newValue});

  @override
  Map<String, Map<String, int>> defaultValue() => {};

  @override
  Map<String, Map<String, int>>? fromJson(String jsonString) {
    try {
      final raw = json.decode(jsonString) as Map<String, dynamic>;
      return {
        for (final entry in raw.entries)
          entry.key: {
            for (final chain in (entry.value as Map<String, dynamic>).entries) chain.key: chain.value as int,
          },
      };
    } catch (e) {
      return null;
    }
  }

  @override
  String toJson() => json.encode(value);

  @override
  SettingValue<Map<String, Map<String, int>>> withValue([Map<String, Map<String, int>>? value]) =>
      AccountBalancesSetting(newValue: value);
}

/// What the wallet menu shows for one wallet, before the unit format.
class WalletTotal {
  final int sidechains;
  final int? totalSats;
  final bool watchOnly;

  const WalletTotal({required this.sidechains, required this.totalSats, this.watchOnly = false});

  String get subtitle => accountsSummary(sidechains: sidechains, watchOnly: watchOnly);
}

/// The accounts of the active wallet, their merged activity, and the last known total of every wallet.
const Duration _readInterval = Duration(seconds: 10);

/// Why the active wallet does not use [chain], or null. A sidechain takes its keys from a seed on this computer.
String? seedlessNote(String? chain) {
  final wallet = GetIt.I.get<WalletReaderProvider>().activeWallet;
  return wallet == null || !wallet.isSeedless
      ? null
      : '${wallet.name} has no seed on this computer. Select a wallet with a seed to use ${chain ?? 'a sidechain'}.';
}

class AccountsProvider extends ChangeNotifier {
  List<AccountInfo> accounts;
  List<ActivityItem> activity;

  /// The total of each wallet, by wallet id.
  Map<String, WalletTotal> walletTotals;

  /// The last balance of each sidechain of the active wallet that does not run, by chain key.
  Map<String, int> stoppedBalances;

  /// Why a read failed, or null.
  String? readError;

  /// True once the Bitcoin history was read.
  bool activityLoaded;

  final bool _live;

  AccountsProvider.fixed({
    required this.accounts,
    this.activity = const [],
    this.walletTotals = const {},
    this.stoppedBalances = const {},
    this.stoppedActivity = const {},
    this.unconfirmedWithdrawals = const [],
    this.stoppedTransactions = const {},
    this.readError,
    this.activityLoaded = true,
  }) : _live = false;

  AccountsProvider()
    : accounts = const [],
      activity = const [],
      walletTotals = const {},
      stoppedBalances = const {},
      stoppedActivity = const {},
      unconfirmedWithdrawals = const [],
      stoppedTransactions = const {},
      activityLoaded = false,
      _live = true {
    _settings = GetIt.I.get<ClientSettings>();
    for (final source in _sources) {
      source.addListener(_schedule);
    }
    _hosted?.addListener(_onSessions);
    _onSessions();
    unawaited(_loadStored());
  }

  bool get _seedless => _walletReader.activeWallet?.isSeedless ?? false;

  /// The accounts that the active wallet holds the keys of. A wallet with no seed has only Bitcoin.
  List<AccountInfo> get ownAccounts => _seedless ? accounts.where((a) => a.isBitcoin).toList() : accounts;

  /// The [activity] of [ownAccounts].
  List<ActivityItem> get ownActivity =>
      _seedless ? activity.where((a) => a.kind == ActivityKind.deposit).toList() : activity;

  /// The deposits and withdrawals of each stopped sidechain, by slot, as its node gave them last.
  Map<int, List<ActivityItem>> stoppedActivity;

  /// The wallet transactions of each stopped sidechain, by slot, as its node gave them last.
  Map<int, List<CoreTransaction>> stoppedTransactions;

  /// The withdrawals from the running sidechains that no sidechain block holds. [activity] leaves them out.
  List<ActivityItem> unconfirmedWithdrawals;

  /// [ownActivity] with [unconfirmedWithdrawals] and the last known deposits and withdrawals of the stopped sidechains,
  /// newest first.
  List<ActivityItem> get history => _seedless || (stoppedActivity.isEmpty && unconfirmedWithdrawals.isEmpty)
      ? ownActivity
      : ([
          ...unconfirmedWithdrawals,
          for (final move in activity)
            if (!stoppedActivity.containsKey(move.slot)) move,
          ...stoppedActivity.values.flattened,
        ]..sort(newestActivityFirst));

  /// Reads the withdrawals of the running sidechain [key] again.
  Future<void> readWithdrawals(String key) async => _readers[key]?.read();

  int get totalSats => accounts.fold(0, (sum, a) => sum + a.balanceSats);

  /// The total of the active wallet, with the last balance of each chain that does not run. The sum is null until
  /// every balance is known.
  WalletTotal get allChains {
    if (_seedless) {
      final bitcoin = account(bitcoinAccountKey);
      return WalletTotal(
        sidechains: 0,
        totalSats: bitcoin != null && bitcoin.balanceKnown ? bitcoin.balanceSats : null,
      );
    }
    return WalletTotal(
      sidechains: sidechainCount + stoppedBalances.length,
      totalSats: balancesKnown ? totalSats + stoppedBalances.values.sum : null,
    );
  }

  /// The totals of the wallet menu. A wallet with no seed counts only Bitcoin.
  Map<String, WalletTotal> get ownTotals => {
    for (final MapEntry(key: id, value: total) in walletTotals.entries)
      id: total.watchOnly
          ? total
          : id == _walletReader.activeWalletId
          ? allChains
          : _walletReader.wallets.any((w) => w.id == id && w.isSeedless)
          ? WalletTotal(sidechains: 0, totalSats: _otherWallets.satsFor(id))
          : total,
  };

  /// True when every balance comes from a read that worked.
  bool get balancesKnown => accounts.isNotEmpty && accounts.every((a) => a.balanceKnown);

  /// The first failed balance read, or null.
  String? get balanceError => accounts.map((a) => a.balanceError).nonNulls.firstOrNull;

  int get sidechainCount => accounts.where((a) => !a.isBitcoin).length;

  AccountInfo? account(String key) => accounts.firstWhereOrNull((a) => a.key == key);

  late final ClientSettings _settings;
  final FundingWalletBalances _otherWallets = FundingWalletBalances();
  Map<String, Map<String, int>> _stored = {};
  final Map<String, _WithdrawalReader> _readers = {};

  /// The last history of each sidechain, by "network:walletId:chain key".
  final Map<String, SidechainHistory> _lastHistories = {};
  final Map<String, Listenable> _sessionSources = {};
  bool _scheduled = false;
  bool _disposed = false;
  String? _addressWallet;
  Set<String>? _ownAddresses;
  Set<String> _checkedAddresses = {};
  bool _readingAddresses = false;
  String? _addressError;
  Timer? _addressRetry;

  WalletReaderProvider get _walletReader => GetIt.I.get<WalletReaderProvider>();
  BalanceProvider get _balance => GetIt.I.get<BalanceProvider>();
  TransactionProvider get _transactions => GetIt.I.get<TransactionProvider>();
  SyncProvider get _sync => GetIt.I.get<SyncProvider>();
  BinaryProvider get _binaries => GetIt.I.get<BinaryProvider>();
  BitcoinConfProvider get _conf => GetIt.I.get<BitcoinConfProvider>();
  HostedChains? get _hosted => GetIt.I.isRegistered<HostedChains>() ? GetIt.I.get<HostedChains>() : null;

  List<Listenable> get _sources => [
    _walletReader,
    _balance,
    _transactions,
    _sync,
    _binaries,
    _conf,
    _otherWallets,
  ];

  void _onSessions() {
    final hosted = _hosted;
    final live = <String>{};
    for (final module in hostedModules) {
      final session = hosted?.session(module);
      if (session == null) {
        continue;
      }
      final key = module.chain.registryKey;
      live.add(key);
      if (_sessionSources.containsKey(key)) {
        continue;
      }
      final reader = _WithdrawalReader(session, _schedule);
      _readers[key] = reader;
      final sources = Listenable.merge([session.balance, session.transactions, session.withdrawals]);
      sources.addListener(_schedule);
      _sessionSources[key] = sources;
    }
    for (final key in _sessionSources.keys.toList()) {
      if (live.contains(key)) {
        continue;
      }
      _sessionSources.remove(key)!.removeListener(_schedule);
      _readers.remove(key)!.dispose();
    }
    _schedule();
  }

  void _schedule() {
    if (_scheduled || _disposed) {
      return;
    }
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!_disposed) {
        _rebuild();
      }
    });
  }

  String get _networkKey => _conf.network.name;

  Future<void> _loadStored() async {
    final setting = await _settings.getValue(AccountBalancesSetting());
    _stored = setting.value;
    _schedule();
  }

  void _rebuild() {
    final wallet = _walletReader.activeWallet;
    _otherWallets.follow(_walletReader.wallets.map((w) => w.id).where((id) => id != _walletReader.activeWalletId));
    final watchOnly = wallet?.isWatchOnly ?? false;
    final histories = <SidechainHistory>[];
    final stopped = <SidechainHistory>[];
    final unconfirmed = <SidechainHistory>[];
    final next = <AccountInfo>[
      AccountInfo(
        key: bitcoinAccountKey,
        name: bitcoinAccountName,
        balanceSats: btcToSatoshi(_balance.balance),
        loaded: _balance.initialized,
        balanceError: _balance.error,
      ),
    ];
    final errors = <String>[?_transactions.error];
    for (final module in hostedModules) {
      final chain = module.chain;
      final binary = _binaries.binaries.firstWhere((b) => b.type == chain.type, orElse: () => chain);
      final up = _binaries.isConnected(binary);
      final starting = !up && _binaries.isInitializing(binary);
      final session = _hosted?.session(module);
      final reader = _readers[chain.registryKey];
      final withdrawals = reader?.facts ?? const <WithdrawalFacts>[];
      final historyKey = '$_networkKey:${wallet?.id}:${chain.registryKey}';
      if (up && session != null && session.transactions.ofActiveWallet && (reader?.ofActiveWallet ?? false)) {
        _lastHistories[historyKey] = _history(module, session, [...reader!.unconfirmed, ...withdrawals], live: false);
      }
      if (watchOnly || (!up && !starting)) {
        if (_lastHistories[historyKey] case final last? when !watchOnly) {
          stopped.add(last);
        }
        continue;
      }
      if (reader?.error case final error?) {
        errors.add('${module.appName} withdrawals: $error');
      }
      if (session?.transactions.historyError case final error? when up) {
        errors.add('${module.appName}: $error');
      }
      final balance = _chainBalance(chain, session);
      next.add(
        AccountInfo(
          key: chain.registryKey,
          name: module.appName,
          slot: chain.slot,
          balanceSats: btcToSatoshi(balance.btc),
          loaded: balance.loaded,
          balanceError: balance.error,
        ),
      );
      if (session != null) {
        histories.add(
          _history(
            module,
            session,
            withdrawals,
            live: up && session.transactions.ofActiveWallet && session.transactions.rpc.listsTransactions,
          ),
        );
        unconfirmed.add(_history(module, session, reader?.unconfirmed ?? const [], live: false));
      }
    }

    for (final account in next) {
      if (account.balanceError case final error?) {
        errors.add('${account.name} balance: $error');
      }
    }
    _readOwnAddresses(wallet?.id, {
      for (final history in [...histories, ...stopped, ...unconfirmed])
        for (final w in history.withdrawals) w.mainAddress,
    });
    if (_addressError case final error?) {
      errors.add(error);
    }

    accounts = next;
    activity = mergeActivity(
      bitcoin: _transactions.walletTransactions,
      sidechains: histories,
      ownAddresses: _ownAddresses,
    );
    unconfirmedWithdrawals = mergeActivity(
      bitcoin: const [],
      sidechains: unconfirmed,
      ownAddresses: _ownAddresses,
    );
    stoppedActivity = {
      for (final history in stopped)
        history.slot: [
          for (final move in mergeActivity(
            bitcoin: _transactions.walletTransactions,
            sidechains: [history],
            ownAddresses: _ownAddresses,
          ))
            if (move.slot == history.slot) move,
        ],
    };
    stoppedTransactions = {for (final history in stopped) history.slot: history.transactions};
    activityLoaded = _transactions.historyRead;
    readError = errors.isEmpty ? null : errors.join('\n');
    _storeActive(wallet);
    walletTotals = _totals(wallet);
    final shown = {for (final account in accounts) account.key};
    stoppedBalances = {
      if (wallet != null && !watchOnly)
        for (final MapEntry(:key, :value) in (_stored['$_networkKey:${wallet.id}'] ?? const {}).entries)
          if (!shown.contains(key)) key: value,
    };
    notifyListeners();
  }

  /// The balance of [chain]. The window of one chain has no session of the others.
  ({double btc, bool loaded, String? error}) _chainBalance(Sidechain chain, SidechainSession? session) {
    if (session != null) {
      return (btc: session.balance.balance, loaded: session.balance.initialized, error: session.balance.error);
    }
    final rpc = _balance.connections.firstWhereOrNull((c) => c.binary.type == chain.type);
    return rpc == null
        ? (btc: 0, loaded: false, error: null)
        : (btc: _balance.balanceFor(rpc).$1, loaded: _balance.reportedFor(rpc), error: _balance.errorFor(rpc));
  }

  static SidechainHistory _history(
    SidechainModule module,
    SidechainSession session,
    List<WithdrawalFacts> withdrawals, {
    required bool live,
  }) => SidechainHistory(
    key: module.chain.registryKey,
    name: module.appName,
    slot: module.chain.slot,
    transactions: session.transactions.sidechainTransactions,
    withdrawals: withdrawals,
    live: live,
  );

  /// Reads the addresses of [walletId] again when a withdrawal pays to an address it did not check yet.
  void _readOwnAddresses(String? walletId, Set<String> wanted) {
    if (walletId != _addressWallet) {
      _addressWallet = walletId;
      _ownAddresses = null;
      _checkedAddresses = {};
      _addressError = null;
      _addressRetry?.cancel();
      _addressRetry = null;
    }
    if (walletId == null || _readingAddresses || (_addressRetry?.isActive ?? false)) {
      return;
    }
    final unknown = wanted.difference(_checkedAddresses);
    if (unknown.isEmpty) {
      return;
    }
    _readingAddresses = true;
    unawaited(_readAddresses(walletId, unknown));
  }

  Future<void> _readAddresses(String walletId, Set<String> unknown) async {
    try {
      final response = await GetIt.I<OrchestratorRPC>().wallet.listReceiveAddresses(walletId);
      if (walletId == _addressWallet) {
        _ownAddresses = {for (final a in response.addresses) a.address};
        _checkedAddresses = {..._checkedAddresses, ...unknown};
        _addressError = null;
      }
    } catch (e) {
      if (walletId == _addressWallet) {
        _addressError = 'Could not read the wallet addresses: $e';
        _addressRetry = Timer(_readInterval, _schedule);
      }
    } finally {
      _readingAddresses = false;
      _schedule();
    }
  }

  /// The balances to keep: [old] with each balance of [sidechains] that is known.
  static Map<String, int> storedBalances(Map<String, int> old, Iterable<AccountInfo> sidechains) => {
    ...old,
    for (final a in sidechains)
      if (a.balanceKnown) a.key: a.balanceSats,
  };

  void _storeActive(WalletData? wallet) {
    if (wallet == null || wallet.isWatchOnly) {
      return;
    }
    final sidechains = accounts.where((a) => !a.isBitcoin);
    final key = '$_networkKey:${wallet.id}';
    final record = storedBalances(_stored[key] ?? const {}, sidechains);
    if (const MapEquality<String, int>().equals(_stored[key], record)) {
      return;
    }
    _stored = {..._stored, key: record};
    unawaited(
      _settings.mergeValue(AccountBalancesSetting(), (current) => {...current, key: record}).catchError((Object e) {
        readError = 'Could not save the chain balances: $e';
        notifyListeners();
        return AccountBalancesSetting();
      }),
    );
  }

  Map<String, WalletTotal> _totals(WalletData? active) {
    final out = <String, WalletTotal>{};
    for (final wallet in _walletReader.wallets) {
      if (wallet.id == active?.id) {
        out[wallet.id] = WalletTotal(
          sidechains: sidechainCount,
          totalSats: balancesKnown ? totalSats : null,
          watchOnly: wallet.isWatchOnly,
        );
        continue;
      }
      final stored = wallet.isWatchOnly ? const <String, int>{} : _stored['$_networkKey:${wallet.id}'] ?? const {};
      final bitcoin = _otherWallets.satsFor(wallet.id);
      out[wallet.id] = WalletTotal(
        sidechains: stored.length,
        totalSats: bitcoin == null ? null : bitcoin + stored.values.fold(0, (sum, sats) => sum + sats),
        watchOnly: wallet.isWatchOnly,
      );
    }
    return out;
  }

  @override
  void dispose() {
    _disposed = true;
    if (_live) {
      for (final source in _sources) {
        source.removeListener(_schedule);
      }
      _hosted?.removeListener(_onSessions);
      for (final source in _sessionSources.values) {
        source.removeListener(_schedule);
      }
      for (final reader in _readers.values) {
        reader.dispose();
      }
      _addressRetry?.cancel();
      _otherWallets.dispose();
    }
    super.dispose();
  }
}

/// Reads the withdrawals of one sidechain wallet and the bundle each one is in.
class _WithdrawalReader {
  final SidechainSession session;
  final VoidCallback onChange;
  Timer? _timer;
  bool _reading = false;
  bool _disposed = false;

  /// The wallet of the last good read.
  String? _walletId;
  List<MyWithdrawal> _mine = const [];
  List<MyWithdrawal> _unconfirmed = const [];
  Set<String> _proposed = const {};
  String? _proposedM6id;
  String? error;

  _WithdrawalReader(this.session, this.onChange) {
    session.withdrawals.addListener(onChange);
    unawaited(read());
    _timer = Timer.periodic(_readInterval, (_) => unawaited(read()));
  }

  static String? get _activeWalletId => GetIt.I.get<WalletReaderProvider>().activeWalletId;

  /// True when the facts come from a good read of the active wallet.
  bool get ofActiveWallet => _walletId == _activeWalletId;

  /// The withdrawals that no sidechain block holds, from a good read of the active wallet.
  List<WithdrawalFacts> get unconfirmed => [
    if (ofActiveWallet)
      for (final w in _unconfirmed)
        WithdrawalFacts(
          outpoint: w.outpoint,
          mainAddress: w.mainAddress,
          valueSats: w.valueSats,
          mainFeeSats: w.mainFeeSats,
          confirmed: false,
        ),
  ];

  List<WithdrawalFacts> get facts {
    if (!ofActiveWallet) {
      return const [];
    }
    final history = session.withdrawals;
    return [
      for (final w in _mine)
        () {
          final bundle = withdrawalBundle(w, proposed: _proposed, proposedM6id: _proposedM6id);
          final record = bundle == null ? null : history.find(bundle);
          return WithdrawalFacts(
            outpoint: w.outpoint,
            mainAddress: w.mainAddress,
            valueSats: w.valueSats,
            mainFeeSats: w.mainFeeSats,
            bundleId: record == null ? bundle : txidOrder(record.m6id),
            bundleStatus: record?.status ?? (bundle == null ? null : BundleStatus.pending),
            bundleHeight: record?.height,
            paidHeight: record?.paidHeight,
            votes: record == null ? null : history.votesOf(record.m6id),
            voteThreshold: history.voteThreshold,
          );
        }(),
    ];
  }

  Future<void> read() async {
    if (_reading || _disposed) {
      return;
    }
    _reading = true;
    final rpc = session.rpc;
    final walletId = _activeWalletId;
    try {
      // This order leaves no gap: a block that comes between the two reads puts the withdrawal in the second one.
      final waiting = walletId == null ? const <MyWithdrawal>[] : await SentWithdrawals(rpc, walletId).waiting();
      final mine = await rpc.myWithdrawals();
      final proposed = bundleOutpoints(await rpc.callRAW('pending_withdrawal_bundle'));
      final explorer = GetIt.I.get<OrchestratorRPC>().explorer;
      final assembling = await explorer.getWithdrawals(rpc.chain.registryKey);
      _walletId = walletId;
      _mine = mine;
      _unconfirmed = withoutListed(waiting, mine);
      _proposed = proposed;
      _proposedM6id = assembling.bundle.present ? assembling.bundle.m6id : null;
      error = null;
    } catch (e) {
      error = e.toString();
    } finally {
      _reading = false;
    }
    if (!_disposed) {
      onChange();
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    session.withdrawals.removeListener(onChange);
  }
}
