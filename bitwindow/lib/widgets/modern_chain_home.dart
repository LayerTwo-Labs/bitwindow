import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/modern_activity.dart';
import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/widgets/modern_activity.dart';
import 'package:bitwindow/widgets/modern_drivechain.dart';
import 'package:bitwindow/widgets/modern_home_hero.dart';
import 'package:bitwindow/widgets/modern_move.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

/// The Home page of a sidechain: the balance, the round actions, the drivechain events and the coins of the chain,
/// and the last activity beside them.
class ModernChainHome extends StatelessWidget {
  final HostedChainViewModel model;
  final SidechainHomepageProvider provider;

  /// Shows a tab of the chain view, by its index in [embeddedTabRoutes].
  final void Function(int index) openTab;

  const ModernChainHome({super.key, required this.model, required this.provider, required this.openTab});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([provider, GetIt.I.get<WalletReaderProvider>()]),
    builder: (context, _) {
      final module = model.module;
      final slot = model.chain.slot;
      final index = ShellTabIndex.of(module);
      final transactions = GetIt.I.get<SidechainTransactionsProvider>();
      final activity = ActivitySource.chain(
        slot: slot,
        transactions: transactions,
        openTransaction: (request) async => openChainTransaction(module, request, openTab),
        note: module.historyNote,
      );
      return ModernColumns(
        editing: provider.editing,
        side: provider.editing
            ? null
            : ActivityCard(
                source: activity,
                onSeeAll: () async => openTab(embeddedTabRoutes(module).length - 2),
              ),
        child: HomepageHidden(
          ids: modernChainCovers(module),
          child: HomepageView(
            provider: provider,
            editButton: false,
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ModernChainHero(model: model, activity: activity, openTab: (n) => openTab(index.chainTab(n))),
                ...modernChainSections(context, module, openTab: (n) => openTab(index.chainTab(n))),
              ],
            ),
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                DrivechainActivitySection(
                  slot: slot,
                  onSeeAll: () => showDrivechain(slot: slot),
                ),
                const SizedBox(height: modernGap),
                YourUtxosCard(transactions: transactions),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Takes the place of a sidechain page while the active wallet has no seed for the chain.
class SeedlessCard extends StatelessWidget {
  final String note;

  const SeedlessCard(this.note, {super.key});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: modernColumnWidth),
      child: ModernCard(
        child: SizedBox(width: double.infinity, child: ModernEmpty(note)),
      ),
    ),
  );
}

/// The balance and the round actions of a sidechain, with the moves that BitWindow follows.
class ModernChainHero extends StatelessWidget {
  final HostedChainViewModel model;

  /// The history of the chain, where a maturing deposit opens its receipt.
  final ActivitySource activity;

  /// Opens a tab of the chain, by its index in [SidechainModule.tabs].
  final void Function(int chainTab) openTab;

  const ModernChainHero({super.key, required this.model, required this.activity, required this.openTab});

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I.get<AccountsProvider>();
    final blockchain = GetIt.I.get<BlockchainProvider>();
    final chain = model.chain;
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, blockchain]),
      builder: (context, _) {
        bool waits(ActivityItem move) => move.slot == chain.slot && move.pending && !move.dropped;
        final all = [...accounts.unconfirmedWithdrawals, ...accounts.activity];
        final moves = followReturns(all).where(waits);
        int waiting(ActivityKind kind) => moves
            .where((move) => move.kind == kind)
            .fold(0, (sum, move) => sum + move.amountSats + move.mainchainFeeSats);
        return ChainHero(
          module: model.module,
          moves: ChainMoves(
            depositSats: waiting(ActivityKind.deposit),
            withdrawalSats: waiting(ActivityKind.withdrawal),
            // A coin that a failed bundle gave back has a new outpoint, and the row of its first withdrawal counts it.
            outputs: {for (final move in all.where(waits)) ?move.withdrawal?.outpoint},
          ),
          openTab: openTab,
          onMove: () => showMove(context, chain: moveChainOf(chain.slot, chain.name)),
          footer: const AllChainsCard(),
          l1BlockSeconds: averageBlockSeconds(
            blockchain.blocks.map((b) => (height: b.height, time: b.blockTime.seconds.toInt())),
          ),
          openDeposit: (context, deposit) => switch (depositEntry(activity.read(), deposit)) {
            final entry? => activity.open(context, entry),
            null => openUtxo(context, deposit, utxoTitle(deposit, null)),
          },
        );
      },
    );
  }
}

/// The history row of the L1 deposit that made [deposit].
ActivityEntry? depositEntry(List<ActivityEntry> entries, SidechainUTXO deposit) {
  final txid = deposit.outpoint.split(':').first;
  return entries.firstWhereOrNull((e) => e.move?.kind == ActivityKind.deposit && e.move?.txid == txid);
}
