import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/wallet_consolidate.dart';
import 'package:bitwindow/pages/wallet/wallet_utxos.dart';
import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

String _amount(int sats) => GetIt.I.get<FormatterProvider>().formatSats(sats);

/// The Consolidate page of the L1 wallet.
class ConsolidateView extends StatefulWidget {
  const ConsolidateView({super.key});

  @override
  State<ConsolidateView> createState() => _ConsolidateViewState();
}

class _ConsolidateViewState extends State<ConsolidateView> {
  /// The plan fills the right column until the user closes it.
  bool _planShown = true;

  Future<void> _openPlan(BuildContext context, ConsolidateViewModel model, {required bool beside}) async {
    if (beside) {
      final columns = context.findAncestorStateOfType<ModernColumnsState>();
      if (columns?.held ?? false) {
        return;
      }
      await columns?.close();
      if (mounted) {
        setState(() => _planShown = true);
      }
      return;
    }
    await ModernColumns.show(
      context,
      id: 'plan',
      ofWallet: true,
      (context, close) => ListenableBuilder(
        listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>()]),
        builder: (context, _) => PlanPanel(model: model, close: close),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ConsolidateViewModel>.reactive(
    viewModelBuilder: ConsolidateViewModel.new,
    builder: (context, model, _) => ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) {
        if (model.blockReason case final blocked?) {
          return ModernToolPage(
            title: 'Consolidate',
            children: (context) => [ModernCard(child: ModernNote(blocked))],
          );
        }
        final beside = MediaQuery.sizeOf(context).width >= modernTwoColumnWindow;
        final planBeside = beside && _planShown;
        return ModernToolPage(
          title: 'Consolidate',
          menuItems: (context) => [
            SailMenuItem(
              onSelected: () => model.hideFrozen = !model.hideFrozen,
              child: SailText.primary12('Hide Frozen (${model.frozenCount})', bold: model.hideFrozen),
            ),
            SailMenuItem(
              onSelected: () => model.select(ConsolidationSelection.all),
              child: SailText.primary12('Select All'),
            ),
            SailMenuItem(
              onSelected: () => model.select(ConsolidationSelection.none),
              child: SailText.primary12('Clear'),
            ),
          ],
          pills: [
            if (model.hideFrozen) ModernFilterPill('No Frozen', onClear: () => model.hideFrozen = false),
          ],
          side: planBeside ? PlanPanel(model: model, close: () async => setState(() => _planShown = false)) : null,
          children: (context) => [
            _LimitCard(model: model),
            if (!planBeside)
              _PlanCard(
                model: model,
                onTap: () => _openPlan(context, model, beside: beside),
              ),
            _coins(model),
            if (model.consolidation.runs.isNotEmpty) _RunsCard(model: model),
          ],
        );
      },
    ),
  );

  Widget _coins(ConsolidateViewModel model) {
    final coins = model.visibleCoins;
    final selected = model.selectedCoins.length;
    final all = selected > 0 && selected == model.coins.length - model.frozenCount;
    return ModernListSliver(
      title: 'Coins',
      trailing: model.coins.isEmpty
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 10,
              children: [
                ModernText(
                  '$selected of ${model.coins.length} selected',
                  size: 14,
                  color: context.sailTheme.colors.textSecondary,
                ),
                ModernLink(
                  all ? 'Clear' : 'Select All',
                  key: const ValueKey('coins_select'),
                  onTap: () async => model.select(all ? ConsolidationSelection.none : ConsolidationSelection.all),
                ),
              ],
            ),
      error: model.readError,
      loadingText: model.coinsLoading ? 'Waiting for enforcer to start and wallet to sync..' : null,
      emptyText: model.hideFrozen && model.coins.isNotEmpty ? 'No unfrozen coins' : 'This wallet holds no coins',
      itemCount: coins.length,
      itemBuilder: (context, i) => _CoinRow(coin: coins[i], model: model),
    );
  }
}

class _LimitCard extends StatelessWidget {
  final ConsolidateViewModel model;

  const _LimitCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final colors = context.sailTheme.colors;
    final below = model.coinsBelowLimit;
    final last = ConsolidateViewModel.limitSteps.length - 1;
    Widget grey(String text) => ModernText(text, size: 14, color: colors.textSecondary);
    return ModernCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernCardHead('Coin Size Limit', trailing: ModernText(_amount(model.limitSats))),
          const SizedBox(height: 4),
          grey('Select every coin below this value.'),
          const SizedBox(height: 12),
          SailSlider(
            showSteps: false,
            trackColor: colors.divider,
            value: model.limitIndex.toDouble(),
            min: 0,
            max: last.toDouble(),
            divisions: last,
            onChanged: (value) => model.setLimit(value.round()),
          ),
          const SizedBox(height: 12),
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: grey('${coinCountText(below.length)} ${below.length == 1 ? 'is' : 'are'} below the limit'),
              ),
              grey(_amount(below.fold(0, (sum, coin) => sum + coin.valueSats.toInt()))),
            ],
          ),
        ],
      ),
    );
  }
}

