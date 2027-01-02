import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/pages/mining/mining_page.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/settings_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/pages/wallet/create_timestamp_page.dart';
import 'package:bitwindow/pages/wallet/denability_page.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/chat_provider.dart';
import 'package:bitwindow/providers/mempool_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/soft_forks/soft_forks.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/last_block_age.dart';
import 'package:bitwindow/widgets/mempool_widget.dart';
import 'package:bitwindow/widgets/modern_activity.dart';
import 'package:bitwindow/widgets/modern_checks.dart';
import 'package:bitwindow/widgets/modern_drivechain.dart';
import 'package:bitwindow/widgets/modern_home_hero.dart';
import 'package:bitwindow/widgets/modern_move.dart';
import 'package:bitwindow/widgets/modern_news.dart';
import 'package:bitwindow/widgets/modern_receipt.dart';
import 'package:bitwindow/widgets/modern_wallet_panels.dart';
import 'package:bitwindow/widgets/nav_controls.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart' hide SidechainStatus;

/// The Home page of L1: the balance, the widgets of the user, and the last activity beside them.
class ModernHome extends StatelessWidget {
  static const _quote = 'quote_bar';

  const ModernHome({super.key});

  @override
  Widget build(BuildContext context) {
    final homepage = GetIt.I.get<HomepageProvider>();
    final wallet = GetIt.I.get<WalletReaderProvider>();
    return ViewModelBuilder<OverviewViewModel>.nonReactive(
      viewModelBuilder: () => OverviewViewModel(),
      builder: (context, model, _) => ListenableBuilder(
        listenable: Listenable.merge([homepage, wallet]),
        builder: (context, _) {
          final activity = ActivitySource.l1(model);
          return ModernColumns(
            editing: homepage.editing,
            side: homepage.editing || wallet.hasNoWallet
                ? null
                : ActivityCard(
                    source: activity,
                    onSeeAll: () async => openWalletSubtab('Overview'),
                  ),
            child: WalletPanelRequests(
              child: HomepageHidden(
                ids: homepage.editing ? const {} : const {_quote},
                child: HomepageView(
                  provider: homepage,
                  editButton: false,
                  header: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const ModernHomeHero(),
                      if (SailStyleValues.phoneLayout(context) && !homepage.editing) PendingCard(source: activity),
                    ],
                  ),
                  footer: HomeFooter(quote: homepage.widgets.any((widget) => widget.widgetId == _quote)),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The last card of Home, and the quote under it.
class HomeFooter extends StatelessWidget {
  final bool quote;

  const HomeFooter({super.key, required this.quote});

  @override
  Widget build(BuildContext context) {
    final homepage = GetIt.I.get<HomepageProvider>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModernCard(
          title: 'Other Actions',
          child: Column(
            children: [
              ModernRow(
                key: const ValueKey('home_edit'),
                icon: SailSVGAsset.iconPen,
                title: 'Edit Home Page',
                subtitle: 'Choose cards and order',
                onTap: homepage.ready ? () async => homepage.startEdit() : null,
              ),
              ModernRow(
                icon: SailSVGAsset.clipboardPaste,
                title: 'Write a Check',
                onTap: () => openWriteCheck(context),
              ),
              ModernRow(
                icon: SailSVGAsset.clock,
                title: 'Timestamp File(s)',
                onTap: () => openCreateTimestamp(context),
              ),
            ],
          ),
        ),
        if (quote) const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: BitwindowQuoteBar()),
      ],
    );
  }
}

/// A card of Getting started on Home.
enum GettingStartedCard { nickname, deposit, recovery }

/// The Getting started cards that the user closed.
class ClosedGettingStartedSetting extends SettingValue<List<String>> {
  ClosedGettingStartedSetting({super.newValue});

  @override
  String get key => 'getting_started_closed';

  @override
  List<String> defaultValue() => const [];

  @override
  List<String>? fromJson(String jsonString) => (jsonDecode(jsonString) as List).cast<String>();

  @override
  String toJson() => jsonEncode(value);

  @override
  SettingValue<List<String>> withValue([List<String>? value]) => ClosedGettingStartedSetting(newValue: value);
}

/// The L1 blocks from its block until BitNames or Thunder lets a deposit spend.
const int depositMaturity = 50;

/// The sats that a claim of a nickname costs.
const int nicknameClaimSats = 2000;

/// The BitNames address that the L1 deposit [move] pays, or null when it is no deposit to BitNames.
String? bitnamesDepositAddress(ActivityItem move) => move.kind == ActivityKind.deposit && move.slot == BitNames().slot
    ? parseDepositAddress(move.address ?? '')?.address
    : null;

/// The Getting started line of the nickname card, from the BitNames coins and the waiting deposits to the BitNames
/// addresses [own] of the wallet.
String nicknameCardDetail(int confirmedSats, Iterable<ActivityItem> activity, Set<String> own) {
  if (confirmedSats >= nicknameClaimSats) {
    return 'Your name on BitNames';
  }
  final blocks = [
    for (final move in activity)
      if (own.contains(bitnamesDepositAddress(move)) && !move.dropped && move.confirmations <= depositMaturity)
        depositMaturity - max(0, move.confirmations - 1),
  ];
  if (blocks.isEmpty) {
    return 'Deposit to BitNames first';
  }
  final first = blocks.reduce(min);
  return first == 1 ? 'Coins ready in 1 block' : 'Coins ready in $first blocks';
}

/// The first steps of a new wallet on Home. It shows until the user has a nickname or closes each card.
class GettingStarted extends StatefulWidget {
  const GettingStarted({super.key});

  @override
  State<GettingStarted> createState() => _GettingStartedState();
}

class _GettingStartedState extends State<GettingStarted> {
  final _settings = GetIt.I.get<ClientSettings>();
  final BitnamesRPC? _bitnames = GetIt.I.isRegistered<BitnamesRPC>() ? GetIt.I.get<BitnamesRPC>() : null;
  Set<String>? _closed;
  Set<String> _own = const {};

  /// The deposit addresses that a read of [_own] checked.
  final _asked = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_read());
    _bitnames?.addListener(_readOwn);
    _readOwn();
  }

  @override
  void dispose() {
    _bitnames?.removeListener(_readOwn);
    super.dispose();
  }

  void _readOwn() {
    final rpc = _bitnames;
    if (rpc == null || !rpc.connected) {
      return;
    }
    unawaited(
      rpc.getWalletAddresses().then((addresses) {
        if (mounted) {
          setState(() => _own = addresses.toSet());
        }
      }),
    );
  }

  Future<void> _read() async {
    final closed = (await _settings.getValue(ClosedGettingStartedSetting())).value.toSet();
    if (mounted) {
      setState(() => _closed = closed);
    }
  }

  Future<void> _close(GettingStartedCard card) async {
    final closed = {...?_closed, card.name};
    setState(() => _closed = closed);
    await _settings.setValue(ClosedGettingStartedSetting(newValue: closed.toList()));
  }

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I.get<AccountsProvider>();
    final chat = GetIt.I.isRegistered<ChatProvider>() ? GetIt.I.get<ChatProvider>() : null;
    final wallet = GetIt.I.get<WalletReaderProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, ?chat, wallet]),
      builder: (context, _) {
        final closed = _closed;
        if (closed == null || wallet.hasNoWallet || (chat?.myIdentities.isNotEmpty ?? false)) {
          return const SizedBox.shrink();
        }
        final unasked = accounts.activity.map(bitnamesDepositAddress).nonNulls.where((a) => !_own.contains(a));
        if (unasked.where(_asked.add).toList().isNotEmpty) {
          _readOwn();
        }
        final slots = {for (final account in accounts.accounts) account.slot};
        final names = accounts.accounts.firstWhereOrNull((a) => a.slot == BitNames().slot);
        final shown = [
          for (final card in GettingStartedCard.values)
            if (!closed.contains(card.name) &&
                switch (card) {
                  GettingStartedCard.nickname => names != null,
                  GettingStartedCard.deposit => slots.contains(Thunder().slot),
                  GettingStartedCard.recovery => true,
                })
              card,
        ];
        if (shown.isEmpty) {
          return const SizedBox.shrink();
        }
        final colors = SailTheme.of(context).colors;
        Widget grey(String text) => ModernText(text, size: 14, maxLines: 3, color: colors.textSecondary);
        Widget close(GettingStartedCard card) =>
            ModernFieldButton(icon: SailSVGAsset.x, tooltip: 'Close', onTap: () => _close(card));
        Widget cardOf(GettingStartedCard card) => switch (card) {
          GettingStartedCard.nickname => ModernStatCard(
            key: const ValueKey('getting_started_nickname'),
            title: 'Claim your nickname',
            icon: SailSVGAsset.atSign,
            detail: grey(nicknameCardDetail(names?.balanceSats ?? 0, accounts.activity, _own)),
            corner: close(card),
            onTap: () => GetIt.I.get<ChainRail>().show({'chain': BitNames().registryKey}),
          ),
          GettingStartedCard.deposit => ModernStatCard(
            key: const ValueKey('getting_started_deposit'),
            title: 'Deposit to Thunder',
            icon: SailSVGAsset.arrowRightLeft,
            detail: grey('Move coins to a sidechain'),
            corner: close(card),
            onTap: () => showMove(context, chain: moveChainOf(Thunder().slot, Thunder().name), deposit: true),
          ),
          GettingStartedCard.recovery => ModernStatCard(
            key: const ValueKey('getting_started_recovery'),
            title: 'Save recovery words',
            icon: SailSVGAsset.shield,
            detail: grey('Back up your seed phrase to never lose your coins.'),
            corner: close(card),
            onTap: () async => openWalletSubtab(WalletPage.startersSubtabLabel),
          ),
        };
        return Padding(
          padding: const EdgeInsets.only(top: modernGap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: modernGap,
            children: [
              const ModernSectionHead('Getting started'),
              ModernCardGrid(columns: 3, minCardWidth: 150, children: [for (final card in shown) cardOf(card)]),
            ],
          ),
        );
      },
    );
  }
}

