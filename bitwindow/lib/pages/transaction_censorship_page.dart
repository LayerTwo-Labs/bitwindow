import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/providers/mempool_watch_provider.dart';
import 'package:bitwindow/widgets/modern_censorship.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

@RoutePage()
class TransactionCensorshipPage extends StatelessWidget {
  const TransactionCensorshipPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (!theme.isClassic) {
      return const ModernPushedPage(child: ModernCensorship());
    }
    return SailScaffold(
      backgroundColor: theme.colors.background,
      appBar: SailAppBar.build(context, title: SailText.primary20(censorshipTitle)),
      body: Padding(
        padding: const EdgeInsets.all(SailStyleValues.padding12),
        child: ViewModelBuilder<TransactionCensorshipViewModel>.reactive(
          viewModelBuilder: () => TransactionCensorshipViewModel(),
          builder: (context, model, child) {
            final provider = model.provider;
            if (SailStyleValues.phoneLayout(context)) {
              return SailCard(
                title: censorshipTitle,
                subtitle: censorshipSubtitle,
                error: provider.error,
                bottomPadding: false,
                child: model.isLight
                    ? SailText.secondary13(censorshipNeedsNode)
                    : SailColumn(
                        spacing: SailStyleValues.padding16,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Header(model: model),
                          if (provider.alarm) _AlarmBanner(count: provider.alarmCount),
                          if (provider.truncated) SailText.secondary13(truncatedText(provider)),
                          Expanded(child: _Table(model: model)),
                        ],
                      ),
              );
            }
            return _DesktopBody(model: model);
          },
        ),
      ),
    );
  }
}

const censorshipTitle = 'Transaction Censorship';
const censorshipNeedsNode = 'Transaction Censorship needs a full node.';
const censorshipSubtitle = 'Every transaction in the mempool and how long it has waited to be mined.';

const scoreFormula = 'Score = (fee rate − F*) / F* × blocks waited';
final scoreHelp =
    'F* is the mean fees of the last $referenceBlocks blocks spread over a full block, in ${activeTicker.feeRate}. '
    'A well-paying transaction that keeps waiting scores higher; above ${alarmScore.toInt()} counts as censored.';

String truncatedText(MempoolWatchProvider provider) =>
    'Showing the first $maxPendingRows of ${provider.total} candidates';

String alarmText(int count) =>
    'Censorship alarm: $count pending ${count == 1 ? 'transaction scores' : 'transactions score'} '
    'above ${alarmScore.toInt()}';

/// What the page shows, with the last read error.
class _Lead extends StatelessWidget {
  final String? error;

  const _Lead({required this.error});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailColumn(
      spacing: 2,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.primary20(censorshipTitle, bold: true),
        SailText.secondary13(censorshipSubtitle),
        if (error != null) SailText.primary12(error!, color: theme.colors.error),
      ],
    );
  }
}

class _DesktopBody extends StatelessWidget {
  final TransactionCensorshipViewModel model;

  const _DesktopBody({required this.model});

