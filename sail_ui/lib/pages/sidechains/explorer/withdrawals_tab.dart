import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/widgets/modern/modern_withdrawals.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

const bundleSearchHint = 'Enter a withdrawal bundle hash and press enter';

/// Shows the bundle that [hash] names, or the bundle of the chain for an empty text.
void showBundle(WithdrawalsModel model, String hash) =>
    hash.trim().isEmpty ? model.showCurrent() : model.select(hash.trim());

String shownBundleTitle(WithdrawalsModel model) => model.shownId == null
    ? 'No Bundle'
    : model.selected == null
    ? 'Current Bundle'
    : 'Selected Bundle';

/// The mainchain status of the bundle that the explorer shows.
String shownBundleStatus(WithdrawalsModel model) {
  final id = model.shownId;
  return id == null ? '—' : _statusText(id, model.shownRecord, model.history);
}

/// Why the explorer shows no withdrawals of a bundle.
String noBundledText(WithdrawalsModel model) {
  final id = model.shownId;
  if (id == null) {
    final history = model.history;
    return history.own == null || history.unjudged
        ? history.nodeError ?? 'Reading the bundle from the node'
        : 'None yet. Waiting for withdrawals.';
  }
  return model.contentsOf(id) == null && model.contentsErrorOf(id) == null
      ? 'Reading the withdrawals'
      : 'No withdrawals in the bundle';
}

const candidateNote = 'Sorted by mainchain fee. Each withdrawal uses $withdrawalOutputWeight mainchain wBytes.';

/// The withdrawals that wait for the next bundle.
List<pb.Withdrawal> candidateWithdrawals(WithdrawalsModel model, {required bool mineOnly}) {
  final next = model.next?.bundle;
  if (next == null || !next.present) {
    return const [];
  }
  if (!mineOnly) {
    return next.withdrawals;
  }
  final left = <String, int>{};
  for (final key in model.mine) {
    left[key] = (left[key] ?? 0) + 1;
  }
  final out = <pb.Withdrawal>[];
  for (final row in next.withdrawals) {
    final key = withdrawalKey(row.mainAddress, row.valueSats.toInt(), row.mainFeeSats.toInt());
    final count = left[key] ?? 0;
    if (count > 0) {
      left[key] = count - 1;
      out.add(row);
    }
  }
  return out;
}

/// Why the next bundle shows no withdrawals.
String noCandidatesText(WithdrawalsModel model, {required bool mineOnly}) =>
    model.next == null && model.nextError == null
    ? 'Reading the next bundle'
    : mineOnly && (model.next?.bundle.present ?? false)
    ? 'None of your withdrawals is in the next bundle'
    : 'Waiting for withdrawals.';

/// Bundles that nobody must ACK, with the reason.
typedef BundleWarning = ({String key, String title, String text, List<String> ids});

/// The warnings on the bundles the mainchain votes on: those the chain did not build, then those it gave up.
List<BundleWarning> bundleWarnings(WithdrawalHistoryProvider history) {
  final attacks = history.attacks;
  final abandoned = history.abandoned;
  return [
    if (attacks.isNotEmpty)
      (key: 'bundle_attack_card', title: attackTitle(attacks.length), text: attackWarning, ids: attacks),
    if (abandoned.isNotEmpty)
      (key: 'bundle_abandoned_card', title: abandonedTitle(abandoned.length), text: abandonedWarning, ids: abandoned),
  ];
}

String abandonedTitle(int count) => count == 1
    ? 'Dropped: A Withdrawal Bundle This Chain Gave Up'
    : 'Dropped: $count Withdrawal Bundles This Chain Gave Up';

String attackTitle(int count) => count == 1
    ? 'Attack: A Withdrawal Bundle This Chain Did Not Build'
    : 'Attack: $count Withdrawal Bundles This Chain Did Not Build';

/// WithdrawalsTab is the Withdrawal Explorer of the Qt sidechain wallet: Bundle Explorer shows one
/// bundle the mainchain knows, and Next Bundle shows the withdrawals the chain collects.
class WithdrawalsTab extends StatefulWidget {
  /// True makes the table fill the height it gets.
  final bool fill;

  /// True shows the Bundle Explorer and Next Bundle tabs above the page. The shell shows them in the sub-tab row.
  final bool views;

