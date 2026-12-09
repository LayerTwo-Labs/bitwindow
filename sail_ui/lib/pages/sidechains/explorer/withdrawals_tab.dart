import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sail_ui/pages/sidechains/explorer/explorer_parts.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

/// WithdrawalsTab reads the bundle the chain proposes to the mainchain, the withdrawals inside it,
/// and any older bundle a reader looks up by hash.
class WithdrawalsTab extends StatefulWidget {
  /// True makes the table fill the height it gets.
  final bool fill;

  const WithdrawalsTab({super.key, this.fill = true});

  @override
  State<WithdrawalsTab> createState() => _WithdrawalsTabState();
}

class _WithdrawalsTabState extends State<WithdrawalsTab> {
  final TextEditingController _search = TextEditingController();
  String? _wanted;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(String m6id, WithdrawalsModel model) {
    _search.text = m6id;
    setState(() => _wanted = m6id.trim());
    unawaited(model.setFollowing(false));
  }

  void _setFollow(bool value, WithdrawalsModel model) {
    if (value) {
      _search.clear();
    }
    setState(() => _wanted = null);
    unawaited(model.setFollowing(value));
  }

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<WithdrawalsModel>.reactive(
      viewModelBuilder: () => WithdrawalsModel(),
      builder: (context, model, child) {
        final phone = SailStyleValues.phoneLayout(context);
        final fill = widget.fill && !phone;
        final search = SailTextField(
          controller: _search,
          hintText: 'Enter a withdrawal bundle hash and press enter',
          onSubmitted: (m6id) => _open(m6id, model),
        );
        final follow = SailCheckbox(
          label: 'Automatically update to latest',
          value: model.following,
          onChanged: (value) => _setFollow(value, model),
        );
        final bar = phone
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  search,
                  const SizedBox(height: SailStyleValues.padding08),
                  follow,
                ],
              )
            : Row(
                children: [
                  Expanded(child: search),
                  const SizedBox(width: SailStyleValues.padding16),
                  follow,
                ],
              );
        // The dialog must not hold the button in its loading state while it is open.
        void openHistory() {
          unawaited(
            showBundleHistory(context, model.history).then((m6id) {
              if (m6id != null && mounted) {
                _open(txidOrder(m6id), model);
              }
            }),
          );
        }

        final Widget body;
        final wanted = _wanted;
        final state = model.state;
        if (!model.following && wanted != null && wanted.isNotEmpty) {
          body = _PastBundle(model: model, m6id: wanted, fill: fill, onHistory: openHistory);
        } else if (state == null) {
          body = Align(
            alignment: Alignment.topCenter,
            child: SailCard(
              title: 'Withdrawals',
              subtitle: model.readError ?? 'Reading the bundle',
              child: const SizedBox(height: 40),
            ),
          );
        } else {
          final table = _BundleTable(model: model, bundle: state.bundle);
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _BundleSummary(
                state: state,
                voting: model.voting,
                votingError: model.votingError,
                onHistory: openHistory,
              ),
              const SizedBox(height: SailStyleValues.padding12),
              if (fill) Expanded(child: table) else SizedBox(height: 320, child: table),
            ],
          );
        }
        final page = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar,
            const SizedBox(height: SailStyleValues.padding12),
            if (fill) Expanded(child: body) else body,
          ],
        );
        return phone && widget.fill ? SingleChildScrollView(child: page) : page;
      },
    );
  }
}

class _SummaryPanel extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> stats;
  final VoidCallback onHistory;

  const _SummaryPanel({required this.title, required this.subtitle, required this.stats, required this.onHistory});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final heading = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.primary15(title, bold: true),
        SailText.secondary13(subtitle),
      ],
    );
    final figures = Wrap(spacing: 40, runSpacing: SailStyleValues.padding08, children: stats);
    final history = SailButton(
      label: 'Bundle history',
      variant: ButtonVariant.outline,
      onPressed: () async => onHistory(),
    );
    return DecoratedBox(
      decoration: theme.chrome.panel(theme.colors),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: SailStyleValues.phoneLayout(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading,
                  const SizedBox(height: SailStyleValues.padding12),
                  figures,
                  const SizedBox(height: SailStyleValues.padding12),
                  history,
                ],
              )
            : Row(
                children: [
                  Expanded(child: heading),
                  const SizedBox(width: SailStyleValues.padding16),
                  figures,
                  const SizedBox(width: SailStyleValues.padding16),
                  history,
                ],
              ),
      ),
    );
  }
}

class _BundleSummary extends StatelessWidget {
  final pb.GetWithdrawalsResponse state;
  final BundleRecord? voting;
  final String? votingError;
  final VoidCallback onHistory;