  @override
  Widget build(BuildContext context) {
    final provider = model.provider;
    final status = provider.status;
    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Lead(error: provider.error),
        if (model.isLight)
          Expanded(child: SailCard(child: SailText.secondary13(censorshipNeedsNode)))
        else ...[
          SailSkeletonizer(
            enabled: model.loading,
            description: 'Reading the watch status',
            child: SailStrip(
              lead: SailRow(
                spacing: SailStyleValues.padding12,
                children: [
                  SailStatusDot(tone: status.enabled ? SailStatusTone.success : SailStatusTone.neutral),
                  SailText.primary13(model.statusText),
                ],
              ),
              actions: [
                SailButton(
                  label: status.enabled ? 'Stop Watching' : 'Start Watching',
                  disabled: model.loading,
                  onPressed: model.toggle,
                ),
                SailRowMenuButton(
                  items: () => [
                    if (!model.loading)
                      SailMenuItem(
                        onSelected: () => unawaited(provider.reset()),
                        child: SailText.primary12('Reset Tracker'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (provider.alarm) _AlarmBanner(count: provider.alarmCount),
          Expanded(
            child: SailCard(
              bottomPadding: false,
              child: SailColumn(
                spacing: SailStyleValues.padding12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 280,
                        child: SailTextField(
                          controller: model.searchController,
                          hintText: 'Search txid',
                          onChanged: (_) => model.onSearchChanged(),
                        ),
                      ),
                      const Spacer(),
                      if (provider.truncated) SailText.secondary12(truncatedText(provider)),
                    ],
                  ),
                  Expanded(child: _Table(model: model)),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Header extends StatelessWidget {
  final TransactionCensorshipViewModel model;

  const _Header({required this.model});

  @override
  Widget build(BuildContext context) {
    final provider = model.provider;
    final status = provider.status;

    return SailSkeletonizer(
      enabled: model.loading,
      description: 'Reading the watch status',
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailRow(
            spacing: SailStyleValues.padding08,
            children: [
              SailButton(
                label: status.enabled ? 'Stop Watching' : 'Start Watching',
                variant: status.enabled ? ButtonVariant.outline : ButtonVariant.primary,
                small: true,
                disabled: model.loading,
                onPressed: model.toggle,
              ),
              SailButton(
                label: 'Reset Tracker',
                variant: ButtonVariant.outline,
                small: true,
                disabled: model.loading,
                onPressed: provider.reset,
              ),
            ],
          ),
          SailText.secondary13(model.statusText),
          SailTextField(
            controller: model.searchController,
            hintText: 'Search txid',
            onChanged: (_) => model.onSearchChanged(),
          ),
        ],
      ),
    );
  }
}

class _AlarmBanner extends StatelessWidget {
  final int count;

  const _AlarmBanner({required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final textColor = theme.colors.destructiveButtonText;
    return Container(
      key: const Key('censorship-alarm'),
      padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding12, vertical: 10),
      decoration: BoxDecoration(color: theme.colors.destructiveButtonBackground, borderRadius: theme.chrome.radius),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(shape: BoxShape.circle, color: textColor),
          ),
          const SizedBox(width: SailStyleValues.padding08),
          Expanded(
            child: SailText.primary13(
              alarmText(count),
              color: textColor,
              bold: true,
            ),
          ),
        ],
      ),
    );
  }
}

const _columns = <MempoolWatchSort?>[
  null,
  MempoolWatchSort.feeRate,
  MempoolWatchSort.fee,
  MempoolWatchSort.vsize,
  MempoolWatchSort.firstSeen,
  MempoolWatchSort.blocksWaited,
  MempoolWatchSort.blocksEligible,
  MempoolWatchSort.score,
  MempoolWatchSort.timeWaited,
];

const _columnNames = [
  'TXID',
  'Fee Rate',
  'Fee',
  'vSize',
  'First Seen',
  'Blocks Waited',
  'Blocks Eligible',
  'Score',
  'Time Waited',
];

/// The columns that sort the list, with their names.
final censorshipSorts = {
  for (final (i, column) in _columns.indexed) ?column: _columnNames[i],
};

// Fits the header with its sort arrow and info icon, which the table does not measure.
const _scoreColumnWidth = 110.0;

class _Table extends StatelessWidget {
  final TransactionCensorshipViewModel model;

  const _Table({required this.model});

  @override
  Widget build(BuildContext context) {
    final provider = model.provider;
    final formatter = GetIt.I<FormatterProvider>();
    final theme = SailTheme.of(context);
    final rows = provider.rows;

    return ListenableBuilder(
      listenable: formatter,
      builder: (context, child) => SailTable(
        getRowId: (index) => rows[index].txid,
        headerBuilder: (context) => [
          for (var i = 0; i < _columns.length; i++)
            SailTableHeaderCell(
              name: _columnNames[i],
              sortable: _columns[i] != null,
              onSort: _columns[i] == null ? null : () => model.onSort(i),
              filterWidget: _columns[i] == MempoolWatchSort.score
                  ? Padding(
                      padding: const EdgeInsets.only(left: SailStyleValues.padding04),
                      child: SailInfoIcon(
                        title: scoreFormula,
                        message: scoreHelp,
                      ),
                    )
                  : null,
            ),
        ],
        cellHeight: 36.0,
        minColumnWidths: {
          _columns.indexOf(MempoolWatchSort.score): MediaQuery.textScalerOf(
            context,
          ).clamp(maxScaleFactor: 2).scale(_scoreColumnWidth),
        },
        rowBackgroundColor: (index) => provider.alarmed(rows[index]) ? theme.colors.error.withValues(alpha: 0.1) : null,
        rowBuilder: (context, row, selected) {
          final tx = rows[row];
          final score = provider.score(tx);
          return [
            SailTableCell(value: '${tx.txid.substring(0, 10)}…', copyValue: tx.txid, monospace: true),
            SailTableCell(value: tx.feeRate.toStringAsFixed(1), monospace: true),
            SailTableCell(value: formatter.formatSats(tx.feeSats.toInt()), monospace: true),
            SailTableCell(value: tx.vsize.toString(), monospace: true),
            SailTableCell(value: formatTime(tx.firstSeen.toDateTime())),
            SailTableCell(value: provider.waited(tx).toString(), monospace: true),
            SailTableCell(value: provider.eligible(tx).toString(), monospace: true),
            SailTableCell(
              value: score?.toStringAsFixed(1) ?? '…',
              monospace: true,
              textColor: provider.alarmed(tx) ? theme.colors.error : null,
            ),
            SailTableCell(value: formatWait(tx), monospace: true),
          ];
        },
        rowCount: rows.length,
        emptyPlaceholder: emptyPlaceholder(provider),
        sortColumnIndex: _columns.indexOf(provider.sortBy),
        sortAscending: !provider.sortDescending,
        onSort: (columnIndex, _) => model.onSort(columnIndex),
        onDoubleTap: (rowId) => showLoadTransactionDialog(context, txid: rowId),
      ),
    );
  }
}

String emptyPlaceholder(MempoolWatchProvider provider) {
  if (!provider.initialized) {
    return 'Loading the mempool…';
  }
  if (!provider.status.enabled) {
    return 'Start watching to record the mempool';
  }
  return provider.txidSearch.isEmpty ? 'The mempool is empty' : 'No transaction matches';
}

String formatWait(MempoolTransaction tx) => compactDuration(waitedFor(tx, DateTime.now()));

class TransactionCensorshipViewModel extends BaseViewModel {
  final MempoolWatchProvider provider = GetIt.I.get<MempoolWatchProvider>();
  final TextEditingController searchController = TextEditingController();
  Timer? _searchDebounce;

  TransactionCensorshipViewModel() {
    provider.addListener(notifyListeners);
  }

  bool get isLight => GetIt.I.isRegistered<NodeModeProvider>() && GetIt.I<NodeModeProvider>().isLight;
  bool get loading => !provider.initialized;

  String get statusText {
    if (loading) {
      return 'Loading…';
    }
    final s = provider.status;
    if (!s.enabled) {
      return 'Not watching';
    }
    if (s.error.isNotEmpty) {
      return 'Error: ${s.error}';
    }
    if (!s.running) {
      return 'Starting…';
    }
    return 'Watching at Height ${s.tipHeight} · ${s.pendingCount} in the Mempool';
  }

  /// The error of the watcher.
  String? get watchError => provider.status.enabled && provider.status.error.isNotEmpty ? provider.status.error : null;

  /// The [statusText] with no count and no error text.
  String get shortStatus {
    final s = provider.status;
    if (loading || !s.enabled || (!s.running && watchError == null)) {
      return statusText;
    }
    return watchError != null ? 'Error' : 'Watching at Height ${formatWithThousandSpacers(s.tipHeight)}';
  }

  Future<void> toggle() async {
    if (loading) {
      return;
    }
    await provider.setEnabled(!provider.status.enabled);
  }

  void onSearchChanged() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (searchController.text.trim() != provider.txidSearch) {
        provider.setTxidSearch(searchController.text);
      }
    });
  }

  void onSort(int columnIndex) {
    final field = _columns[columnIndex];
    if (field != null) {
      sortBy(field);
    }
  }

  /// Sorts by [field], or turns the order when the list has that order.
  void sortBy(MempoolWatchSort field) {
    final descending = field == provider.sortBy ? !provider.sortDescending : true;
    provider.setSort(field, descending);
  }

  @override
  void dispose() {
    provider.removeListener(notifyListeners);
    _searchDebounce?.cancel();
    searchController.dispose();
    super.dispose();
  }
}