  const WithdrawalsTab({super.key, this.fill = true, this.views = true});

  @override
  State<WithdrawalsTab> createState() => _WithdrawalsTabState();
}

class _WithdrawalsTabState extends State<WithdrawalsTab> {
  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<WithdrawalsModel>.reactive(
      viewModelBuilder: () => WithdrawalsModel(),
      builder: (context, model, child) => ValueListenableBuilder<int>(
        valueListenable: withdrawalExplorerView,
        builder: (context, view, _) {
          if (!context.sailTheme.isClassic) {
            return ModernWithdrawals(model: model, view: view, views: widget.views);
          }
          final phone = SailStyleValues.phoneLayout(context);
          final nextFills = widget.fill && !phone;
          final body = view == 0
              ? _BundleExplorer(model: model, fill: false)
              : _NextBundle(model: model, fill: nextFills);
          final page = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.views) ...[
                const Align(alignment: Alignment.centerLeft, child: WithdrawalViewSegments()),
                const SizedBox(height: SailStyleValues.padding12),
              ],
              if (view == 1 && nextFills) Expanded(child: body) else body,
            ],
          );
          return widget.fill && (view == 0 || !nextFills) ? SingleChildScrollView(child: page) : page;
        },
      ),
    );
  }
}

/// The view Withdrawal Explorer shows: 0 for Bundle Explorer, 1 for Next Bundle.
final withdrawalExplorerView = ValueNotifier<int>(0);

/// The Bundle Explorer and Next Bundle tabs of Withdrawal Explorer.
class WithdrawalViewSegments extends StatelessWidget {
  const WithdrawalViewSegments({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: withdrawalExplorerView,
      builder: (context, view, _) => SailSegments(
        labels: labels,
        activeIndex: view,
        onSelect: (index) => withdrawalExplorerView.value = index,
      ),
    );
  }

  static const labels = ['Bundle Explorer', 'Next Bundle'];
}

/// The Bundle Explorer and Next Bundle views as folder tabs around [child].
class WithdrawalViewTabs extends StatelessWidget {
  final Widget child;

  const WithdrawalViewTabs({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: withdrawalExplorerView,
      builder: (context, view, _) => SailFolderTabs(
        labels: WithdrawalViewSegments.labels,
        activeIndex: view,
        onSelect: (index) => withdrawalExplorerView.value = index,
        child: child,
      ),
    );
  }
}

class _BundleExplorer extends StatefulWidget {
  final WithdrawalsModel model;
  final bool fill;

  const _BundleExplorer({required this.model, required this.fill});

  @override
  State<_BundleExplorer> createState() => _BundleExplorerState();
}

class _BundleExplorerState extends State<_BundleExplorer> {
  final TextEditingController _hash = TextEditingController();

