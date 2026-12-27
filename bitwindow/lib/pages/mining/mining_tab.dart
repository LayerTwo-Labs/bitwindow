import 'dart:async';

import 'package:bitwindow/dialogs/mining_settings_dialog.dart';
import 'package:bitwindow/pages/mining/mining_model.dart';
import 'package:bitwindow/pages/mining/mining_parts.dart';
import 'package:bitwindow/widgets/modern_mining.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/stratum/v1/stratum.pb.dart';

class MiningTab extends StatefulWidget {
  const MiningTab({super.key});

  @override
  State<MiningTab> createState() => _MiningTabState();
}

class _MiningTabState extends State<MiningTab> {
  final MiningModel _model = MiningModel();

  StratumProvider get _stratum => _model.stratum;

  @override
  void initState() {
    super.initState();
    _model.addListener(_onChange);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _model.listen(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  void _onChange() => setState(() {});

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      showSailToast(context, '$label copied to clipboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return MiningView(model: _model);
    }
    final status = _stratum.status;
    final key = _model.currentKey;
    final solo = key == soloTargetKey;
    final connected = _model.connected;

    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SailStrip(
          lead: MiningStripLead(
            title: 'Stratum Server',
            subtitle: 'Mining for ASIC miners on your network',
            error: _model.error,
          ),
          stats: _stats(status, solo),
          status: SailStatusPill(
            label: status.running ? 'Running' : 'Stopped',
            tone: status.running ? SailStatusTone.success : SailStatusTone.neutral,
          ),
          actions: [
            status.running
                ? SailButton(
                    label: 'Stop',
                    onPressed: _model.stop,
                  )
                : SailButton(label: 'Start', onPressed: _model.start),
            SailRowMenuButton(
              items: () => [
                SailMenuItem(
                  onSelected: () => unawaited(
                    showThemedDialog(context: context, builder: (context) => const MiningSettingsDialog()),
                  ),
                  child: SailText.primary12('Mining Settings'),
                ),
              ],
            ),
          ],
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: SailColumn(
                    spacing: SailStyleValues.padding12,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (status.running) _hashrateCard(),
                      SailCard(
                        title: 'Miners',
                        error: _model.minerError,
                        child: SailTable(
                          shrinkWrap: true,
                          getRowId: (i) => '${status.miners[i].address}/${status.miners[i].worker}',
                          emptyPlaceholder: 'No miner connected',
                          headerBuilder: (context) => const [
                            SailTableHeaderCell(name: 'Worker'),
                            SailTableHeaderCell(name: 'Address'),
                            SailTableHeaderCell(name: 'Hashrate'),
                            SailTableHeaderCell(name: 'Best Share'),
                            SailTableHeaderCell(name: 'Accepted / Rejected'),
                            SailTableHeaderCell(name: 'Temperature'),
                            SailTableHeaderCell(name: 'Fan'),
                            SailTableHeaderCell(name: 'Power'),
                            SailTableHeaderCell(name: 'Work Mode'),
                            SailTableHeaderCell(name: 'Last Share'),
                          ],
                          rowCount: status.miners.length,
                          rowBuilder: (context, row, selected) => _minerRow(status.miners[row]),
                        ),
                      ),
                      _sharesCard(status),
                      if (solo) _blocksCard(status) else _poolBlocksCard(),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: SailStyleValues.padding12),
              SailSidePanel(
                title: 'Mine To',
                menuItems: connected ? () => _copyItems(status) : null,
                child: SailColumn(
                  spacing: SailStyleValues.padding12,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) => SailCombobox<String>(
                        items: _model.targetItems(),
                        value: key,
                        width: constraints.maxWidth,
                        popoverWidth: 480,
                        popoverAlignment: SailPopoverAlignment.end,
                        searchPlaceholder: 'Search pools',
                        noResultsText: 'No pool found',
                        onChanged: _model.choose,
                      ),
                    ),
                    SailText.secondary13(_model.targetDescription(key)),
                    if (!status.running)
                      _stoppedFields(status)
                    else if (!connected) ...[
                      ..._customFields(),
                      SailButton(label: 'Mine to This Pool', onPressed: _model.switchToCustom),
                    ] else
                      _connectPanel(status),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<SailMenuEntity> _copyItems(GetStratumStatusResponse status) {
    return [
      if (status.poolUrl.isNotEmpty)
        SailMenuItem(
          onSelected: () => unawaited(_copy('Pool Address', status.poolUrl)),
          child: SailText.primary12('Copy Pool Address'),
        ),
      SailMenuItem(
        onSelected: () => unawaited(_copy('Password', 'x')),
        child: SailText.primary12('Copy Password'),
      ),
    ];
  }

  Widget _connectPanel(GetStratumStatusResponse status) {
    return SailDetailGroup(
      children: [
        _field('Pool Address', status.poolUrl.isEmpty ? '—' : status.poolUrl, info: poolAddressInfo),
        _field('Worker', 'Any name'),
        _field('Password', 'x'),
        if (status.target.kind == TargetKind.TARGET_KIND_CUSTOM) _field('Pool Worker', status.target.worker),
        if (_model.currentKey != customTargetKey) _payoutField(status),
      ],
    );
  }

  /// A custom pool pays whatever its own worker name earns, so this address
  /// says nothing there.
  Widget _payoutField(GetStratumStatusResponse status) {
    return _field('Payout Address', status.payoutAddress.isEmpty ? '—' : status.payoutAddress);
  }

  Widget _field(String label, String value, {String? info}) => SailDetailLine(label: label, value: value, info: info);

  Widget _stoppedFields(GetStratumStatusResponse status) {
    if (_model.currentKey == customTargetKey) {
      return SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _customFields(),
      );
    }
    return SailDetailGroup(children: [_payoutField(status)]);
  }

  List<Widget> _customFields() {
    return [
      SailTextField(controller: _model.poolUrl, label: 'Pool Address', hintText: 'stratum+tcp://'),
      SailTextField(controller: _model.worker, label: 'Worker', hintText: 'address.worker'),
      SailTextField(controller: _model.password, label: 'Password', hintText: 'x'),
    ];
  }

  List<Widget> _stats(GetStratumStatusResponse status, bool solo) {
    final miners = status.miners.length;
    final expected = expectedTimeToBlock(status.networkDifficulty, status.hashrate);
    return [
      MiningStat(
        label: 'Hashrate',
        value: formatHashrate(status.hashrate),
        subtitle: '$miners ${miners == 1 ? 'miner' : 'miners'}',
        info: hashrateInfo(
          hashrate: status.hashrate,
          networkHashrate: status.networkHashrate,
          networkDifficulty: status.networkDifficulty,
          formattedHashrate: formatHashrate(status.hashrate),
          formattedNetwork: formatHashrate(status.networkHashrate),
        ),
      ),
      MiningStat(
        label: 'Best Share',
        value: formatDifficulty(status.bestShare),
        subtitle: 'of ${formatDifficulty(status.networkDifficulty)} needed for a block',
        info: bestShareInfo(
          bestShare: status.bestShare,
          won: status.bestShareWon,
          networkDifficulty: status.networkDifficulty,
        ),
      ),
      if (solo) ...[
        MiningStat(
          label: 'Blocks Found',
          value: '${status.blocksFound.length}',
          subtitle: 'since the server started',
          info: blocksFoundInfo,
        ),
        MiningStat(
          label: 'Expected Time to a Block',
          value: expected == null ? '—' : formatLongDuration(expected),
          subtitle: 'at the current hashrate',
          info: expectedTimeInfo,
        ),
      ] else ...[
        MiningStat(
          label: 'Accepted Shares',
          value: '${status.acceptedShares}',
          subtitle: '${status.rejectedShares} rejected',
          info: recentSharesInfo,
        ),
        MiningStat(
          label: 'Pool',
          value: status.poolConnected ? 'Connected' : 'Disconnected',
          valueColor: status.poolConnected ? SailTheme.of(context).colors.success : null,
          subtitle: status.poolHost,
        ),
      ],
    ];
  }

  Widget _hashrateCard() {
    final history = _stratum.history;
    return SailCard(
      title: 'Hashrate',
      error: _model.chartError,
      widgetHeaderEnd: SailToggleGroup<HashrateRange>(
        singleChoice: true,
        values: [_stratum.range],
        items: [for (final (range, label) in hashrateRanges) SailToggleGroupItem(value: range, label: label)],
        onChanged: (values) {
          if (values.isNotEmpty) {
            _model.setRange(values.first);
          }
        },
      ),
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailAreaChart(
            points: [
              for (final point in history.points)
                SailChartPoint(at: point.time.toDateTime().toLocal(), value: point.hashrate),
            ],
            labels: chartLabels(history.points, _stratum.range),
          ),
          SailText.secondary12(
            'peak ${formatHashrate(history.peak)}  ·  now ${formatHashrate(history.current)}',
          ),
        ],
      ),
    );
  }

