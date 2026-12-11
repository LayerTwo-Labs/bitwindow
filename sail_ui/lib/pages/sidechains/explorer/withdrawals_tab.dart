import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/sidechains/explorer/explorer_parts.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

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
  final TextEditingController _filter = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final shown = model.shown;

    final filter = SailTextField(
      controller: _filter,
      hintText: 'Filter bundles by hash',
      onChanged: model.setFilter,
    );

    final contents = shown == null ? null : model.contentsOf(shown.m6id);
    final contentsError = shown == null ? null : model.contentsErrorOf(shown.m6id);
    final table = _WithdrawalTable(
      title: 'Withdrawals bundled',
      error: contentsError,
      rows: contents?.withdrawals ?? const [],
      emptyPlaceholder: shown == null
          ? _absent(model)
          : contents == null && contentsError == null
          ? 'Reading the withdrawals'
          : 'No withdrawals in the bundle',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BundleFigures(
          title: shown == null
              ? 'No bundle'
              : shown.m6id == model.history.leading?.m6id
              ? 'Leading bundle'
              : 'Selected bundle',
          bundle: shown,
          contents: contents,
          status: shown == null ? '—' : _statusText(shown, model.history),
        ),
        const SizedBox(height: SailStyleValues.padding12),
        filter,
        const SizedBox(height: SailStyleValues.padding12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 400),
          child: BundleList(model: model),
        ),
        const SizedBox(height: SailStyleValues.padding12),
        SizedBox(height: 400, child: table),
      ],
    );
  }

  String _absent(WithdrawalsModel model) {
    final history = model.history;
    if (history.error != null) {
      return history.error!;
    }
    if (!history.loaded) {
      return 'Reading the bundle history';
    }
    return 'None yet. Waiting for withdrawals.';
  }
}

/// Every bundle the mainchain saw for this sidechain, newest first. A click on a row shows that bundle.
class BundleList extends StatelessWidget {
  final WithdrawalsModel model;

  const BundleList({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    final history = model.history;
    final rows = model.listed;
    final leading = history.leading?.m6id;
    final theme = SailTheme.of(context);
    return SailCard(
      title: 'Bundles',
      subtitle: SailStyleValues.phoneLayout(context) ? null : 'Newest first. The leading bundle shows first.',
      error: history.error,
      bottomPadding: false,
      child: SailTable(
        shrinkWrap: true,
        getRowId: (index) => rows[index].m6id,
        selectedRowId: model.shown?.m6id,
        headerBuilder: (context) => const [
          SailTableHeaderCell(name: 'Bundle hash'),
          SailTableHeaderCell(name: 'Mainchain block #', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Withdrawals', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Amount', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Status'),
        ],
        rowBuilder: (context, index, selected) {
          final row = rows[index];
          final hash = txidOrder(row.m6id);
          final payout = _readPayout(row, model.contentsOf(row.m6id));
          final status = _statusText(row, history);
          final isLeading = row.m6id == leading;
          return [
            SailTableCell(
              value: shortenId(hash),
              copyValue: hash,
              monospace: true,
              leadingWidth: _starWidth,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: _starWidth,
                    child: isLeading
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: Tooltip(
                              message: 'Leading bundle',
                              child: SailSVG.fromAsset(
                                SailSVGAsset.star,
                                width: 14,
                                height: 14,
                                color: theme.colors.primary,
                              ),
                            ),
                          )
                        : null,
                  ),
                  Flexible(child: SailText.primary13(shortenId(hash), monospace: true, overflow: null)),
                ],
              ),
            ),
            SailTableCell(value: '${row.height}', alignment: Alignment.centerRight),
            SailTableCell(value: payout.count, alignment: Alignment.centerRight),
            SailTableCell(value: payout.total(context), alignment: Alignment.centerRight),
            SailTableCell(
              value: status,
              hugContent: true,
              leadingWidth: 13,
              child: ExplorerStatus(label: status, tone: _tone(row.status)),
            ),
          ];
        },
        rowCount: rows.length,
        onRowTap: model.select,
        emptyPlaceholder: !history.loaded
            ? 'Reading the bundle history'
            : history.bundles.isEmpty
            ? 'No withdrawal bundles yet'
            : 'No bundle has this hash',
      ),
    );
  }
}

/// The facts of one bundle, as the Qt wallet shows them above its withdrawals.
class _BundleFigures extends StatelessWidget {
  final BundleRecord? bundle;
  final pb.WithdrawalBundle? contents;
  final String status;
  final String title;

  const _BundleFigures({required this.title, required this.bundle, required this.contents, required this.status});