  @override
  void dispose() {
    _hash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final history = model.history;
    final id = model.shownId;
    final contents = id == null ? null : model.contentsOf(id);
    final contentsError = id == null ? null : model.contentsErrorOf(id);
    final table = _WithdrawalTable(
      title: 'Withdrawals Bundled',
      error: contentsError,
      rows: contents?.withdrawals ?? const [],
      emptyPlaceholder: noBundledText(model),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (history.hasWarning) ...[
          BundleAttackCard(history: history, onSelect: model.select),
          const SizedBox(height: SailStyleValues.padding12),
        ],
        _BundleFigures(
          title: shownBundleTitle(model),
          m6id: id,
          record: model.shownRecord,
          contents: contents,
          status: shownBundleStatus(model),
        ),
        const SizedBox(height: SailStyleValues.padding12),
        Row(
          children: [
            Expanded(
              child: SailTextField(
                controller: _hash,
                hintText: bundleSearchHint,
                onSubmitted: (value) => showBundle(model, value),
              ),
            ),
            const SizedBox(width: SailStyleValues.padding08),
            SailButton(
              label: 'Bundle History',
              variant: ButtonVariant.secondary,
              skipLoading: true,
              onPressed: () async {
                await showThemedDialog<void>(
                  context: context,
                  builder: (_) =>
                      BundleHistoryDialog(read: model.readOwnHistory, history: history, onShow: model.select),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: SailStyleValues.padding12),
        SizedBox(height: 400, child: table),
      ],
    );
  }
}

/// Reads the bundles that the chain built, again and again. [unlisted] is true for a node that cannot list them.
class BundleHistoryModel extends ChangeNotifier {
  static const _interval = Duration(seconds: 5);

  final Future<List<OwnBundleRecord>> Function() _source;
  late final Timer _timer;
  bool _disposed = false;

  List<OwnBundleRecord>? bundles;
  String? error;
  bool unlisted = false;

  bool get loading => bundles == null && error == null;

  BundleHistoryModel(this._source) {
    unawaited(_read());
    _timer = Timer.periodic(_interval, (_) => _read());
  }

  Future<void> _read() async {
    try {
      bundles = await _source();
      error = null;
      unlisted = false;
    } catch (e) {
      unlisted = nodeLacksMethod(e);
      error = unlisted ? null : extractConnectException(e);
    }
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer.cancel();
    super.dispose();
  }
}

const mainchainBundlesNote = 'This node cannot list its own bundles. These are the bundles the mainchain saw.';

/// One bundle the mainchain saw, as a history row shows it. [warning] is true for a bundle that nobody must ACK.
typedef MainchainBundleRow = ({String m6id, int height, String amount, String status, bool warning});

/// The bundles the mainchain saw, newest first.
List<MainchainBundleRow> mainchainBundleRows(BuildContext context, WithdrawalHistoryProvider history) => [
  for (final record in history.bundles.reversed)
    (
      m6id: otherOrder(record.m6id),
      height: record.height,
      amount: _readPayout(record).total(context),
      status: _statusText(otherOrder(record.m6id), record, history),
      warning: history.isAttack(record.m6id) || history.isAbandoned(record.m6id),
    ),
];

/// Why the list of the bundles the mainchain saw is empty.
String noMainchainBundlesText(WithdrawalHistoryProvider history) =>
    history.error ?? (history.loaded ? 'No withdrawal bundles yet' : 'Reading the bundle history');

/// The withdrawal bundles the chain built, as the Qt Sidechain Withdrawal History window lists them. A node that
/// cannot list them shows the bundles the mainchain saw.
class BundleHistoryDialog extends StatefulWidget {
  /// Reads the bundles from the chain's own node.
  final Future<List<OwnBundleRecord>> Function() read;

  /// The bundles the mainchain saw.
  final WithdrawalHistoryProvider history;

  /// Shows one bundle in Bundle Explorer.
  final void Function(String m6id) onShow;

  const BundleHistoryDialog({super.key, required this.read, required this.history, required this.onShow});

  @override
  State<BundleHistoryDialog> createState() => _BundleHistoryDialogState();
}

class _BundleHistoryDialogState extends State<BundleHistoryDialog> {
  late final BundleHistoryModel _history = BundleHistoryModel(widget.read)..addListener(() => setState(() {}));

  @override
  void dispose() {
    _history.dispose();
    super.dispose();
  }

  void _show(String id) {
    widget.onShow(id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => SailDialog(
    title: 'Sidechain Withdrawal History',
    subtitle: _history.unlisted ? mainchainBundlesNote : 'Double click to show on Withdrawal Bundle explorer',
    error: _history.error,
    withCloseButton: true,
    maxWidth: 1100,
    maxHeight: 600,
    child: SizedBox(
      height: 420,
      child: _history.unlisted
          ? ListenableBuilder(listenable: widget.history, builder: (context, _) => _mainchainTable(context))
          : _ownTable(context),
    ),
  );

  Widget _ownTable(BuildContext context) {
    final rows = _history.bundles ?? const <OwnBundleRecord>[];
    return SailTable(
      key: const ValueKey('bundle_history'),
      getRowId: (index) => rows[index].m6id,
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: 'Sidechain Block #', alignment: Alignment.centerRight),
        SailTableHeaderCell(name: 'Hash'),
        SailTableHeaderCell(name: 'Amount', alignment: Alignment.centerRight),
        SailTableHeaderCell(name: 'Status'),
      ],
      rowBuilder: (context, index, selected) {
        final row = rows[index];
        return [
          SailTableCell(value: '${row.heightCreated}', alignment: Alignment.centerRight),
          SailTableCell(value: row.m6id, monospace: true),
          SailTableCell(value: explorerAmount(context, row.totalSats), alignment: Alignment.centerRight),
          SailTableCell(value: ownBundleStatusLabel(row.status)),
        ];
      },
      rowCount: rows.length,
      onDoubleTap: _show,
      emptyPlaceholder: _history.loading ? 'Reading the bundles' : 'No withdrawal bundles yet',
    );
  }

  Widget _mainchainTable(BuildContext context) {
    final red = SailTheme.of(context).colors.error;
    final rows = mainchainBundleRows(context, widget.history);
    return SailTable(
      key: const ValueKey('mainchain_bundle_history'),
      getRowId: (index) => rows[index].m6id,
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: 'Mainchain Block #', alignment: Alignment.centerRight),
        SailTableHeaderCell(name: 'Hash'),
        SailTableHeaderCell(name: 'Amount', alignment: Alignment.centerRight),
        SailTableHeaderCell(name: 'Status'),
      ],
      rowBuilder: (context, index, selected) {
        final row = rows[index];
        final color = row.warning ? red : null;
        return [
          SailTableCell(value: '${row.height}', alignment: Alignment.centerRight, textColor: color),
          SailTableCell(value: row.m6id, monospace: true, textColor: color),
          SailTableCell(value: row.amount, alignment: Alignment.centerRight, textColor: color),
          SailTableCell(value: row.status, textColor: color),
        ];
      },
      rowCount: rows.length,
      onDoubleTap: _show,
      emptyPlaceholder: noMainchainBundlesText(widget.history),
    );
  }
}

/// The bundles the mainchain votes on that this chain did not build, and those it gave up, in bright red.
class BundleAttackCard extends StatelessWidget {
  final WithdrawalHistoryProvider history;