  Widget _sharesCard(GetStratumStatusResponse status) {
    return SailCard(
      title: 'Recent Shares',
      titleTooltip: recentSharesInfo,
      widgetHeaderEnd: SailText.secondary12(
        'last ${status.recentShares.length} · a block needs ${formatDifficulty(status.networkDifficulty)}',
      ),
      child: SailTable(
        shrinkWrap: true,
        getRowId: (i) => '${status.recentShares[i].hash}/$i',
        emptyPlaceholder: 'No share yet',
        headerBuilder: (context) => const [
          SailTableHeaderCell(name: 'When'),
          SailTableHeaderCell(name: 'Worker'),
          SailTableHeaderCell(name: 'Target'),
          SailTableHeaderCell(name: 'Actual'),
          SailTableHeaderCell(name: 'Share Hash'),
        ],
        rowCount: status.recentShares.length,
        rowBuilder: (context, row, selected) => _shareRow(status.recentShares[row]),
      ),
    );
  }

  List<Widget> _shareRow(AcceptedShare share) {
    return [
      SailTableCell(value: formatAgo(share.time.toDateTime(), DateTime.now())),
      SailTableCell(value: share.worker),
      SailTableCell(value: formatDifficulty(share.target)),
      SailTableCell(value: formatDifficulty(share.actual)),
      SailTableCell(value: share.block ? '${share.hash} · block' : share.hash, copyValue: share.hash),
    ];
  }