  const _BundleSummary({required this.state, required this.voting, required this.votingError, required this.onHistory});

  @override
  Widget build(BuildContext context) {
    final bundle = state.bundle;
    final voting = this.voting;
    final failed = state.lastFailedHeight == 0 ? '—' : 'Height ${state.lastFailedHeight}';
    final subtitle = voting != null && votingError != null
        ? 'Bundle ${txidOrder(voting.m6id)} waits for mainchain votes. Cannot read its withdrawals: $votingError'
        : voting != null && bundle.present
        ? '${bundle.withdrawals.length} withdrawals, submitted at mainchain height ${voting.height}, waiting for votes'
        : !bundle.present
        ? 'The chain proposes none'
        : bundle.heightCreated != 0
        ? '${bundle.withdrawals.length} withdrawals, pending since height ${bundle.heightCreated}'
        : '${bundle.withdrawals.length} withdrawals pending';
    return _SummaryPanel(
      title: 'The bundle now',
      subtitle: subtitle,
      onHistory: onHistory,
      stats: [
        if (bundle.present) ...[
          SailStat(label: 'Total amount', value: '${bundle.totalValueSats} sats'),
          SailStat(label: 'Total mainchain fees', value: '${bundle.totalMainFeesSats} sats'),
          SailStat(label: 'Bundle weight', value: '${bundle.totalWeight} / ${bundle.maxWeight}'),
        ],
        SailStat(label: 'Last failed bundle', value: failed),
      ],
    );
  }
}

/// The facts the mainchain holds on one bundle a reader looked up by hash, and its withdrawals.
class _PastBundle extends StatefulWidget {
  final WithdrawalsModel model;
  final String m6id;
  final bool fill;
  final VoidCallback onHistory;

  const _PastBundle({required this.model, required this.m6id, required this.fill, required this.onHistory});

  @override
  State<_PastBundle> createState() => _PastBundleState();
}

class _PastBundleState extends State<_PastBundle> {
  String? _read;
  pb.WithdrawalBundle? _bundle;
  String? _error;