/// Opens the plan where the page has no right column for it.
class _PlanCard extends StatelessWidget {
  final ConsolidateViewModel model;
  final Future<void> Function() onTap;

  const _PlanCard({required this.model, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final plan = model.plan;
    return ModernCard(
      padding: const EdgeInsets.symmetric(horizontal: modernCardPadding, vertical: 10),
      child: ModernRow(
        key: const ValueKey('plan_open'),
        icon: SailSVGAsset.layers,
        title: 'Plan',
        subtitle: '${coinCountText(plan.coinCount)} · ${transactionCountText(plan.transactionCount)}',
        onTap: onTap,
      ),
    );
  }
}

class _CoinRow extends StatelessWidget {
  final UnspentOutput coin;
  final ConsolidateViewModel model;

  const _CoinRow({required this.coin, required this.model});

  Future<void> _menu(BuildContext context) => openRowMenu(context, [
    SailMenuItem(
      onSelected: () => copyValue(context, 'Output', coin.output),
      child: SailText.primary12('Copy Output'),
    ),
    SailMenuItem(
      onSelected: () => copyValue(context, 'Address', displayAddress(coin.address)),
      child: SailText.primary12('Copy Address'),
    ),
  ]);

  @override
  Widget build(BuildContext context) {
    final frozen = model.isFrozen(coin.output);
    final selected = model.isSelected(coin);
    final label = model.isLocked(coin.output)
        ? 'Locked'
        : frozen
        ? 'Frozen'
        : coinLabel(coin);
    return GestureDetector(
      onSecondaryTapUp: (_) => _menu(context),
      onLongPress: () => _menu(context),
      child: ModernChoiceRow(
        key: ValueKey('coin_${coin.output}'),
        icon: frozen ? SailSVGAsset.snowflake : SailSVGAsset.coins,
        title: _amount(coin.valueSats.toInt()),
        subtitle: [
          if (label.isNotEmpty) label,
          shortOutput(coin.output),
          if (coin.hasReceivedAt()) formatDay(coin.receivedAt.toDateTime().toLocal()),
        ].join(' · '),
        selected: selected,
        onTap: frozen ? null : () async => model.toggle(coin.output, !selected),
      ),
    );
  }
}

/// What the selected coins become, the cost, and the start.
class PlanPanel extends StatelessWidget {
  final ConsolidateViewModel model;
  final Future<void> Function() close;

  const PlanPanel({super.key, required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanelStack(home: _home);

  Widget _home(BuildContext context) {
    final plan = model.plan;
    final running = model.consolidation.running;
    return ModernPanel(
      key: const ValueKey('plan_panel'),
      title: 'Plan',
      close: close,
      menuItems: () => [
        SailMenuItem(
          onSelected: () async =>
              ModernPanelStack.of(context).push((context) => _AboutPanel(notes: model.aboutNotes(plan), close: close)),
          child: SailText.primary12('About This Plan'),
        ),
      ],
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.failure case final error?) ModernFormError(error),
          ModernButton(
            plan.coinCount == 1 ? 'Consolidate 1 Coin' : 'Consolidate ${plan.coinCount} Coins',
            loading: running,
            onPressed: model.canStart(plan) ? model.start : null,
          ),
        ],
      ),
      children: [
        ModernBigValue(_amount(plan.totalOutputSats), detail: 'You Get'),
        ModernSumRow('Coins', '${plan.coinCount}'),
        ModernSumRow('Transactions', '${plan.transactionCount}'),
        ModernSumRow('Largest Transaction', '${plan.largestVbytes} vB'),
        Builder(
          builder: (context) => ModernSumRow(
            'Fee Rate',
            key: const ValueKey('plan_fee_rate'),
            '${model.feeRate} ${activeTicker.feeRate}',
            onTap: () => openRowMenu(context, [
              for (final rate in ConsolidateViewModel.feeRates)
                SailMenuItem(
                  onSelected: () => model.feeRate = rate,
                  child: SailText.primary12('$rate ${activeTicker.feeRate}', bold: rate == model.feeRate),
                ),
            ]),
          ),
        ),
        ModernSumRow('Total Fee', _amount(plan.totalFeeSats)),
        const ModernNote('BitWindow freezes each coin until its transaction confirms.'),
        if (model.waitReason case final reason?) ModernNote(reason),
        for (final note in consolidationSkipNotes(plan)) ModernNote(note),
      ],
    );
  }
}