  Widget _blocksCard(GetStratumStatusResponse status) {
    return SailCard(
      title: 'Blocks Found',
      child: SailTable(
        shrinkWrap: true,
        getRowId: (i) => status.blocksFound[i].hash,
        emptyPlaceholder: 'No block found',
        headerBuilder: (context) => const [
          SailTableHeaderCell(name: 'Height'),
          SailTableHeaderCell(name: 'Block Hash'),
          SailTableHeaderCell(name: 'Reward'),
          SailTableHeaderCell(name: 'Found By'),
          SailTableHeaderCell(name: 'Time'),
          SailTableHeaderCell(name: 'Status'),
        ],
        rowCount: status.blocksFound.length,
        rowBuilder: (context, row, selected) => _blockRow(status.blocksFound[row]),
      ),
    );
  }

  List<Widget> _blockRow(FoundBlock block) {
    final formatter = GetIt.I.get<FormatterProvider>();
    return [
      SailTableCell(value: '${block.height}'),
      SailTableCell(value: truncateMiddle(block.hash), copyValue: block.hash, monospace: true),
      SailTableCell(value: formatter.formatSats(block.rewardSats.toInt())),
      SailTableCell(value: block.worker),
      SailTableCell(value: formatAgo(block.foundTime.toDateTime(), DateTime.now())),
      SailTableCell(value: block.hasConfirmations() ? blockStatus(block.confirmations) : '—'),
    ];
  }

