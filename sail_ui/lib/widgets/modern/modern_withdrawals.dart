import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;

/// The withdrawal bundle of a sidechain, or the withdrawals that wait for its next bundle.
class ModernWithdrawals extends StatefulWidget {
  final WithdrawalsModel model;

  /// 0 shows the bundle, 1 shows the next bundle.
  final int view;

  /// True shows the tabs of the two views.
  final bool views;

  const ModernWithdrawals({super.key, required this.model, required this.view, required this.views});

  @override
  State<ModernWithdrawals> createState() => _ModernWithdrawalsState();
}

class _ModernWithdrawalsState extends State<ModernWithdrawals> {
  final TextEditingController _hash = TextEditingController();

  WithdrawalsModel get _model => widget.model;

  /// The node holds the coins of another wallet while the active one has no seed.
  bool get _seedless =>
      GetIt.I.isRegistered<WalletReaderProvider>() &&
      (GetIt.I.get<WalletReaderProvider>().activeWallet?.isSeedless ?? false);

  @override
  void dispose() {
    _hash.dispose();
    super.dispose();
  }

  Future<void> _openHistory(BuildContext context) => ModernColumns.show(
    context,
    id: 'bundle_history',
    phonePage: true,
    (context, close) => _HistoryPanel(
      read: _model.readOwnHistory,
      history: _model.history,
      onShow: (id) async {
        _model.select(id);
        withdrawalExplorerView.value = 0;
        await close();
      },
      close: close,
    ),
  );

  List<SailMenuEntity> _menu(BuildContext context) => [
    if (widget.view == 1 && !_seedless)
      SailMenuItem(
        onSelected: () => _model.setMineOnly(!_model.mineOnly),
        child: SailText.primary13('Mine Only', bold: _model.mineOnly),
      ),
    if (widget.view == 0 && _model.selected != null)
      SailMenuItem(onSelected: () async => _model.showCurrent(), child: SailText.primary13('Current Bundle')),
    SailMenuItem(onSelected: () => _openHistory(context), child: SailText.primary13('Bundle History')),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      if (GetIt.I.isRegistered<WalletReaderProvider>()) GetIt.I.get<WalletReaderProvider>(),
    ]),
    builder: (context, _) => LayoutBuilder(builder: _page),
  );

  Widget _page(BuildContext context, BoxConstraints constraints) {
    final wide = !SailStyleValues.phoneLayout(context) && constraints.maxWidth >= ModernColumns.twoColumnWidth;
    final bundle = widget.view == 0;
    final mineOnly = _model.mineOnly && !_seedless;
    final figures = bundle ? _BundleCard(model: _model) : null;
    return ModernToolPage(
      title: 'Withdrawal Explorer',
      search: bundle
          ? ModernSearch(_hash, bundleSearchHint, onSubmitted: (hash) async => showBundle(_model, hash))
          : null,
      actions: (context) => [
        Builder(
          builder: (context) => ModernRoundButton(
            key: const ValueKey('withdrawals_menu'),
            icon: SailSVGAsset.ellipsis,
            tooltip: 'More actions',
            onTap: () => openRowMenu(context, _menu(context)),
          ),
        ),
      ],
      pills: [if (!bundle && mineOnly) ModernFilterPill('Mine Only', onClear: () => _model.setMineOnly(false))],
      tabs: widget.views
          ? ModernPillTabs(
              labels: WithdrawalViewSegments.labels,
              selected: widget.view,
              onCard: false,
              onChanged: (view) => withdrawalExplorerView.value = view,
            )
          : null,
      side: wide ? figures : null,
      children: (context) => [
        if (bundle)
          for (final warning in bundleWarnings(_model.history)) _WarningCard(model: _model, warning: warning),
        if (!wide) ?figures,
        if (bundle) _bundled() else _candidates(mineOnly),
      ],
    );
  }

  Widget _bundled() {
    final id = _model.shownId;
    final rows = id == null ? const <pb.Withdrawal>[] : _model.contentsOf(id)?.withdrawals ?? const [];
    return ModernListSliver(
      title: 'Withdrawals Bundled',
      error: id == null ? null : _model.contentsErrorOf(id),
      emptyText: noBundledText(_model),
      itemCount: rows.length,
      itemBuilder: (context, i) => _WithdrawalRow(row: rows[i]),
    );
  }

  Widget _candidates(bool mineOnly) {
    final rows = candidateWithdrawals(_model, mineOnly: mineOnly);
    return ModernListSliver(
      title: 'Candidate Withdrawals',
      top: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ModernText(candidateNote, size: 14, maxLines: 3, color: SailTheme.of(context).colors.textSecondary),
      ),
      error: _model.nextError ?? (mineOnly ? _model.mineError : null),
      emptyText: noCandidatesText(_model, mineOnly: mineOnly),
      itemCount: rows.length,
      itemBuilder: (context, i) => _WithdrawalRow(row: rows[i], maxWeight: _model.next?.bundle.maxWeight),
    );
  }
}

/// One withdrawal of a bundle. With [maxWeight], it shows the weight of the bundle up to this row.
class _WithdrawalRow extends StatelessWidget {
  final pb.Withdrawal row;
  final int? maxWeight;

  const _WithdrawalRow({required this.row, this.maxWeight});

