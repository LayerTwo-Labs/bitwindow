import 'dart:async';
import 'dart:convert';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/account_bundles.dart';
import 'package:bitwindow/models/account_utxos.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

/// The state of the node behind an account.
enum AccountNode { synced, syncing, running, starting, stopped }

/// One chain of the active wallet: Bitcoin, or one sidechain.
class AccountInfo {
  final String key;
  final String name;

  /// Null for Bitcoin.
  final int? slot;
  final SailSVGAsset icon;
  final int balanceSats;
  final int pendingSats;

  /// The withdrawals of this account that the mainchain did not pay out yet.
  final int inBundleSats;
  final AccountNode node;
  final int? height;

  /// True once the balance was read.
  final bool loaded;

  /// Why the last balance read failed, or null.
  final String? balanceError;

  const AccountInfo({
    required this.key,
    required this.name,
    this.slot,
    required this.icon,
    this.balanceSats = 0,
    this.pendingSats = 0,
    this.inBundleSats = 0,
    required this.node,
    this.height,
    this.loaded = true,
    this.balanceError,
  });

  /// True when [balanceSats] comes from a read that worked.
  bool get balanceKnown => loaded && balanceError == null;

  bool get isBitcoin => slot == null;

  /// "Parent chain", or "Sidechain · slot 9".
  String get kindLabel => slot == null ? 'Parent chain' : 'Sidechain · slot $slot';

  String get nodeLabel => switch (node) {
    AccountNode.synced => 'Synced',
    AccountNode.syncing => 'Syncing',
    AccountNode.running => 'Running',
    AccountNode.starting => 'Starting',
    AccountNode.stopped => 'Stopped',
  };

  SailStatusTone get nodeTone => switch (node) {
    AccountNode.synced || AccountNode.running => SailStatusTone.success,
    AccountNode.syncing || AccountNode.starting => SailStatusTone.warning,
    AccountNode.stopped => SailStatusTone.neutral,
  };

  /// "Running · block 12 044", or the state alone when the height is unknown.
  String get nodeText => height == null ? nodeLabel : '$nodeLabel · block ${formatWithThousandSpacers(height!)}';
}

/// The icon of the account with [key].
SailSVGAsset accountIconByKey(String key) =>
    key == bitcoinAccountKey ? accountIcon(null) : accountIcon(hostedModuleByKey(key)?.chain);