/// The stories, the drivechain events and the state of the chain: the full Coin News widget of Home.
class HomeOverview extends StatelessWidget {
  const HomeOverview({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<BitcoinConfProvider>(),
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        const CoinNewsSection(),
        const SizedBox(height: 24),
        DrivechainActivitySection(
          onSeeAll: GetIt.I.get<BitcoinConfProvider>().drivechainFeaturesAvailable ? showDrivechain : null,
        ),
        const SizedBox(height: modernGap),
        const HomeStatCards(),
      ],
    ),
  );
}

/// Latest block, Mempool, Deniability and Soft forks.
class HomeStatCards extends StatelessWidget {
  const HomeStatCards({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = GetIt.I.get<SyncProvider>();
    final blockchain = GetIt.I.get<BlockchainProvider>();
    final mempool = GetIt.I.get<MempoolProvider>();
    final wallet = GetIt.I.get<TransactionProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([
        sync,
        blockchain,
        mempool,
        wallet,
        GetIt.I.get<BinaryProvider>(),
        GetIt.I.get<NodeModeProvider>(),
      ]),
      builder: (context, _) {
        final colors = SailTheme.of(context).colors;
        Widget grey(String text) => ModernText(text, size: 14, color: colors.textSecondary);
        final tip = blockchain.blocks.firstOrNull;
        final height = tip?.height ?? sync.mainchainSyncInfo?.progressCurrent.toInt();
        final transactions = mempool.stats?.txCount;
        final now = DateTime.now();
        final denied = [
          for (final utxo in wallet.utxos)
            if (denialStatus(utxo) == DenialStatus.ongoing) utxo.denialInfo.nextExecutionTime.toDateTime(),
        ]..sort();
        return ModernCardGrid(
          columns: 4,
          minCardWidth: 160,
          children: [
            ModernStatCard(
              title: 'Latest Block',
              icon: SailSVGAsset.layers,
              value: height == null ? '—' : formatWithThousandSpacers(height),
              detail: LastBlockAge(
                lastBlockAt: tip?.blockTime ?? sync.mainchainSyncInfo?.lastBlockAt,
                blockInfo: null,
                compact: false,
                format: niceTimeOffset,
                builder: (context, age) => grey(age),
              ),
              onTap: () => ModernColumns.show(
                context,
                id: 'blocks',
                (context, close) => LatestBlocksPanel(close: close),
              ),
            ),
            ModernStatCard(
              title: 'Mempool',
              icon: SailSVGAsset.clock,
              value: transactions == null ? '—' : formatWithThousandSpacers(transactions),
              detail: grey(
                mempool.statsError != null && transactions == null
                    ? 'Not read'
                    : 'transaction${transactions == 1 ? '' : 's'}',
              ),
              onTap: () => ModernColumns.show(
                context,
                id: 'mempool',
                (context, close) => MempoolPanel(close: close),
              ),
            ),
            ModernStatCard(
              title: 'Deniability',
              icon: SailSVGAsset.eyeOff,
              value: wallet.coinsRead ? '${denied.length} active' : '—',
              detail: grey(
                !wallet.coinsRead
                    ? 'Not read'
                    : denied.isEmpty
                    ? 'No coins'
                    : denied.first.isAfter(now)
                    ? 'Next in ${niceTimeOffset(denied.first.difference(now))}'
                    : 'Next hop now',
              ),
              onTap: () async => openWalletSubtab('Deniability'),
            ),
            ModernStatCard(
              title: 'Soft Forks',
              icon: SailSVGAsset.badgeCheck,
              value: enforcedForksText(),
              detail: grey(GetIt.I.get<NodeModeProvider>().isFull ? 'by your node' : remoteEnforcerDetail),
              onTap: () async {
                SettingsPage.setSection(SettingsPage.sectionIndex('Soft Forks'));
                await GetIt.I.get<AppRouter>().navigate(SettingsRoute());
              },
            ),
          ],
        );
      },
    );
  }
}

