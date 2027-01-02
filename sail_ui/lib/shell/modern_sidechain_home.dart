import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

const String _positions = 'positions_summary';

/// The homepage widgets of [module] that its Modern Home page always shows, in its own form.
Set<String> modernChainCovers(SidechainModule module) => {...module.defaultHomepageWidgets, _positions};

/// True when the user can add a widget to the Home page of [module].
bool modernChainEditable(SidechainModule module) =>
    module.widgetCatalog.keys.any((id) => !modernChainCovers(module).contains(id));

/// Opens [request] in the explorer of [module]. [select] opens a shell tab by its index.
void openChainTransaction(SidechainModule module, ExplorerRequest request, void Function(int index) select) {
  explorerTransaction.value = request;
  select(ShellTabIndex.of(module).explorer);
}

/// The coins that a sidechain wallet moves to and from the parent chain.
class ChainMoves {
  final int depositSats;
  final int withdrawalSats;

  /// The outputs that [withdrawalSats] counts.
  final Set<String> outputs;

  const ChainMoves({this.depositSats = 0, this.withdrawalSats = 0, this.outputs = const {}});
}

/// The balance and the round actions of a sidechain.
class ChainHero extends StatelessWidget {
  final SidechainModule module;
  final ChainMoves moves;

  /// Opens a tab of the chain, by its index in [SidechainModule.tabs].
  final void Function(int chainTab) openTab;
  final Future<void> Function() onMove;
  final Widget? footer;

  /// The mean seconds between L1 blocks. Null uses the mainchain block time.
  final double? l1BlockSeconds;

  /// Opens a maturing deposit. Null opens its coin.
  final Future<void> Function(BuildContext context, SidechainUTXO deposit)? openDeposit;

  const ChainHero({
    super.key,
    required this.module,
    this.moves = const ChainMoves(),
    required this.openTab,
    required this.onMove,
    this.footer,
    this.l1BlockSeconds,
    this.openDeposit,
  });

  @override
  Widget build(BuildContext context) {
    final balance = GetIt.I.get<SidechainBalanceProvider>();
    final transactions = GetIt.I.get<SidechainTransactionsProvider>();
    final formatter = GetIt.I.get<FormatterProvider>();
    final chain = module.chain;
    return ListenableBuilder(
      listenable: Listenable.merge([balance, transactions, formatter]),
      builder: (context, _) {
        final deposits = moves.depositSats;
        final utxos = transactions.utxosOfActiveWallet ? transactions.utxos : const <SidechainUTXO>[];
        final locked = utxos.fold(0, (sum, u) => sum + u.lockedSats);
        final maturing = utxos.where(utxoMatures).fold(0, (sum, u) => sum + u.valueSats);
        final cards = maturingDeposits(utxos);
        final footer = this.footer;
        final unconfirmed = btcToSatoshi(balance.pendingBalance) - locked - maturing - deposits;
        final unlisted = utxos
            .where((u) => !moves.outputs.contains(u.outpoint))
            .fold(0, (sum, u) => sum + u.lockedSats);
        final leaving = moves.withdrawalSats + unlisted;
        return ModernHero(
          balance: balance.initialized && balance.error == null ? balance.balance : null,
          loading: !balance.initialized && balance.error == null,
          error: balance.error,
          loadingText: 'Waiting for ${chain.name}',
          notes: [
            if (unconfirmed > 0) '${formatter.formatSats(unconfirmed)} pending',
            if (maturing > 0 && cards.isEmpty) '${formatter.formatSats(maturing)} maturing',
            if (deposits > 0) '${formatter.formatSats(deposits)} on the way in',
            if (leaving > 0) '${formatter.formatSats(leaving)} on the way out',
          ],
          footer: cards.isEmpty
              ? footer
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: modernGap,
                  children: [
                    for (final card in cards)
                      MaturingDepositCard(
                        key: ValueKey('maturing:${card.utxo.outpoint}'),
                        amount: formatter.formatSats(card.utxo.valueSats),
                        blocks: card.blocks,
                        blockSeconds: l1BlockSeconds,
                        onOpen: () => switch (openDeposit) {
                          final open? => open(context, card.utxo),
                          null => openUtxo(context, card.utxo, utxoTitle(card.utxo, null)),
                        },
                      ),
                    ?footer,
                  ],
                ),
          actions: ModernActionRow(
            children: [
              ModernAction(
                icon: SailSVGAsset.arrowUp,
                label: 'Send',
                onTap: () => ModernColumns.show(
                  context,
                  id: 'send',
                  ofWallet: true,
                  (context, close) => ChainSendPanel(chain: chain, close: close),
                ),
              ),
              ModernAction(
                icon: SailSVGAsset.arrowDown,
                label: 'Receive',
                onTap: () => ModernColumns.show(
                  context,
                  id: 'receive',
                  ofWallet: true,
                  (context, close) => ChainReceivePanel(chain: chain, close: close),
                ),
              ),
              ModernAction(icon: SailSVGAsset.arrowRightLeft, label: 'Move', onTap: onMove),
              for (final action in module.homeActions)
                ModernAction(icon: action.icon, label: action.label, onTap: () async => openTab(action.chainTab)),
            ],
          ),
        );
      },
    );
  }
}

/// The cards that only [module] has on its Home page, each with the gap above it.
List<Widget> modernChainSections(
  BuildContext context,
  SidechainModule module, {
  required void Function(int chainTab) openTab,
}) {
  final positions = module.widgetCatalog[_positions];
  return [
    for (final section in [
      ...module.homeSections(context, openTab: openTab),
      if (positions != null) positions.builder(positions.sizes.first),
    ])
      Padding(
        padding: const EdgeInsets.only(top: modernGap),
        child: section,
      ),
  ];
}

/// The Modern Home page of a sidechain app: the balance and the round actions, the coins and the history.
class ModernSidechainHome extends StatelessWidget {
  final SidechainHomepageProvider provider;

  /// Opens a tab of the app, by its index in [shellTabRoutes].
  final void Function(int index) select;

  const ModernSidechainHome({super.key, required this.provider, required this.select});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: provider,
    builder: (context, _) {
      final module = provider.module;
      final index = ShellTabIndex.of(module);
      final transactions = GetIt.I.get<SidechainTransactionsProvider>();
      void openTab(int n) => select(index.chainTab(n));
      final coins = YourUtxosCard(transactions: transactions);
      final history = ChainHistoryCard(
        transactions: transactions,
        openTransaction: (request) async => openChainTransaction(module, request, select),
        note: module.historyNote,
      );
      final cards = [if (transactions.rpc.listsTransactions) history, coins];
      final oneColumn = MediaQuery.sizeOf(context).width < modernTwoColumnWindow;
      return ModernColumns(
        editing: provider.editing,
        side: provider.editing ? null : cards.first,
        child: HomepageHidden(
          ids: modernChainCovers(module),
          child: HomepageView(
            provider: provider,
            editButton: modernChainEditable(module),
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChainHero(
                  module: module,
                  openTab: openTab,
                  onMove: () async => select(index.parentChain),
                ),
                ...modernChainSections(context, module, openTab: openTab),
              ],
            ),
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: modernGap,
              children: oneColumn ? cards : cards.sublist(1),
            ),
          ),
        ),
      );
    },
  );
}