class _AboutPanel extends StatelessWidget {
  final List<String> notes;
  final Future<void> Function() close;

  const _AboutPanel({required this.notes, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'About This Plan',
    close: close,
    children: [
      ModernFields(children: [for (final note in notes) ModernText(note, maxLines: 12)]),
    ],
  );
}

class _RunsCard extends StatelessWidget {
  final ConsolidateViewModel model;

  const _RunsCard({required this.model});

  Future<void> _clear(BuildContext context) async {
    final columns = context.findAncestorStateOfType<ModernColumnsState>();
    final panels = {for (final run in model.consolidation.runs) _runPanelId(run)};
    await model.consolidation.clear();
    await columns?.closePanel(panels);
  }

  @override
  Widget build(BuildContext context) {
    final consolidation = model.consolidation;
    return ModernCard(
      title: 'Consolidation Runs',
      trailing: consolidation.running
          ? ModernLink('Stop', onTap: () async => consolidation.requestStop())
          : model.canClear
          ? ModernLink('Clear', key: const ValueKey('runs_clear'), onTap: () => _clear(context))
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernText(model.progressText, size: 14, maxLines: 2, color: context.sailTheme.colors.textSecondary),
          const SizedBox(height: 4),
          for (final run in consolidation.runs) _RunRow(run: run, model: model),
        ],
      ),
    );
  }
}

String _runPanelId(ConsolidationRun run) => 'run_${run.index}';

String _runTitle(ConsolidationRun run, ConsolidateViewModel model) =>
    '${run.index + 1} of ${model.consolidation.runs.length}';

class _RunRow extends StatelessWidget {
  final ConsolidationRun run;
  final ConsolidateViewModel model;

  const _RunRow({required this.run, required this.model});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ModernRow(
        key: ValueKey('run_${run.index}'),
        icon: SailSVGAsset.layers,
        accent: switch (run.status) {
          ConsolidationRunStatus.queued || ConsolidationRunStatus.sending || ConsolidationRunStatus.pending => true,
          _ => false,
        },
        title: '${_runTitle(run, model)} · ${coinCountText(run.coinCount)}',
        subtitle: '${_amount(run.outputSats)} · ${model.statusLabel(run)}',
        onTap: () => ModernColumns.show(
          context,
          id: _runPanelId(run),
          ofWallet: true,
          (context, close) => ListenableBuilder(
            listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>()]),
            builder: (context, _) => _RunPanel(run: run, model: model, close: close),
          ),
        ),
      ),
      if (run.error case final error?)
        Padding(
          padding: const EdgeInsets.only(left: 56, bottom: 10),
          child: ModernText(
            plainError('Transaction ${run.index + 1}: $error'),
            size: 14,
            maxLines: 6,
            color: SailTheme.of(context).colors.error,
          ),
        ),
    ],
  );
}

/// One transaction of a consolidation, and what the user can do with it.
class _RunPanel extends StatelessWidget {
  final ConsolidationRun run;
  final ConsolidateViewModel model;
  final Future<void> Function() close;

  const _RunPanel({required this.run, required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final consolidation = model.consolidation;
    final txid = run.txid;
    return ModernPanel(
      key: const ValueKey('run_panel'),
      title: _runTitle(run, model),
      close: close,
      footer: consolidation.isDropped(run)
          ? ModernButton('Send Again', onPressed: () => consolidation.sendAgain(run))
          : null,
      children: [
        ModernBigValue(_amount(run.outputSats), detail: model.statusLabel(run)),
        ModernValueRow('Coins', '${run.coinCount}'),
        ModernValueRow('Size', '${run.vbytes} vB'),
        if (txid != null)
          ModernValueRow(
            'Transaction',
            shortId(txid),
            onTap: () => copyValue(context, 'Transaction ID', txid),
          ),
        if (run.error case final error? when SailStyleValues.phoneLayout(context)) ModernCardError(error),
        if (txid != null || run.canUnfreeze) const ModernGroupTitle('Other Actions'),
        if (txid != null)
          ModernRow(
            key: const ValueKey('run_show'),
            icon: SailSVGAsset.arrowRightLeft,
            title: 'Show Transaction',
            onTap: () => showTransactionDetails(context, txid),
          ),
        if (run.canUnfreeze)
          ModernRow(
            key: const ValueKey('run_unfreeze'),
            icon: SailSVGAsset.snowflake,
            title: 'Unfreeze',
            onTap: () => consolidation.unfreeze(run),
          ),
      ],
    );
  }
}
