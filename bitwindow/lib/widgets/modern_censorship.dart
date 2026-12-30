import 'dart:async';

import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/pages/transaction_censorship_page.dart';
import 'package:bitwindow/providers/mempool_watch_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Transaction Censorship page: the transactions of the mempool, and how long each one waits.
class ModernCensorship extends StatelessWidget {
  const ModernCensorship({super.key});

  List<SailMenuEntity> _menu(BuildContext context, TransactionCensorshipViewModel model) => [
    ...sortMenuItems(
      censorshipSorts,
      selected: model.provider.sortBy,
      ascending: !model.provider.sortDescending,
      onSelected: model.sortBy,
    ),
    const SailMenuItemDivider(),
    SailMenuItem(
      onSelected: () => unawaited(_explainScore(context)),
      child: SailText.primary12('About the Score'),
    ),
    if (!model.loading)
      SailMenuItem(
        onSelected: () => unawaited(model.provider.reset()),
        child: SailText.primary12('Reset Tracker'),
      ),
  ];

  Future<void> _explainScore(BuildContext context) => ModernColumns.show(
    context,
    id: 'score',
    (context, close) => ModernPanel(
      title: 'Score',
      close: close,
      children: [
        const ModernText(scoreFormula, bold: true, maxLines: 3),
        const SizedBox(height: 8),
        ModernText(scoreHelp, maxLines: 20),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ViewModelBuilder<TransactionCensorshipViewModel>.reactive(
    viewModelBuilder: TransactionCensorshipViewModel.new,
    onViewModelReady: (model) => model.searchController.addListener(model.onSearchChanged),
    builder: (context, model, _) {
      final provider = model.provider;
      final rows = provider.rows;
      if (model.isLight) {
        return ModernToolPage(
          title: censorshipTitle,
          children: (context) => [const ModernCard(child: ModernEmpty(censorshipNeedsNode))],
        );
      }
      return ListenableBuilder(
        listenable: GetIt.I.get<FormatterProvider>(),
        builder: (context, _) => ModernToolPage(
          title: censorshipTitle,
          search: ModernSearch(model.searchController, 'Search txid'),
          menuItems: (context) => _menu(context, model),
          children: (context) => [
            ModernListSliver(
              title: model.shortStatus,
              trailing: ModernLink(
                '${provider.status.enabled ? 'Stop' : 'Start'}${SailStyleValues.phoneLayout(context) ? '' : ' Watching'}',
                key: const ValueKey('watch_toggle'),
                onTap: model.loading ? null : model.toggle,
              ),
              top: _Lead(provider: provider),
              error: provider.error ?? model.watchError,
              loadingText: model.loading ? emptyPlaceholder(provider) : null,
              emptyText: emptyPlaceholder(provider),
              itemCount: rows.length,
              itemBuilder: (context, i) => _TxRow(provider: provider, tx: rows[i]),
            ),
          ],
        ),
      );
    },
  );
}

/// What the list holds, then the alarm and the limit of the list.
class _Lead extends StatelessWidget {
  final MempoolWatchProvider provider;

  const _Lead({required this.provider});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final status = provider.status;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          ModernText(
            [
              censorshipSubtitle,
              if (status.enabled && status.running)
                '${formatWithThousandSpacers(status.pendingCount.toInt())} in the mempool.',
            ].join(' '),
            size: 14,
            maxLines: 4,
            color: colors.textSecondary,
          ),
          if (provider.truncated)
            ModernText(truncatedText(provider), size: 14, maxLines: 2, color: colors.textSecondary),
          if (provider.alarm)
            ModernText(
              key: const ValueKey('censorship_alarm'),
              alarmText(provider.alarmCount),
              size: 14,
              bold: true,
              maxLines: 3,
              color: colors.error,
            ),
        ],
      ),
    );
  }
}

String _score(MempoolWatchProvider provider, MempoolTransaction tx) => provider.score(tx)?.toStringAsFixed(1) ?? '…';

String _feeRate(MempoolTransaction tx) => '${tx.feeRate.toStringAsFixed(1)} sat/vB';

class _TxRow extends StatelessWidget {
  final MempoolWatchProvider provider;
  final MempoolTransaction tx;

  const _TxRow({required this.provider, required this.tx});

  @override
  Widget build(BuildContext context) {
    final alarmed = provider.alarmed(tx);
    final waited = provider.waited(tx);
    return ModernRow(
      key: ValueKey('tx_${tx.txid}'),
      icon: alarmed ? SailSVGAsset.triangleAlert : SailSVGAsset.clock,
      accent: alarmed,
      title: shortId(tx.txid),
      subtitle: '${_feeRate(tx)} · $waited block${waited == 1 ? '' : 's'} waited',
      trailing: ModernAmount(
        _score(provider, tx),
        'score',
        color: alarmed ? SailTheme.of(context).colors.error : null,
        chevron: true,
      ),
      onTap: () => ModernColumns.show(
        context,
        id: 'tx:${tx.txid}',
        (context, close) => ListenableBuilder(
          listenable: Listenable.merge([provider, GetIt.I.get<FormatterProvider>()]),
          builder: (context, _) => _TxPanel(
            provider: provider,
            tx: provider.rows.firstWhere((row) => row.txid == tx.txid, orElse: () => tx),
            close: close,
          ),
        ),
      ),
    );
  }
}

class _TxPanel extends StatelessWidget {
  final MempoolWatchProvider provider;
  final MempoolTransaction tx;
  final Future<void> Function() close;

  const _TxPanel({required this.provider, required this.tx, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    key: const ValueKey('tx_panel'),
    title: shortId(tx.txid),
    close: close,
    menuItems: () => [
      SailMenuItem(
        onSelected: () => unawaited(copyValue(context, 'Txid', tx.txid)),
        child: SailText.primary12('Copy Txid'),
      ),
    ],
    footer: ModernButton(
      'Show Transaction',
      secondary: true,
      onPressed: () => showLoadTransactionDialog(context, txid: tx.txid),
    ),
    children: [
      ModernBigValue(_score(provider, tx), detail: 'Score · above ${alarmScore.toInt()} counts as censored'),
      ModernValueRow('Fee Rate', _feeRate(tx)),
      ModernValueRow('Fee', GetIt.I.get<FormatterProvider>().formatSats(tx.feeSats.toInt())),
      ModernValueRow('Size', '${formatWithThousandSpacers(tx.vsize)} vB'),
      ModernValueRow('First Seen', formatTime(tx.firstSeen.toDateTime())),
      ModernValueRow('Blocks Waited', '${provider.waited(tx)}'),
      ModernValueRow('Blocks Eligible', '${provider.eligible(tx)}'),
      ModernValueRow('Time Waited', formatWait(tx)),
    ],
  );
}