  String? get _weight => maxWeight == null
      ? null
      : '${formatWithThousandSpacers(row.cumulativeWeight)} / ${formatWithThousandSpacers(maxWeight)}';

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final tooHeavy = maxWeight != null && row.cumulativeWeight > maxWeight!;
    final fee = explorerAmount(context, row.mainFeeSats.toInt());
    Future<void> copy() => copyValue(context, 'Address', row.mainAddress);
    return GestureDetector(
      onSecondaryTapUp: (_) =>
          openRowMenu(context, [SailMenuItem(onSelected: copy, child: SailText.primary12('Copy Address'))]),
      child: ModernRow(
        key: ValueKey('withdrawal_${row.mainAddress}'),
        icon: SailSVGAsset.arrowUp,
        title: shortId(row.mainAddress),
        subtitle: '$fee fee',
        subtitleLines: 2,
        trailing: ModernAmount(
          explorerAmount(context, row.valueSats.toInt()),
          _weight ?? '',
          chevron: true,
          color: tooHeavy ? colors.error : null,
        ),
        onTap: () => ModernColumns.show(
          context,
          id: 'withdrawal_${row.mainAddress}_${row.cumulativeWeight}',
          (context, close) => ModernPanel(
            key: const ValueKey('withdrawal_panel'),
            title: 'Withdrawal',
            close: close,
            children: [
              ModernBigValue(explorerAmount(context, row.valueSats.toInt())),
              ModernValueRow('Destination', shortId(row.mainAddress), onTap: copy),
              ModernValueRow('Mainchain Fee', fee),
              if (_weight case final weight?) ModernValueRow('Bundle Weight', weight),
            ],
          ),
        ),
      ),
    );
  }
}

/// The facts of the bundle that the explorer shows.
class _BundleCard extends StatelessWidget {
  final WithdrawalsModel model;

  const _BundleCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final id = model.shownId;
    final contents = id == null ? null : model.contentsOf(id);
    return ModernCard(
      title: shownBundleTitle(model),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (id != null) ModernValueRow('Hash', shortenId(id), onTap: () => copyValue(context, 'Hash', id)),
          for (final (label, value) in bundleFigures(
            context,
            id,
            model.shownRecord,
            contents,
            shownBundleStatus(model),
          ))
            ModernValueRow(label, value),
        ],
      ),
    );
  }
}

/// Bundles that the mainchain votes on and that nobody must ACK.
class _WarningCard extends StatelessWidget {
  final WithdrawalsModel model;

  final BundleWarning warning;

  const _WarningCard({required this.model, required this.warning});

  @override
  Widget build(BuildContext context) {
    final history = model.history;
    return ModernCard(
      key: ValueKey(warning.key),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernText(warning.title, size: 18, bold: true, maxLines: 3),
          const SizedBox(height: 8),
          ModernCardError(warning.text),
          for (final id in warning.ids)
            GestureDetector(
              onSecondaryTapUp: (_) => openRowMenu(context, [
                SailMenuItem(onSelected: () => copyValue(context, 'Hash', id), child: SailText.primary12('Copy Hash')),
              ]),
              child: ModernRow(
                icon: SailSVGAsset.triangleAlert,
                title: shortId(id),
                trailing: ModernText(
                  '${bundleVotes(history.votesOf(id), history.voteThreshold)} ACKs',
                  color: SailTheme.of(context).colors.error,
                ),
                onTap: () async => model.select(id),
              ),
            ),
        ],
      ),
    );
  }
}

/// The bundles that the chain built, or those the mainchain saw for a node that cannot list its own. A tap shows one.
class _HistoryPanel extends StatefulWidget {
  final Future<List<OwnBundleRecord>> Function() read;
  final WithdrawalHistoryProvider history;
  final Future<void> Function(String m6id) onShow;
  final Future<void> Function() close;

  const _HistoryPanel({required this.read, required this.history, required this.onShow, required this.close});

  @override
  State<_HistoryPanel> createState() => _HistoryPanelState();
}

class _HistoryPanelState extends State<_HistoryPanel> {
  late final BundleHistoryModel _history = BundleHistoryModel(widget.read);

  @override
  void dispose() {
    _history.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_history, widget.history]),
    builder: (context, _) {
      if (_history.unlisted) {
        return _mainchain(context);
      }
      final rows = _history.bundles ?? const <OwnBundleRecord>[];
      return ModernPanel(
        key: const ValueKey('bundle_history_panel'),
        title: 'Sidechain Withdrawal History',
        close: widget.close,
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final row = rows[i];
          return ModernRow(
            key: ValueKey('bundle_${row.m6id}'),
            icon: SailSVGAsset.layers,
            title: shortId(row.m6id),
            subtitle: 'Sidechain block ${formatWithThousandSpacers(row.heightCreated)}',
            trailing: ModernAmount(
              explorerAmount(context, row.totalSats),
              ownBundleStatusLabel(row.status),
              chevron: true,
            ),
            onTap: () => widget.onShow(row.m6id),
          );
        },
        children: [
          if (_history.error case final error?) ModernCardError(error),
          if (rows.isEmpty) ModernEmpty(_history.loading ? 'Reading the bundles' : 'No withdrawal bundles yet'),
        ],
      );
    },
  );

  Widget _mainchain(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final rows = mainchainBundleRows(context, widget.history);
    return ModernPanel(
      key: const ValueKey('bundle_history_panel'),
      title: 'Sidechain Withdrawal History',
      close: widget.close,
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        return ModernRow(
          key: ValueKey('bundle_${row.m6id}'),
          icon: row.warning ? SailSVGAsset.triangleAlert : SailSVGAsset.layers,
          iconColor: row.warning ? colors.error : null,
          title: shortId(row.m6id),
          titleColor: row.warning ? colors.error : null,
          subtitle: 'Mainchain block ${formatWithThousandSpacers(row.height)}',
          trailing: ModernAmount(row.amount, row.status, chevron: true),
          onTap: () => widget.onShow(row.m6id),
        );
      },
      children: [
        ModernText(mainchainBundlesNote, size: 14, maxLines: 3, color: colors.textSecondary),
        if (rows.isEmpty) ModernEmpty(noMainchainBundlesText(widget.history)),
      ],
    );
  }
}