  /// Shows one bundle in Bundle Explorer.
  final void Function(String m6id) onSelect;

  const BundleAttackCard({super.key, required this.history, required this.onSelect});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: SailStyleValues.padding12,
    children: [for (final warning in bundleWarnings(history)) _warning(context, warning)],
  );

  Widget _warning(BuildContext context, BundleWarning warning) {
    final red = SailTheme.of(context).colors.error;
    return Container(
      key: ValueKey(warning.key),
      padding: const EdgeInsets.all(SailStyleValues.padding12),
      decoration: BoxDecoration(
        color: red,
        border: Border.all(color: Colors.white, width: 2),
        borderRadius: BorderRadius.circular(4),
        boxShadow: [BoxShadow(color: red.withValues(alpha: 0.8), blurRadius: 14, spreadRadius: 2)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailText.primary15(warning.title, bold: true, color: Colors.white),
          const SizedBox(height: SailStyleValues.padding08),
          SailText.primary13(warning.text, color: Colors.white),
          const SizedBox(height: SailStyleValues.padding08),
          for (final id in warning.ids)
            InkWell(
              onTap: () => onSelect(id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(child: SailText.primary13(id, monospace: true, color: Colors.white, bold: true)),
                    SailText.primary13(
                      '${bundleVotes(history.votesOf(id), history.voteThreshold)} ACKs',
                      color: Colors.white,
                      bold: true,
                    ),
                    SailButton(
                      variant: ButtonVariant.icon,
                      icon: SailSVGAsset.iconCopy,
                      textColor: Colors.white,
                      skipLoading: true,
                      onPressed: () => Clipboard.setData(ClipboardData(text: id)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The facts of one bundle, each with its label.
List<(String, String)> bundleFigures(
  BuildContext context,
  String? m6id,
  BundleRecord? record,
  pb.WithdrawalBundle? contents,
  String status,
) {
  final known = contents != null && contents.present;
  final payout = m6id == null ? null : _readPayout(record, contents);
  String figure(String Function() read) => known ? read() : '—';
  return [
    ('Height Created', figure(() => formatWithThousandSpacers(contents!.heightCreated))),
    ('Withdrawals', payout?.count ?? '—'),
    ('Mainchain Status', status),
    ('Total Mainchain Fees', figure(() => explorerAmount(context, contents!.totalMainFeesSats.toInt()))),
    ('Total Transaction Size', figure(() => '${formatWithThousandSpacers(contents!.totalWeight)} wBytes')),
    ('Total Withdrawal Amount', payout?.total(context) ?? '—'),
  ];
}

/// The facts of one bundle, as the Qt wallet shows them above its withdrawals.
class _BundleFigures extends StatelessWidget {
  final String? m6id;
  final BundleRecord? record;
  final pb.WithdrawalBundle? contents;
  final String status;
  final String title;

  const _BundleFigures({
    required this.title,
    required this.m6id,
    required this.record,
    required this.contents,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    return SailCard(
      title: title,
      subtitle: m6id,
      child: Padding(
        padding: const EdgeInsets.only(top: SailStyleValues.padding08),
        child: Wrap(
          spacing: 40,
          runSpacing: SailStyleValues.padding12,
          children: [
            for (final (label, value) in bundleFigures(context, m6id, record, contents, status))
              SailStat(label: label, value: value),
          ],
        ),
      ),
    );
  }
}

class _NextBundle extends StatelessWidget {
  final WithdrawalsModel model;
  final bool fill;

  const _NextBundle({required this.model, required this.fill});

  @override
  Widget build(BuildContext context) {
    final next = model.next?.bundle;
    final mineOnly = model.mineOnly;
    final table = _WithdrawalTable(
      title: 'Candidate Withdrawals',
      subtitle: SailStyleValues.phoneLayout(context) ? null : candidateNote,
      headerEnd: SailCheckbox(label: 'Mine Only', value: model.mineOnly, onChanged: model.setMineOnly),
      error: model.nextError ?? (mineOnly ? model.mineError : null),
      rows: candidateWithdrawals(model, mineOnly: mineOnly),
      maxWeight: next?.maxWeight,
      emptyPlaceholder: noCandidatesText(model, mineOnly: mineOnly),
    );
    return fill ? table : SizedBox(height: 360, child: table);
  }
}

/// The withdrawals of one bundle. With [maxWeight], a last column shows the bundle weight after each row.
class _WithdrawalTable extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? headerEnd;
  final String? error;
  final List<pb.Withdrawal> rows;
  final int? maxWeight;
  final String emptyPlaceholder;

  const _WithdrawalTable({
    required this.title,
    this.subtitle,
    this.headerEnd,
    this.error,
    required this.rows,
    this.maxWeight,
    required this.emptyPlaceholder,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final maxWeight = this.maxWeight;
    return SailCard(
      title: title,
      subtitle: subtitle,
      widgetHeaderEnd: headerEnd,
      error: error,
      bottomPadding: false,
      child: SailTable(
        getRowId: (index) => '${rows[index].mainAddress}:$index',
        headerBuilder: (context) => [
          const SailTableHeaderCell(name: 'Amount'),
          const SailTableHeaderCell(name: 'Mainchain Fee'),
          const SailTableHeaderCell(name: 'Destination'),
          if (maxWeight != null) const SailTableHeaderCell(name: 'Bundle Weight', alignment: Alignment.centerRight),
        ],
        rowBuilder: (context, index, selected) {
          final row = rows[index];
          return [
            SailTableCell(value: explorerAmount(context, row.valueSats.toInt())),
            SailTableCell(value: explorerAmount(context, row.mainFeeSats.toInt())),
            SailTableCell(value: row.mainAddress, monospace: true),
            if (maxWeight != null)
              SailTableCell(
                value: '${row.cumulativeWeight} / $maxWeight',
                alignment: Alignment.centerRight,
                textColor: row.cumulativeWeight > maxWeight ? theme.colors.error : null,
              ),
          ];
        },
        rowCount: rows.length,
        contextMenuItems: (rowId) => [
          SailMenuItem(
            onSelected: () async {
              final address = rowId.substring(0, rowId.lastIndexOf(':'));
              await Clipboard.setData(ClipboardData(text: address));
            },
            child: SailText.primary12('Copy Address'),
          ),
        ],
        emptyPlaceholder: emptyPlaceholder,
      ),
    );
  }
}

class _PayoutText {
  final String count;
  final String Function(BuildContext context) total;

  const _PayoutText(this.count, this.total);
}

/// Reads the payout from the M6 transaction, or from [contents] while the mainchain paid none.
_PayoutText _readPayout(BundleRecord? record, [pb.WithdrawalBundle? contents]) {
  if (record == null || record.transactionHex.isEmpty) {
    if (contents == null || !contents.present) {
      return _PayoutText('—', (_) => '—');
    }
    return _PayoutText(
      '${contents.withdrawals.length}',
      (context) => explorerAmount(context, contents.totalValueSats.toInt()),
    );
  }
  try {
    final payout = bundlePayout(record.transactionHex);
    return _PayoutText('${payout.count}', (context) => explorerAmount(context, payout.totalSats));
  } on FormatException catch (e) {
    return _PayoutText('Cannot read: ${e.message}', (_) => 'Cannot read');
  }
}

/// The mainchain status of the bundle [m6id], as the Qt wallet words it.
String _statusText(String m6id, BundleRecord? record, WithdrawalHistoryProvider history) {
  final votes = history.votesOf(m6id);
  if (votes != null) {
    return '${bundleVotes(votes, history.voteThreshold)} ACKs';
  }
  if (record != null) {
    return bundleStatusLabel(record.status);
  }
  return sameM6id(m6id, history.current ?? '') ? 'Pending proposal' : '—';
}

String bundleStatusLabel(BundleStatus status) => switch (status) {
  BundleStatus.pending => 'Waiting for votes',
  BundleStatus.paidOut => 'Paid out',
  BundleStatus.failed => 'Failed',
};

/// The chain's own bundle and any attack on it, for the bottom bar of a sidechain app.
class ChainBundleStatus extends StatelessWidget {
  /// Opens Withdrawal Explorer.
  final VoidCallback onOpen;

  /// The bundle history to show. Null reads the one in GetIt.
  final WithdrawalHistoryProvider? history;

  const ChainBundleStatus({super.key, required this.onOpen, this.history});

  @override
  Widget build(BuildContext context) {
    final history = this.history ?? GetIt.I.get<WithdrawalHistoryProvider>();
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        final current = history.current;
        final text = bundleBanner(
          own: history.own,
          current: current,
          blockCount: null,
          unjudged: history.unjudged,
        );
        final votes = current == null ? null : history.votesOf(current);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            BundleAttackAlert(history: history, onOpen: onOpen),
            if (text != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding08),
                child: InkWell(
                  onTap: () {
                    if (current != null) {
                      history.reveal(current);
                    }
                    onOpen();
                  },
                  child: Tooltip(
                    message: [
                      if (votes != null) '${bundleVotes(votes, history.voteThreshold)} votes',
                      if (history.unjudged) history.nodeError!,
                      'Open Withdrawal Explorer',
                    ].join('\n'),
                    child: SailText.secondary12(current == null ? text : 'Bundle: ${shortenId(current)}'),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A bright red alert while the mainchain votes on a bundle the chain did not build, or gave up.
class BundleAttackAlert extends StatelessWidget {
  final WithdrawalHistoryProvider history;

  /// Opens Withdrawal Explorer.
  final VoidCallback onOpen;

  const BundleAttackAlert({super.key, required this.history, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        final text = attackBanner(history.attacks) ?? abandonedBanner(history.abandoned);
        if (text == null) {
          return const SizedBox.shrink();
        }
        final red = SailTheme.of(context).colors.error;
        return InkWell(
          key: const ValueKey('bundle_attack_alert'),
          onTap: onOpen,
          child: Tooltip(
            message: [
              for (final warning in bundleWarnings(history)) ...[
                for (final id in warning.ids) '$id: ${bundleVotes(history.votesOf(id), history.voteThreshold)} ACKs',
                warning.text,
              ],
              'Open Withdrawal Explorer',
            ].join('\n'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding08, vertical: 2),
              decoration: BoxDecoration(
                color: red,
                borderRadius: BorderRadius.circular(3),
                boxShadow: [BoxShadow(color: red.withValues(alpha: 0.7), blurRadius: 8, spreadRadius: 1)],
              ),
              child: SailText.primary12(text, bold: true, color: Colors.white),
            ),
          ),
        );
      },
    );
  }
}

/// What a reader must know of a bundle the chain did not build.
const attackWarning =
    "This chain's own node did not build this bundle. It is an attack on the sidechain's coins. Do not ACK it.";

/// What a reader must know of a bundle the chain built and then gave up.
const abandonedWarning =
    'This chain built this bundle, then dropped it and gave the coins back. A payout pays them twice. Do not ACK it.';