  Widget _poolBlocksCard() {
    final blocks = _stratum.poolBlocks;
    return SailCard(
      title: 'Blocks the Pool Found',
      subtitle: blocks.unavailable.isEmpty ? null : blocks.unavailable,
      child: SailTable(
        shrinkWrap: true,
        getRowId: (i) => blocks.blocks[i].hash,
        emptyPlaceholder: blocks.unavailable.isEmpty ? 'No block found' : blocks.unavailable,
        headerBuilder: (context) => const [
          SailTableHeaderCell(name: 'Height'),
          SailTableHeaderCell(name: 'Block Hash'),
          SailTableHeaderCell(name: 'Pool Reward'),
          SailTableHeaderCell(name: 'Found By'),
          SailTableHeaderCell(name: 'My Payout'),
          SailTableHeaderCell(name: 'Time'),
          SailTableHeaderCell(name: 'Status'),
        ],
        rowCount: blocks.blocks.length,
        rowBuilder: (context, row, selected) => _poolBlockRow(blocks.blocks[row]),
      ),
    );
  }

  List<Widget> _poolBlockRow(PoolBlock block) {
    final formatter = GetIt.I.get<FormatterProvider>();
    return [
      SailTableCell(value: '${block.height}'),
      SailTableCell(value: truncateMiddle(block.hash), copyValue: block.hash, monospace: true),
      SailTableCell(value: formatter.formatSats(block.rewardSats.toInt())),
      SailTableCell(value: block.mine ? '${block.finder} (you)' : block.finder),
      SailTableCell(value: block.hasMyPayoutSats() ? formatter.formatSats(block.myPayoutSats.toInt()) : '—'),
      SailTableCell(value: block.hasFoundTime() ? formatAgo(block.foundTime.toDateTime(), DateTime.now()) : '—'),
      SailTableCell(value: block.hasConfirmations() ? blockStatus(block.confirmations) : '—'),
    ];
  }

  List<Widget> _minerRow(ConnectedMiner miner) {
    String optional(bool present, String Function() format) => present ? format() : '—';
    final lastShare = miner.hasLastShareTime() ? formatAgo(miner.lastShareTime.toDateTime(), DateTime.now()) : '—';
    return [
      SailTableCell(value: miner.worker),
      SailTableCell(value: miner.address, monospace: true),
      SailTableCell(value: formatHashrate(miner.hashrate)),
      SailTableCell(value: formatDifficulty(miner.bestShare)),
      SailTableCell(value: '${miner.acceptedShares} / ${miner.rejectedShares}'),
      SailTableCell(
        value: optional(miner.hasTemperatureCelsius(), () => '${miner.temperatureCelsius.toStringAsFixed(0)} °C'),
      ),
      SailTableCell(value: optional(miner.hasFanPercent(), () => '${miner.fanPercent.toStringAsFixed(0)}%')),
      SailTableCell(value: optional(miner.hasPowerWatts(), () => '${miner.powerWatts.toStringAsFixed(0)} W')),
      miner.workMode == WorkMode.WORK_MODE_UNSPECIFIED
          ? SailTableCell(value: '—')
          : SailTableCell(
              value: workModeLabel(miner.workMode),
              width: 120,
              child: SailDropdownButton<WorkMode>(
                value: miner.workMode,
                items: [
                  for (final mode in const [WorkMode.WORK_MODE_LOW, WorkMode.WORK_MODE_MID, WorkMode.WORK_MODE_HIGH])
                    SailDropdownItem<WorkMode>(value: mode, label: workModeLabel(mode)),
                ],
                onChanged: (mode) {
                  if (mode == null || mode == miner.workMode) {
                    return;
                  }
                  _model.setWorkMode(miner, mode);
                },
              ),
            ),
      SailTableCell(value: lastShare),
    ];
  }
}
