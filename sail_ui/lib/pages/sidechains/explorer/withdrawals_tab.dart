import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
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
      title: 'Withdrawals bundled',
      error: contentsError,
      rows: contents?.withdrawals ?? const [],
      emptyPlaceholder: id == null
          ? _absent(model)
          : contents == null && contentsError == null
          ? 'Reading the withdrawals'
          : 'No withdrawals in the bundle',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (history.attacks.isNotEmpty) ...[
          BundleAttackCard(history: history, onSelect: model.select),
          const SizedBox(height: SailStyleValues.padding12),
        ],
        _BundleFigures(
          title: id == null
              ? 'No bundle'
              : model.selected == null
              ? 'Current bundle'
              : 'Selected bundle',
          m6id: id,
          record: model.shownRecord,
          contents: contents,
          status: id == null ? '—' : _statusText(id, model.shownRecord, history),
        ),
        const SizedBox(height: SailStyleValues.padding12),
        Row(
          children: [
            Expanded(
              child: SailTextField(
                controller: _hash,
                hintText: 'Enter a withdrawal bundle hash and press enter',
                onSubmitted: (value) => value.trim().isEmpty ? model.showCurrent() : model.select(value.trim()),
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
                  builder: (_) => BundleHistoryDialog(read: model.readOwnHistory, onShow: model.select),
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

  String _absent(WithdrawalsModel model) {
    if (model.history.own == null) {
      return 'Reading the bundle from the node';
    }
    return 'None yet. Waiting for withdrawals.';
  }
}

/// The withdrawal bundles the chain built, as the Qt Sidechain Withdrawal History window lists them.
class BundleHistoryDialog extends StatefulWidget {
  /// Reads the bundles from the chain's own node.
  final Future<List<OwnBundleRecord>> Function() read;

  /// Shows one bundle in Bundle Explorer.
  final void Function(String m6id) onShow;

  const BundleHistoryDialog({super.key, required this.read, required this.onShow});

  @override
  State<BundleHistoryDialog> createState() => _BundleHistoryDialogState();
}

class _BundleHistoryDialogState extends State<BundleHistoryDialog> {
  static const _interval = Duration(seconds: 5);

  List<OwnBundleRecord>? _bundles;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
    _timer = Timer.periodic(_interval, (_) => _read());
  }

  Future<void> _read() async {
    try {
      final bundles = await widget.read();
      if (mounted) {
        setState(() {
          _bundles = bundles;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _bundles ?? const <OwnBundleRecord>[];
    return SailDialog(
      title: 'Sidechain Withdrawal History',
      subtitle: 'Double click to show on Withdrawal Bundle explorer',
      error: _error,
      withCloseButton: true,
      maxWidth: 1100,
      maxHeight: 600,
      child: SizedBox(
        height: 420,
        child: SailTable(
          key: const ValueKey('bundle_history'),
          getRowId: (index) => rows[index].m6id,
          headerBuilder: (context) => const [
            SailTableHeaderCell(name: 'Sidechain block #', alignment: Alignment.centerRight),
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
          onDoubleTap: (id) {
            widget.onShow(id);
            Navigator.of(context).pop();
          },
          emptyPlaceholder: _bundles == null && _error == null ? 'Reading the bundles' : 'No withdrawal bundles yet',
        ),
      ),
    );
  }
}

/// The bundles the mainchain votes on that this chain's own node did not build, in bright red.
class BundleAttackCard extends StatelessWidget {
  final WithdrawalHistoryProvider history;

  /// Shows one bundle in Bundle Explorer.
  final void Function(String m6id) onSelect;

  const BundleAttackCard({super.key, required this.history, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final red = SailTheme.of(context).colors.error;
    final attacks = history.attacks;
    return Container(
      key: const ValueKey('bundle_attack_card'),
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
          SailText.primary15(
            attacks.length == 1
                ? 'Attack: a withdrawal bundle this chain did not build'
                : 'Attack: ${attacks.length} withdrawal bundles this chain did not build',
            bold: true,
            color: Colors.white,
          ),
          const SizedBox(height: SailStyleValues.padding08),
          SailText.primary13(attackWarning, color: Colors.white),
          const SizedBox(height: SailStyleValues.padding08),
          for (final id in attacks)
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
    final contents = this.contents;
    final known = contents != null && contents.present;
    final payout = m6id == null ? null : _readPayout(record, contents);
    String figure(String Function() read) => known ? read() : '—';
    return SailCard(
      title: title,
      subtitle: m6id,
      child: Padding(
        padding: const EdgeInsets.only(top: SailStyleValues.padding08),
        child: Wrap(
          spacing: 40,
          runSpacing: SailStyleValues.padding12,
          children: [
            SailStat(label: 'Height created', value: figure(() => '${contents!.heightCreated}')),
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
    return '${bundleVotes(votes, history.voteThreshold)} ACK(s)';
  }
  if (record != null) {
    return bundleStatusLabel(record.status);
  }
  return sameM6id(m6id, history.current ?? '') ? 'Pending Proposal' : '—';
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
        final text = bundleBanner(own: history.own, current: current, blockCount: null);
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

/// A bright red alert while the mainchain votes on a bundle the chain's own node did not build.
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
        final attacks = history.attacks;
        final text = attackBanner(attacks);
        if (text == null) {
          return const SizedBox.shrink();
        }
        final red = SailTheme.of(context).colors.error;
        return InkWell(
          key: const ValueKey('bundle_attack_alert'),
          onTap: onOpen,
          child: Tooltip(
            message: [
              for (final id in attacks) '$id: ${bundleVotes(history.votesOf(id), history.voteThreshold)} ACKs',
              attackWarning,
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