/// The latest blocks. A row opens its block.
class LatestBlocksPanel extends StatelessWidget {
  final Future<void> Function() close;

  const LatestBlocksPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<TransactionsViewModel>.reactive(
    viewModelBuilder: () => TransactionsViewModel(),
    builder: (context, model, _) => ModernPanel(
      title: 'Latest Blocks',
      close: close,
      footer: ModernButton(
        'Block Explorer',
        onPressed: () async {
          await close();
          openNetworkSubtab(MiningPage.blockExplorerSubtabLabel);
        },
      ),
      children: [
        if (model.blocksError case final error?) ModernCardError(error),
        if (model.recentBlocks.isEmpty && model.blocksError == null) const ModernEmpty('No blocks yet'),
        for (final block in model.recentBlocks)
          ModernRow(
            icon: SailSVGAsset.layers,
            title: formatWithThousandSpacers(block.height),
            subtitle: eventTime(block.blockTime.toDateTime()),
            trailing: ModernAmount(
              '${formatWithThousandSpacers(block.txCount)} tx${block.txCount == 1 ? '' : 's'}',
              block.hasPool() ? block.pool.name : shortHash(block.hash),
            ),
            onTap: () async => openBlockInExplorer(block.hash),
          ),
      ],
    ),
  );
}

/// The state of the mempool and the latest transactions. A row opens its transaction.
class MempoolPanel extends StatelessWidget {
  final Future<void> Function() close;