  @override
  Widget build(BuildContext context) {
    final bundle = this.bundle;
    final contents = this.contents;
    final known = contents != null && contents.present;
    final payout = bundle == null ? null : _readPayout(bundle, contents);
    String figure(String Function() read) => known ? read() : '—';
    return SailCard(
      title: title,
      subtitle: bundle == null ? null : txidOrder(bundle.m6id),
      child: Padding(
        padding: const EdgeInsets.only(top: SailStyleValues.padding08),
        child: Wrap(
          spacing: 40,
          runSpacing: SailStyleValues.padding12,
          children: [
            SailStat(label: 'Height created', value: bundle == null ? '—' : '${bundle.height}'),
            SailStat(label: 'Withdrawals', value: payout?.count ?? '—'),
            SailStat(label: 'Mainchain status', value: status),
            SailStat(
              label: 'Total mainchain fees',
              value: figure(() => explorerAmount(context, contents!.totalMainFeesSats.toInt())),
            ),
            SailStat(label: 'Total transaction size', value: figure(() => '${contents!.totalWeight} wBytes')),
            SailStat(label: 'Total withdrawal amount', value: payout?.total(context) ?? '—'),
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

  List<pb.Withdrawal> _rows(pb.WithdrawalBundle bundle) {
    if (!model.mineOnly) {
      return bundle.withdrawals;
    }
    final left = <String, int>{};
    for (final key in model.mine) {
      left[key] = (left[key] ?? 0) + 1;
    }
    final out = <pb.Withdrawal>[];
    for (final row in bundle.withdrawals) {
      final key = withdrawalKey(row.mainAddress, row.valueSats.toInt(), row.mainFeeSats.toInt());
      final count = left[key] ?? 0;
      if (count > 0) {
        left[key] = count - 1;
        out.add(row);
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final next = model.next?.bundle;
    final rows = next == null || !next.present ? const <pb.Withdrawal>[] : _rows(next);
    final table = _WithdrawalTable(
      title: 'Candidate withdrawals',
      subtitle: SailStyleValues.phoneLayout(context)
          ? null
          : 'Sorted by mainchain fee. Each withdrawal uses $withdrawalOutputWeight mainchain wBytes.',
      headerEnd: SailCheckbox(label: 'Mine only', value: model.mineOnly, onChanged: model.setMineOnly),
      error: model.nextError ?? (model.mineOnly ? model.mineError : null),
      rows: rows,
      maxWeight: next?.maxWeight,
      emptyPlaceholder: model.next == null && model.nextError == null
          ? 'Reading the next bundle'
          : model.mineOnly && next != null && next.present
          ? 'None of your withdrawals is in the next bundle'
          : 'Waiting for withdrawals.',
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
          const SailTableHeaderCell(name: 'Mainchain fee'),
          const SailTableHeaderCell(name: 'Destination'),
          if (maxWeight != null) const SailTableHeaderCell(name: 'Bundle weight', alignment: Alignment.centerRight),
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
            child: SailText.primary12('Copy address'),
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

/// Reads the payout from the mainchain transaction, or from [contents] while the bundle has none.
_PayoutText _readPayout(BundleRecord bundle, [pb.WithdrawalBundle? contents]) {
  if (bundle.transactionHex.isEmpty) {
    if (contents == null || !contents.present) {
      return _PayoutText('—', (_) => '—');
    }
    return _PayoutText(
      '${contents.withdrawals.length}',
      (context) => explorerAmount(context, contents.totalValueSats.toInt()),
    );
  }
  try {
    final payout = bundlePayout(bundle.transactionHex);
    return _PayoutText('${payout.count}', (context) => explorerAmount(context, payout.totalSats));
  } on FormatException catch (e) {
    return _PayoutText('Cannot read: ${e.message}', (_) => 'Cannot read');
  }
}

/// The status of [bundle], with its votes while the mainchain votes on it.
String _statusText(BundleRecord bundle, WithdrawalHistoryProvider history) {
  final votes = history.votesOf(bundle.m6id);
  if (bundle.status == BundleStatus.pending && votes != null) {
    return '${bundleVotes(votes, history.voteThreshold)} votes';
  }
  return bundleStatusLabel(bundle.status);
}

String bundleStatusLabel(BundleStatus status) => switch (status) {
  BundleStatus.pending => 'Waiting for votes',
  BundleStatus.paidOut => 'Paid out',
  BundleStatus.failed => 'Failed',
};

/// The leading bundle and its votes, for the bottom bar. Shows nothing while no bundle has a vote.
class LeadingBundleStatus extends StatelessWidget {
  /// Opens Withdrawal Explorer.
  final VoidCallback onOpen;

  /// The bundle history to show. Null reads the one in GetIt.
  final WithdrawalHistoryProvider? history;

  const LeadingBundleStatus({super.key, required this.onOpen, this.history});

  @override
  Widget build(BuildContext context) {
    final history = this.history ?? GetIt.I.get<WithdrawalHistoryProvider>();
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        final leading = history.leading;
        if (leading == null) {
          return const SizedBox.shrink();
        }
        final votes = bundleVotes(history.votesOf(leading.m6id), history.voteThreshold);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding08),
          child: InkWell(
            onTap: () {
              history.reveal(leading.m6id);
              onOpen();
            },
            child: Tooltip(
              message: 'Open Withdrawal Explorer',
              child: SailText.secondary12('Leading bundle ${shortenId(txidOrder(leading.m6id))}: $votes votes'),
            ),
          ),
        );
      },
    );
  }
}

/// The space before each bundle hash, where the star of the leading bundle shows.
const _starWidth = 20.0;

SailStatusTone _tone(BundleStatus status) => switch (status) {
  BundleStatus.pending => SailStatusTone.warning,
  BundleStatus.paidOut => SailStatusTone.success,
  BundleStatus.failed => SailStatusTone.error,
};