  void _load(String m6id) {
    if (_read == m6id) {
      return;
    }
    _read = m6id;
    _bundle = null;
    _error = null;
    widget.model
        .readBundle(m6id)
        .then(
          (bundle) {
            if (mounted && _read == m6id) {
              setState(() => _bundle = bundle);
            }
          },
          onError: (Object e) {
            if (mounted && _read == m6id) {
              setState(() => _error = e.toString());
            }
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.model.history,
      builder: (context, _) {
        final history = widget.model.history;
        final record = history.find(widget.m6id);
        if (record == null) {
          final subtitle = history.error != null
              ? history.error!
              : history.loaded
              ? 'No bundle in the history has this hash'
              : 'Reading the bundle history';
          return Align(
            alignment: Alignment.topCenter,
            child: _SummaryPanel(
              title: 'Bundle not found',
              subtitle: subtitle,
              stats: const [],
              onHistory: widget.onHistory,
            ),
          );
        }
        _load(record.m6id);
        final bundle = _bundle;
        final payout = _readPayout(record, bundle);
        final summary = _SummaryPanel(
          title: 'Bundle',
          subtitle: txidOrder(record.m6id),
          onHistory: widget.onHistory,
          stats: [
            SailStat(label: 'Height created', value: '${record.height}'),
            SailStat(label: 'Mainchain status', value: bundleStatusLabel(record.status)),
            SailStat(label: 'Withdrawals', value: payout.count),
            SailStat(label: 'Total amount', value: payout.total(context)),
          ],
        );
        final Widget table = bundle != null
            ? _BundleTable(model: widget.model, bundle: bundle, mineFilter: false)
            : SailCard(
                title: 'In this bundle',
                subtitle: _error ?? 'Reading the withdrawals',
                child: const SizedBox(height: 40),
              );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            summary,
            const SizedBox(height: SailStyleValues.padding12),
            if (widget.fill && bundle != null)
              Expanded(child: table)
            else if (bundle != null)
              SizedBox(height: 320, child: table)
            else
              table,
          ],
        );
      },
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

String bundleStatusLabel(BundleStatus status) => switch (status) {
  BundleStatus.pending => 'Pending',
  BundleStatus.paidOut => 'Paid out',
  BundleStatus.failed => 'Failed',
};

SailStatusTone _tone(BundleStatus status) => switch (status) {
  BundleStatus.pending => SailStatusTone.warning,
  BundleStatus.paidOut => SailStatusTone.success,
  BundleStatus.failed => SailStatusTone.error,
};

/// Shows every bundle the mainchain saw for this sidechain. Returns the hash of the row a reader clicked.
Future<String?> showBundleHistory(BuildContext context, WithdrawalHistoryProvider history) {
  return showThemedDialog<String>(
    context: context,
    builder: (context) => BundleHistoryDialog(history: history),
  );
}

class BundleHistoryDialog extends StatelessWidget {
  final WithdrawalHistoryProvider history;

  const BundleHistoryDialog({super.key, required this.history});

  @override
  Widget build(BuildContext context) {
    return SailModal(
      constraints: const BoxConstraints(maxWidth: 900),
      child: ListenableBuilder(
        listenable: history,
        builder: (context, _) {
          final rows = history.bundles.reversed.toList();
          return SailCard(
            title: 'Sidechain Withdrawal History',
            subtitle: 'A click on a row opens the bundle in the Withdrawal Explorer.',
            error: history.error,
            withCloseButton: true,
            bottomPadding: false,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 400),
              child: SailTable(
                shrinkWrap: true,
                getRowId: (index) => rows[index].m6id,
                headerBuilder: (context) => const [
                  SailTableHeaderCell(name: 'Bundle hash'),
                  SailTableHeaderCell(name: 'Status'),
                  SailTableHeaderCell(name: 'Height', alignment: Alignment.centerRight),
                  SailTableHeaderCell(name: 'Withdrawals', alignment: Alignment.centerRight),
                  SailTableHeaderCell(name: 'Total amount', alignment: Alignment.centerRight),
                ],
                rowBuilder: (context, index, selected) {
                  final row = rows[index];
                  final hash = txidOrder(row.m6id);
                  final payout = _readPayout(row);
                  return [
                    SailTableCell(value: shortenId(hash), copyValue: hash, monospace: true),
                    SailTableCell(
                      value: bundleStatusLabel(row.status),
                      hugContent: true,
                      leadingWidth: 13,
                      child: ExplorerStatus(label: bundleStatusLabel(row.status), tone: _tone(row.status)),
                    ),
                    SailTableCell(value: '${row.height}', alignment: Alignment.centerRight),
                    SailTableCell(value: payout.count, alignment: Alignment.centerRight),
                    SailTableCell(value: payout.total(context), alignment: Alignment.centerRight),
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

class _BundleTable extends StatelessWidget {
  final WithdrawalsModel model;
  final pb.WithdrawalBundle bundle;

  /// False hides the Mine only toggle. [WithdrawalsModel.mine] holds the matches of the live bundle only.
  final bool mineFilter;

  const _BundleTable({required this.model, required this.bundle, this.mineFilter = true});

  bool get _mineOnly => mineFilter && model.mineOnly;

  List<pb.Withdrawal> _rows() {
    if (!_mineOnly) {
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
    final theme = SailTheme.of(context);
    final rows = _rows();
    final mineError = _mineOnly ? model.mineError : null;
    return SailCard(
      title: 'In this bundle',
      widgetHeaderEnd: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!SailStyleValues.phoneLayout(context)) ...[
            SailText.secondary13(
              'Sorted by mainchain fee. Each withdrawal uses $withdrawalOutputWeight mainchain wBytes.',
            ),
            const SizedBox(width: SailStyleValues.padding16),
          ],
          if (mineFilter) SailToggle(label: 'Mine only', value: model.mineOnly, onChanged: model.setMineOnly),
        ],
      ),
      error: mineError,
      bottomPadding: false,
      child: SailTable(
        getRowId: (index) => '${rows[index].mainAddress}:$index',
        headerBuilder: (context) => const [
          SailTableHeaderCell(name: 'Amount', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Mainchain fee', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Destination address'),
          SailTableHeaderCell(name: 'Bundle weight', alignment: Alignment.centerRight),
        ],
        rowBuilder: (context, index, selected) {
          final row = rows[index];
          return [
            SailTableCell(value: explorerAmount(context, row.valueSats.toInt()), alignment: Alignment.centerRight),
            SailTableCell(value: explorerAmount(context, row.mainFeeSats.toInt()), alignment: Alignment.centerRight),
            SailTableCell(value: row.mainAddress, monospace: true),
            SailTableCell(
              value: '${row.cumulativeWeight} / ${bundle.maxWeight}',
              alignment: Alignment.centerRight,
              textColor: row.cumulativeWeight > bundle.maxWeight ? theme.colors.error : null,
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
        emptyPlaceholder: _mineOnly ? 'None of your withdrawals is in the bundle' : 'No withdrawals in the bundle',
      ),
    );
  }
}