  const MempoolPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) {
    final mempool = GetIt.I.get<MempoolProvider>();
    return ViewModelBuilder<TransactionsViewModel>.reactive(
      viewModelBuilder: () => TransactionsViewModel(),
      builder: (context, model, _) => ListenableBuilder(
        listenable: Listenable.merge([
          mempool,
          model.blockchainProvider.recentChanged,
          GetIt.I.get<FormatterProvider>(),
        ]),
        builder: (context, _) {
          final stats = mempool.stats;
          return ModernPanel(
            title: 'Mempool',
            close: close,
            children: [
              if (mempool.statsError ?? mempool.estimatesError case final error?) ModernCardError(error),
              if (stats != null) ...[
                ModernValueRow('Transactions', formatWithThousandSpacers(stats.txCount)),
                ModernValueRow('Size', formatVsize(stats.totalVsize)),
                ModernValueRow('Fees', GetIt.I.get<FormatterProvider>().formatSats(stats.totalFees.round())),
                ModernValueRow('Median Fee', '${stats.medianFeeRate.toStringAsFixed(1)} ${activeTicker.feeRate}'),
                for (final estimate in stats.feeEstimates)
                  ModernValueRow(
                    'Next ${estimate.blocks} Blocks',
                    '${estimate.feeRate.toStringAsFixed(1)} ${activeTicker.feeRate}',
                  ),
              ],
              const ModernGroupTitle('Latest Transactions'),
              if (model.recentError case final error?) ModernCardError(error),
              if (model.recentTransactions.isEmpty && model.recentError == null)
                const ModernEmpty('No transactions yet'),
              for (final tx in model.recentTransactions)
                ModernRow(
                  icon: SailSVGAsset.arrowRightLeft,
                  accent: tx.confirmedInBlock == 0,
                  title: shortHash(tx.txid),
                  subtitle: eventTime(tx.time.toDateTime()),
                  trailing: ModernAmount(
                    feeText(tx),
                    tx.confirmedInBlock == 0 ? 'Waits' : 'Block ${formatWithThousandSpacers(tx.confirmedInBlock)}',
                  ),
                  onTap: () async => showRecentTransaction(context, tx),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The fee of [transaction] as a rate, or as an amount when its size is unknown.
String feeText(RecentTransaction transaction) {
  final sats = transaction.feeSats.toInt();
  if (transaction.virtualSize == 0) {
    return '$sats ${sats == 1 ? activeTicker.subunitSingular : activeTicker.subunit}';
  }
  final rate = sats / transaction.virtualSize;
  return '${rate.toStringAsFixed(rate < 10 ? 1 : 0)} ${activeTicker.feeRate}';
}