/// The icon of the account of [chain].
SailSVGAsset accountIcon(Binary? chain) => switch (chain) {
  null => SailSVGAsset.bitcoin,
  Thunder() => SailSVGAsset.zap,
  BitNames() => SailSVGAsset.atSign,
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

class AccountsProvider extends ChangeNotifier {
  List<AccountInfo> accounts;
  List<ActivityItem> activity;

  /// The coins of every account, newest first.
  List<AccountUtxo> utxos;

  /// The withdrawal bundles of each running sidechain.
  List<ChainBundles> bundles;

  /// The sidechains that are downloaded but do not run.
  List<AccountInfo> stoppedAccounts;

  /// The total of each wallet, by wallet id.
  Map<String, WalletTotal> walletTotals;

  /// Why a read failed, or null.
  String? readError;

  /// True once the Bitcoin history was read.
  bool activityLoaded;

  final bool _live;

  AccountsProvider.fixed({
    required this.accounts,
    this.activity = const [],
    this.utxos = const [],
    this.bundles = const [],
    this.stoppedAccounts = const [],
    this.walletTotals = const {},
    this.readError,
    this.activityLoaded = true,
    Map<String, BMMProvider> bmm = const {},
  }) : _fixedBmm = bmm,
       _live = false;

  AccountsProvider()
    : accounts = const [],
      activity = const [],
      utxos = const [],
      bundles = const [],
      stoppedAccounts = const [],
      _fixedBmm = const {},
      walletTotals = const {},
      activityLoaded = false,
      _live = true {
    _settings = GetIt.I.get<ClientSettings>();
    for (final source in _sources) {
      source.addListener(_schedule);
    }
    _hosted?.addListener(_onSessions);
    _onSessions();
    unawaited(_loadStored());
    _otherWalletTimer = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(_loadOtherWallets()));
    unawaited(_loadOtherWallets());
  }

  /// The names of the sidechains that are downloaded but do not run.
  List<String> get stoppedChains => [for (final a in stoppedAccounts) a.name];

  final Map<String, BMMProvider> _fixedBmm;

  /// The auto-bidder of the sidechain account [key], or null while its node does not run.
  BMMProvider? bmm(String key) => _live ? session(key)?.bmm : _fixedBmm[key];

  int get totalSats => accounts.fold(0, (sum, a) => sum + a.balanceSats);
  int get pendingSats => accounts.fold(0, (sum, a) => sum + a.pendingSats);
  int get inBundleSats => accounts.fold(0, (sum, a) => sum + a.inBundleSats);

  /// True when every balance comes from a read that worked.
  bool get balancesKnown => accounts.isNotEmpty && accounts.every((a) => a.balanceKnown);

  /// The first failed balance read, or null.
  String? get balanceError => accounts.map((a) => a.balanceError).nonNulls.firstOrNull;

  int get sidechainCount => accounts.where((a) => !a.isBitcoin).length;

  AccountInfo? account(String key) => accounts.firstWhereOrNull((a) => a.key == key);

  /// The newest activity of [accountKey], or of all accounts when null.
  DateTime? lastActivity([String? accountKey]) {
    DateTime? newest;
    for (final item in activity) {
      final time = item.time;
      if (time == null || (accountKey != null && !item.touches(accountKey))) {
        continue;
      }
      if (newest == null || time.isAfter(newest)) {
        newest = time;
      }
    }
    return newest;
  }

  /// The session of the sidechain account [key], or null while its node does not run.
  SidechainSession? session(String key) {
    final module = hostedModuleByKey(key);
    if (module == null) {
      return null;
    }
    return _hosted?.session(module);
  }

  late final ClientSettings _settings;
  final FundingWalletBalances _otherWallets = FundingWalletBalances();
  Timer? _otherWalletTimer;
  Map<String, Map<String, int>> _stored = {};
  final Map<String, _WithdrawalReader> _readers = {};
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

  Future<void> _loadOtherWallets() async {
    final active = _walletReader.activeWalletId;
    await _otherWallets.load(_walletReader.wallets.map((w) => w.id).where((id) => id != active));
  }

  void _rebuild() {
    final wallet = _walletReader.activeWallet;
    final watchOnly = wallet?.isWatchOnly ?? false;
    final bitcoinInfo = _sync.mainchainSyncInfo ?? _sync.chainSourceSyncInfo;
    final histories = <SidechainHistory>[];
    final next = <AccountInfo>[
      AccountInfo(
        key: bitcoinAccountKey,
        name: bitcoinAccountName,
        icon: accountIcon(null),
        balanceSats: btcToSatoshi(_balance.balance),
        pendingSats: btcToSatoshi(_balance.pendingBalance),
        node: bitcoinInfo == null
            ? AccountNode.stopped
            : bitcoinInfo.isSynced
            ? AccountNode.synced
            : AccountNode.syncing,
        height: bitcoinInfo == null || bitcoinInfo.progressCurrent <= 0 ? null : bitcoinInfo.progressCurrent.toInt(),
        loaded: _balance.initialized,
        balanceError: _balance.error,
      ),
    ];
    final stopped = <AccountInfo>[];
    final errors = <String>[?_transactions.error];
    final coins = <SidechainCoins>[];
    final chainBundles = <ChainBundles>[];
    for (final module in hostedModules) {
      final chain = module.chain;
      final binary = _binaries.binaries.firstWhere((b) => b.type == chain.type, orElse: () => chain);
      final up = _binaries.isConnected(binary);
      final starting = !up && _binaries.isInitializing(binary);
      if (watchOnly || (!up && !starting)) {
        if (binary.isDownloaded && !watchOnly) {
          stopped.add(
            AccountInfo(
              key: chain.registryKey,
              name: module.appName,
              slot: chain.slot,
              icon: accountIcon(chain),
              node: AccountNode.stopped,
              loaded: false,
            ),
          );
        }
        continue;
      }
      final session = _hosted?.session(module);
      final reader = _readers[chain.registryKey];
      final withdrawals = reader?.facts ?? const <WithdrawalFacts>[];
      if (reader?.error case final error?) {
        errors.add('${module.appName} withdrawals: $error');
      }
      final height = _sync.sidechainSyncInfo(chain)?.progressCurrent.toInt();
      next.add(
        AccountInfo(
          key: chain.registryKey,
          name: module.appName,
          slot: chain.slot,
          icon: accountIcon(chain),
          balanceSats: session == null ? 0 : btcToSatoshi(session.balance.balance),
          pendingSats: session == null ? 0 : btcToSatoshi(session.balance.pendingBalance),
          inBundleSats: withdrawals.where((w) => !w.paidOut).fold(0, (sum, w) => sum + w.valueSats),
          node: up ? AccountNode.running : AccountNode.starting,
          height: height == null || height <= 0 ? null : height,
          loaded: session?.balance.initialized ?? false,
          balanceError: session?.balance.error,
        ),
      );
      if (session != null) {
        histories.add(
          SidechainHistory(
            key: chain.registryKey,
            name: module.appName,
            slot: chain.slot,
            transactions: session.transactions.sidechainTransactions,
            withdrawals: withdrawals,
            live: up && session.transactions.initialized && session.transactions.rpc.listsTransactions,
          ),
        );
        coins.add(
          SidechainCoins(
            key: chain.registryKey,
            utxos: session.transactions.utxos,
            transactions: session.transactions.sidechainTransactions,
          ),
        );
        final history = session.withdrawals;
        if (history.error case final error?) {
          errors.add('${module.appName} bundles: $error');
        }
        chainBundles.add(
          ChainBundles(
            key: chain.registryKey,
            name: module.appName,
            slot: chain.slot,
            icon: accountIcon(chain),
            bundles: history.bundles,
            votes: {
              for (final b in history.bundles) b.m6id: ?history.votesOf(b.m6id),
            },
            voteThreshold: history.voteThreshold,
            leading: history.leading?.m6id,
            next: reader?.next,
            contents: reader?.contents ?? const {},
            contentErrors: reader?.contentErrors ?? const {},
            mine: withdrawals,
          ),
        );
      }
    }

    for (final account in next) {
      if (account.balanceError case final error?) {
        errors.add('${account.name} balance: $error');
      }
    }
    _readOwnAddresses(wallet?.id, {
      for (final history in histories)
        for (final w in history.withdrawals) w.mainAddress,
    });
    if (_addressError case final error?) {
      errors.add(error);
    }

    accounts = next;
    stoppedAccounts = stopped;
    utxos = mergeUtxos(bitcoin: _transactions.utxos, sidechains: coins);
    bundles = chainBundles;
    activity = mergeActivity(
      bitcoin: _transactions.walletTransactions,
      sidechains: histories,
      ownAddresses: _ownAddresses,
    );
    activityLoaded = _transactions.historyRead;
    readError = errors.isEmpty ? null : errors.join('\n');
    _storeActive(wallet);
    walletTotals = _totals(wallet);
    notifyListeners();
  }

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

  void _storeActive(WalletData? wallet) {
    if (wallet == null || wallet.isWatchOnly) {
      return;
    }
    final sidechains = accounts.where((a) => !a.isBitcoin);
    if (sidechains.any((a) => !a.balanceKnown)) {
      return;
    }
    final key = '$_networkKey:${wallet.id}';
    final record = {...?_stored[key], for (final a in sidechains) a.key: a.balanceSats};
    if (const MapEquality<String, int>().equals(_stored[key], record)) {
      return;
    }
    _stored = {..._stored, key: record};
    unawaited(
      _settings.mergeValue(AccountBalancesSetting(), (current) => {...current, key: record}).catchError((Object e) {
        readError = 'Could not save the account balances: $e';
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

  /// Reads the withdrawals of every running sidechain again.
  Future<void> refresh() async {
    if (!_live) {
      return;
    }
    await Future.wait([for (final reader in _readers.values) reader.read()]);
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
      _otherWalletTimer?.cancel();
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

  List<MyWithdrawal> _mine = const [];
  Set<String> _proposed = const {};
  String? _proposedM6id;
  String? error;

  /// The bundle the node assembles, or null before the first read.
  pb.WithdrawalBundle? next;

  /// The withdrawals of each bundle the mainchain saw, by M6ID.
  final Map<String, pb.WithdrawalBundle> contents = {};

  /// Why the node could not tell the withdrawals of a bundle, by M6ID.
  final Map<String, String> contentErrors = {};

  _WithdrawalReader(this.session, this.onChange) {
    session.withdrawals.addListener(onChange);
    unawaited(read());
    _timer = Timer.periodic(_readInterval, (_) => unawaited(read()));
  }

  List<WithdrawalFacts> get facts {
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
    try {
      final mine = await rpc.myWithdrawals();
      final proposed = bundleOutpoints(await rpc.callRAW('pending_withdrawal_bundle'));
      final explorer = GetIt.I.get<OrchestratorRPC>().explorer;
      final assembling = await explorer.getWithdrawals(rpc.chain.registryKey);
      _mine = mine;
      _proposed = proposed;
      _proposedM6id = assembling.bundle.present ? assembling.bundle.m6id : null;
      next = assembling.bundle;
      error = null;
      for (final bundle in session.withdrawals.bundles) {
        final m6id = bundle.m6id;
        if (contents.containsKey(m6id) || _disposed) {
          continue;
        }
        try {
          contents[m6id] = (await explorer.getWithdrawals(rpc.chain.registryKey, m6id: m6id)).bundle;
          contentErrors.remove(m6id);
        } catch (e) {
          contentErrors[m6id] = e.toString();
        }
      }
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
