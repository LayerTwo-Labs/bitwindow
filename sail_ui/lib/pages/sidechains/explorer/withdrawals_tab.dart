import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sail_ui/pages/sidechains/explorer/explorer_parts.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

/// WithdrawalsTab is the Withdrawal Explorer of the Qt sidechain wallet: Bundle Explorer shows one
/// bundle the mainchain knows, and Next Bundle shows the withdrawals the chain collects.
class WithdrawalsTab extends StatefulWidget {
  /// True makes the table fill the height it gets.
  final bool fill;

  const WithdrawalsTab({super.key, this.fill = true});

  @override
  State<WithdrawalsTab> createState() => _WithdrawalsTabState();
}

class _WithdrawalsTabState extends State<WithdrawalsTab> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<WithdrawalsModel>.reactive(
      viewModelBuilder: () => WithdrawalsModel(),
      builder: (context, model, child) {
        final phone = SailStyleValues.phoneLayout(context);
        final fill = widget.fill && !phone;
        final body = _tab == 0 ? _BundleExplorer(model: model, fill: fill) : _NextBundle(model: model, fill: fill);
        final page = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: SailSegments(
                labels: const ['Bundle Explorer', 'Next Bundle'],
                activeIndex: _tab,
                onSelect: (index) => setState(() => _tab = index),
              ),
            ),
            const SizedBox(height: SailStyleValues.padding12),
            if (fill) Expanded(child: body) else body,
          ],
        );
        return phone && widget.fill ? SingleChildScrollView(child: page) : page;
      },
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
  final TextEditingController _search = TextEditingController();
  String? _shownHash;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _openHistory() {
    // The dialog must not hold the button in its loading state while it is open.
    unawaited(
      showBundleHistory(context, widget.model).then((m6id) {
        if (m6id != null && mounted) {
          widget.model.open(txidOrder(m6id));
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final shown = model.shown;
    // The field shows the hash of the shown bundle, as in the Qt wallet. Typed text stays until the bundle changes.
    final hash = shown != null ? txidOrder(shown.m6id) : (model.following ? '' : model.opened ?? '');
    if (hash != _shownHash) {
      _shownHash = hash;
      _search.text = hash;
    }

    final search = SailTextField(
      controller: _search,
      hintText: 'Enter a withdrawal bundle hash and press enter',
      onSubmitted: model.open,
    );
    final follow = SailCheckbox(
      label: 'Automatically update to latest',
      value: model.following,
      onChanged: model.setFollowing,
    );
    final history = SailButton(
      label: 'Bundle History',
      variant: ButtonVariant.outline,
      onPressed: () async => _openHistory(),
    );
    final bar = SailStyleValues.phoneLayout(context)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              search,
              const SizedBox(height: SailStyleValues.padding08),
              Row(children: [follow, const Spacer(), history]),
            ],
          )
        : Row(
            children: [
              Expanded(child: search),
              const SizedBox(width: SailStyleValues.padding16),
              follow,
              const SizedBox(width: SailStyleValues.padding16),
              history,
            ],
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
        bar,
        const SizedBox(height: SailStyleValues.padding12),
        _BundleFigures(
          bundle: shown,
          contents: contents,
          status: shown == null ? '—' : _statusText(shown, model.history),
        ),
        const SizedBox(height: SailStyleValues.padding12),
        if (widget.fill) Expanded(child: table) else SizedBox(height: 320, child: table),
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
    return model.following ? 'None yet. Waiting for withdrawals.' : 'No bundle in the history has this hash';
  }
}

/// The facts of one bundle, as the Qt wallet shows them above its withdrawals.
class _BundleFigures extends StatelessWidget {
  final BundleRecord? bundle;
  final pb.WithdrawalBundle? contents;
  final String status;

  const _BundleFigures({required this.bundle, required this.contents, required this.status});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final bundle = this.bundle;
    final contents = this.contents;
    final known = contents != null && contents.present;
    final payout = bundle == null ? null : _readPayout(bundle, contents);
    String figure(String Function() read) => known ? read() : '—';
    return DecoratedBox(
      decoration: theme.chrome.panel(theme.colors),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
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
          const SailTableHeaderCell(name: 'Amount', alignment: Alignment.centerRight),
          const SailTableHeaderCell(name: 'Mainchain fee', alignment: Alignment.centerRight),
          const SailTableHeaderCell(name: 'Destination'),
          if (maxWeight != null) const SailTableHeaderCell(name: 'Bundle weight', alignment: Alignment.centerRight),
        ],
        rowBuilder: (context, index, selected) {
          final row = rows[index];
          return [
            SailTableCell(value: explorerAmount(context, row.valueSats.toInt()), alignment: Alignment.centerRight),
            SailTableCell(value: explorerAmount(context, row.mainFeeSats.toInt()), alignment: Alignment.centerRight),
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

SailStatusTone _tone(BundleStatus status) => switch (status) {
  BundleStatus.pending => SailStatusTone.warning,
  BundleStatus.paidOut => SailStatusTone.success,
  BundleStatus.failed => SailStatusTone.error,
};

/// Shows every bundle the mainchain saw for this sidechain. Returns the hash of the row a reader clicked.
Future<String?> showBundleHistory(BuildContext context, WithdrawalsModel model) {
  return showThemedDialog<String>(
    context: context,
    builder: (context) => BundleHistoryDialog(model: model),
  );
}

class BundleHistoryDialog extends StatelessWidget {
  final WithdrawalsModel model;

  const BundleHistoryDialog({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    return SailModal(
      constraints: const BoxConstraints(maxWidth: 900),
      child: ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final history = model.history;
          final rows = history.bundles.reversed.toList();
          return SailCard(
            title: 'Withdrawal Bundle History',
            subtitle: 'A click on a row opens the bundle in Bundle Explorer.',
            error: history.error,
            withCloseButton: true,
            bottomPadding: false,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 400),
              child: SailTable(
                shrinkWrap: true,
                getRowId: (index) => rows[index].m6id,
                headerBuilder: (context) => const [
                  SailTableHeaderCell(name: 'Mainchain block #', alignment: Alignment.centerRight),
                  SailTableHeaderCell(name: 'Hash'),
                  SailTableHeaderCell(name: 'Amount', alignment: Alignment.centerRight),
                  SailTableHeaderCell(name: 'Status'),
                ],
                rowBuilder: (context, index, selected) {
                  final row = rows[index];
                  final hash = txidOrder(row.m6id);
                  final payout = _readPayout(row, model.contentsOf(row.m6id));
                  return [
                    SailTableCell(value: '${row.height}', alignment: Alignment.centerRight),
                    SailTableCell(value: shortenId(hash), copyValue: hash, monospace: true),
                    SailTableCell(value: payout.total(context), alignment: Alignment.centerRight),
                    SailTableCell(
                      value: _statusText(row, history),
                      hugContent: true,
                      leadingWidth: 13,
                      child: ExplorerStatus(label: _statusText(row, history), tone: _tone(row.status)),
                    ),
                  ];
                },
                rowCount: rows.length,
                onRowTap: (m6id) => Navigator.of(context).pop(m6id),
                emptyPlaceholder: history.loaded ? 'No withdrawal bundles yet' : 'Reading the bundle history',
              ),
            ),
          );
        },
      ),
    );
  }
}
