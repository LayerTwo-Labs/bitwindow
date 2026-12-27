import 'dart:async';

import 'package:bitwindow/dialogs/mining_settings_dialog.dart';
import 'package:bitwindow/pages/mining/mining_model.dart';
import 'package:bitwindow/pages/mining/regtest_mining_tab.dart';
import 'package:bitwindow/providers/regtest_mining_provider.dart';
import 'package:bitwindow/widgets/modern_network_stats.dart' show networkHashrateText;
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/stratum/v1/stratum.pb.dart';

const String _none = '—';

String _agoOrNone(bool known, DateTime Function() time) => known ? formatAgo(time(), DateTime.now()) : _none;

/// A value with an explanation, which a tap opens.
class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final String info;

  const _InfoRow(this.label, this.value, this.info);

  @override
  Widget build(BuildContext context) {
    final grey = SailTheme.of(context).colors.textSecondary;
    return SailTappable(
      onTap: () => _openInfo(context, label, value, info),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            ModernText(label, color: grey),
            const SizedBox(width: 6),
            SailSVG.fromAsset(SailSVGAsset.info, width: 14, height: 14, color: grey),
            const SizedBox(width: 16),
            Expanded(child: ModernText(value, align: TextAlign.end)),
          ],
        ),
      ),
    );
  }
}

Future<void> _openInfo(BuildContext context, String title, String value, String info) => ModernColumns.step(
  context,
  id: 'info_$title',
  (context, close) => ModernPanel(
    title: title,
    close: close,
    children: [
      ModernBigValue(value),
      ModernText(info, maxLines: 12),
    ],
  ),
);

/// The Mining page of eCash: the hashrate, the session, the miners and the stratum server.
class MiningView extends StatefulWidget {
  final MiningModel model;

  const MiningView({super.key, required this.model});

  @override
  State<MiningView> createState() => _MiningViewState();
}

class _MiningViewState extends State<MiningView> {
  /// Stands inside the page, so that a panel opens beside it.
  final GlobalKey _page = GlobalKey();

  MiningModel get _model => widget.model;

  @override
  void initState() {
    super.initState();
    _openRequestedPool();
  }

  @override
  void didUpdateWidget(MiningView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _openRequestedPool();
  }

  /// Opens the form of a custom pool that another page asked for.
  void _openRequestedPool() {
    if (!_model.customRequested) {
      return;
    }
    _model.customRequested = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_page.currentContext case final context?) {
        unawaited(openCustomPool(context, _model));
      }
    });
  }

  List<SailMenuEntity> _menu(BuildContext context) => [
    for (final (range, label) in hashrateRanges)
      SailMenuItem(
        onSelected: () => unawaited(_model.setRange(range)),
        child: SailText.primary12('Hashrate of $label', bold: range == _model.stratum.range),
      ),
    const SailMenuItemDivider(),
    SailMenuItem(
      onSelected: () => unawaited(_openSettings(context)),
      child: SailText.primary12('Mining Settings'),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final status = _model.status;
    final solo = targetKey(status.target) == soloTargetKey;
    final poolBlocks = _model.stratum.poolBlocks;
    return ModernToolPage(
      title: 'Mining',
      menuItems: _menu,
      side: _StratumCard(model: _model),
      children: (context) => [
        LayoutBuilder(
          key: _page,
          builder: (context, _) {
            final columns = context.findAncestorStateOfType<ModernColumnsState>()!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: modernGap,
              children: [
                if (columns.oneColumn) _StratumRow(model: _model),
                _HashrateCard(model: _model),
              ],
            );
          },
        ),
        _SessionCard(status: status, solo: solo),
        ModernListSliver(
          title: 'Miners',
          error: _model.minerError,
          emptyText: 'No miner connected',
          itemCount: status.miners.length,
          itemBuilder: (context, i) => _MinerRow(model: _model, miner: status.miners[i]),
        ),
        ModernListSliver(
          title: 'Recent Shares',
          emptyText: 'No share yet',
          itemCount: status.recentShares.length,
          itemBuilder: (context, i) => _ShareRow(share: status.recentShares[i]),
        ),
        if (solo)
          ModernListSliver(
            title: 'Blocks Found',
            emptyText: 'No block found',
            itemCount: status.blocksFound.length,
            itemBuilder: (context, i) => _BlockRow.found(status.blocksFound[i]),
          )
        else
          ModernListSliver(
            title: 'Blocks the Pool Found',
            top: poolBlocks.unavailable.isEmpty || poolBlocks.blocks.isEmpty
                ? null
                : ModernText(
                    poolBlocks.unavailable,
                    size: 14,
                    maxLines: 3,
                    color: SailTheme.of(context).colors.textSecondary,
                  ),
            emptyText: poolBlocks.unavailable.isEmpty ? 'No block found' : poolBlocks.unavailable,
            itemCount: poolBlocks.blocks.length,
            itemBuilder: (context, i) => _BlockRow.ofPool(poolBlocks.blocks[i]),
          ),
      ],
    );
  }
}

/// The hashrate now, and its bars while the server runs.
class _HashrateCard extends StatelessWidget {
  final MiningModel model;

  const _HashrateCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final status = model.status;
    final history = model.stratum.history;
    final miners = status.miners.length;
    final hashrate = formatHashrate(status.hashrate);
    return ModernCard(
      title: 'Hashrate',
      trailing: ModernRoundButton(
        key: const ValueKey('hashrate_info'),
        icon: SailSVGAsset.info,
        tooltip: 'About the Hashrate',
        size: 32,
        iconSize: 16,
        onCard: true,
        onTap: () => _openInfo(
          context,
          'Hashrate',
          hashrate,
          hashrateInfo(
            hashrate: status.hashrate,
            networkHashrate: status.networkHashrate,
            networkDifficulty: status.networkDifficulty,
            formattedHashrate: hashrate,
            formattedNetwork: networkHashrateText(status.networkHashrate),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernBigValue(
            hashrate,
            detail: [
              '$miners ${miners == 1 ? 'miner' : 'miners'}',
              if (status.running && history.peak > 0) 'peak ${formatHashrate(history.peak)}',
            ].join(' · '),
          ),
          if (model.chartError case final error?) ModernCardError(error),
          if (status.running && history.points.isNotEmpty)
            ModernBars(
              bars: [
                for (final group in barGroups(history.points))
                  ModernBar(
                    group.map((point) => point.hashrate).average,
                    '${formatTime(group.last.time.toDateTime())} · '
                    '${formatHashrate(group.map((point) => point.hashrate).average)}',
                  ),
              ],
              labels: chartLabels(history.points, model.stratum.range),
            ),
        ],
      ),
    );
  }
}

/// The best share, the blocks or the pool, and the shares since the server started.
class _SessionCard extends StatelessWidget {
  final GetStratumStatusResponse status;
  final bool solo;

  const _SessionCard({required this.status, required this.solo});

  @override
  Widget build(BuildContext context) {
    final expected = expectedTimeToBlock(status.networkDifficulty, status.hashrate);
    return ModernCard(
      title: 'This Session',
      child: Column(
        children: [
          _InfoRow(
            'Best Share',
            '${formatDifficulty(status.bestShare)} of ${formatDifficulty(status.networkDifficulty)}',
            bestShareInfo(
              bestShare: status.bestShare,
              won: status.bestShareWon,
              networkDifficulty: status.networkDifficulty,
            ),
          ),
          if (solo) ...[
            _InfoRow('Blocks Found', '${status.blocksFound.length}', blocksFoundInfo),
            _InfoRow(
              'Expected Time to a Block',
              expected == null ? _none : formatLongDuration(expected),
              expectedTimeInfo,
            ),
          ] else
            ModernSumRow(
              'Pool',
              [status.poolConnected ? 'Connected' : 'Disconnected', ?status.poolHost.nullIfEmpty].join(' · '),
            ),
          _InfoRow('Accepted Shares', formatWithThousandSpacers(status.acceptedShares), recentSharesInfo),
          ModernSumRow('Rejected Shares', formatWithThousandSpacers(status.rejectedShares)),
        ],
      ),
    );
  }
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

class _MinerRow extends StatelessWidget {
  final MiningModel model;
  final ConnectedMiner miner;

  const _MinerRow({required this.model, required this.miner});

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('miner_${miner.address}/${miner.worker}'),
    icon: SailSVGAsset.iconConnectionStatus,
    title: miner.worker,
    subtitle: miner.hasLastShareTime()
        ? 'Connected · ${formatTime(miner.lastShareTime.toDateTime())}'
        : 'Connected · No share yet',
    trailing: ModernAmount(formatHashrate(miner.hashrate), miner.address, chevron: true),
    onTap: () => ModernColumns.show(
      context,
      id: 'miner_${miner.address}/${miner.worker}',
      phonePage: true,
      (context, close) => MinerPanel(model: model, address: miner.address, worker: miner.worker, close: close),
    ),
  );
}

/// One miner: its numbers and its work mode.
class MinerPanel extends StatelessWidget {
  static const _modes = {
    WorkMode.WORK_MODE_LOW: SailSVGAsset.arrowDown,
    WorkMode.WORK_MODE_MID: SailSVGAsset.minus,
    WorkMode.WORK_MODE_HIGH: SailSVGAsset.arrowUp,
  };

  final MiningModel model;
  final String address;
  final String worker;
  final Future<void> Function() close;

  const MinerPanel({
    super.key,
    required this.model,
    required this.address,
    required this.worker,
    required this.close,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final miner = model.status.miners.firstWhereOrNull(
        (miner) => miner.address == address && miner.worker == worker,
      );
      if (miner == null) {
        return ModernPanel(title: worker, close: close, children: const [ModernEmpty('This miner is not connected')]);
      }
      return ModernPanel(
        key: const ValueKey('miner_panel'),
        title: miner.worker,
        close: close,
        children: [
          ModernBigValue(
            formatHashrate(miner.hashrate),
            detail: _lastShare(miner),
          ),
          ModernValueRow('Address', miner.address, onTap: () => copyValue(context, 'Address', miner.address)),
          ModernValueRow('Best Share', formatDifficulty(miner.bestShare)),
          ModernValueRow(
            'Accepted / Rejected',
            '${formatWithThousandSpacers(miner.acceptedShares)} / ${formatWithThousandSpacers(miner.rejectedShares)}',
          ),
          ModernValueRow(
            'Temperature',
            miner.hasTemperatureCelsius() ? '${miner.temperatureCelsius.toStringAsFixed(0)} °C' : _none,
          ),
          ModernValueRow('Fan', miner.hasFanPercent() ? '${miner.fanPercent.toStringAsFixed(0)}%' : _none),
          ModernValueRow(
            'Power',
            miner.hasPowerWatts() ? '${formatWithThousandSpacers(miner.powerWatts.round())} W' : _none,
          ),
          if (miner.workMode != WorkMode.WORK_MODE_UNSPECIFIED) ...[
            const ModernGroupTitle('Work Mode'),
            if (model.minerError case final error?) ModernFormError(error),
            for (final MapEntry(key: mode, value: icon) in _modes.entries)
              ModernChoiceRow(
                key: ValueKey('mode_${workModeLabel(mode)}'),
                icon: icon,
                title: workModeLabel(mode),
                selected: mode == miner.workMode,
                onTap: () async => mode == miner.workMode ? null : await model.setWorkMode(miner, mode),
              ),
          ],
        ],
      );
    },
  );

  static String _lastShare(ConnectedMiner miner) => miner.hasLastShareTime()
      ? 'Last share ${formatAgo(miner.lastShareTime.toDateTime(), DateTime.now())}'
      : 'No share yet';
}

class _ShareRow extends StatelessWidget {
  final AcceptedShare share;

  const _ShareRow({required this.share});

  @override
  Widget build(BuildContext context) {
    final time = share.time.toDateTime();
    return ModernRow(
      icon: share.block ? SailSVGAsset.pickaxe : SailSVGAsset.check,
      title: share.worker,
      subtitle: [formatAgo(time, DateTime.now()), if (share.block) 'block'].join(' · '),
      trailing: ModernAmount(formatDifficulty(share.actual), 'of ${formatDifficulty(share.target)}', chevron: true),
      onTap: () => ModernColumns.show(
        context,
        id: 'share_${share.hash}',
        (context, close) => ModernPanel(
          title: 'Share',
          close: close,
          children: [
            ModernBigValue(formatDifficulty(share.actual), detail: share.block ? 'Block Found' : share.worker),
            ModernValueRow('Target', formatDifficulty(share.target)),
            ModernValueRow('Time', formatTime(time)),
            if (share.block) ModernValueRow('Worker', share.worker),
            ModernValueRow(
              'Share Hash',
              truncateMiddle(share.hash),
              onTap: () => copyValue(context, 'Share hash', share.hash),
            ),
          ],
        ),
      ),
    );
  }
}

/// A block that a miner of the user or of the pool found.
class _BlockRow extends StatelessWidget {
  final int height;
  final String hash;
  final int sats;
  final String finder;

  /// Null for a block with no known payout to the user.
  final int? payout;
  final bool ofPool;
  final String age;
  final String status;

  _BlockRow.found(FoundBlock block)
    : height = block.height,
      hash = block.hash,
      sats = block.rewardSats.toInt(),
      finder = block.worker,
      payout = null,
      ofPool = false,
      age = formatAgo(block.foundTime.toDateTime(), DateTime.now()),
      status = block.hasConfirmations() ? blockStatus(block.confirmations) : _none;

  _BlockRow.ofPool(PoolBlock block)
    : height = block.height,
      hash = block.hash,
      sats = block.rewardSats.toInt(),
      finder = block.mine ? '${block.finder} (you)' : block.finder,
      payout = block.hasMyPayoutSats() ? block.myPayoutSats.toInt() : null,
      ofPool = true,
      age = _agoOrNone(block.hasFoundTime(), () => block.foundTime.toDateTime()),
      status = block.hasConfirmations() ? blockStatus(block.confirmations) : _none;

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    return ModernRow(
      icon: SailSVGAsset.layers,
      title: formatWithThousandSpacers(height),
      subtitle: '$status · $age',
      trailing: ModernAmount(formatter.formatSats(sats), finder, chevron: true),
      onTap: () => ModernColumns.show(
        context,
        id: 'found_$hash',
        (context, close) => ModernPanel(
          title: 'Block ${formatWithThousandSpacers(height)}',
          close: close,
          children: [
            ModernBigValue(formatter.formatSats(sats), detail: ofPool ? 'Pool Reward' : 'Reward'),
            ModernValueRow('Block Hash', truncateMiddle(hash), onTap: () => copyValue(context, 'Block hash', hash)),
            ModernValueRow('Found By', finder),
            if (ofPool) ModernValueRow('My Payout', payout == null ? _none : formatter.formatSats(payout!)),
            ModernValueRow('Time', age),
            ModernValueRow('Status', status),
          ],
        ),
      ),
    );
  }
}

/// The row that opens the stratum server where the page has one column.
class _StratumRow extends StatelessWidget {
  final MiningModel model;

  const _StratumRow({required this.model});

  @override
  Widget build(BuildContext context) => ModernCard(
    child: ModernRow(
      key: const ValueKey('stratum_open'),
      icon: SailSVGAsset.pickaxe,
      title: 'Stratum Server',
      subtitle: model.error,
      trailing: ModernAmount(model.status.running ? 'Running' : 'Stopped', '', chevron: true),
      onTap: () => ModernColumns.step(
        context,
        id: 'stratum',
        phonePage: true,
        (context, close) => ListenableBuilder(
          listenable: model,
          builder: (context, _) => ModernPanel(
            key: const ValueKey('stratum_panel'),
            title: 'Stratum Server',
            close: close,
            menuItems: () => _stratumMenu(context, model),
            footer: _StratumButton(model: model),
            children: [_StratumBody(model: model)],
          ),
        ),
      ),
    ),
  );
}

/// The stratum server in the right column.
class _StratumCard extends StatelessWidget {
  final MiningModel model;

  const _StratumCard({required this.model});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'Stratum Server',
    trailing: Builder(
      builder: (context) => ModernRoundButton(
        key: const ValueKey('stratum_menu'),
        icon: SailSVGAsset.ellipsis,
        tooltip: 'More Actions',
        onCard: true,
        onTap: () => openRowMenu(context, _stratumMenu(context, model)),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StratumBody(model: model),
        const SizedBox(height: modernGap),
        _StratumButton(model: model),
      ],
    ),
  );
}

List<SailMenuEntity> _stratumMenu(BuildContext context, MiningModel model) {
  final address = model.status.poolUrl;
  return [
    if (model.connected && address.isNotEmpty)
      SailMenuItem(
        onSelected: () => unawaited(copyValue(context, 'Pool address', address)),
        child: SailText.primary12('Copy Pool Address'),
      ),
    if (model.connected)
      SailMenuItem(
        onSelected: () => unawaited(copyValue(context, 'Password', 'x')),
        child: SailText.primary12('Copy Password'),
      ),
    SailMenuItem(
      onSelected: () => unawaited(_openSettings(context)),
      child: SailText.primary12('Mining Settings'),
    ),
  ];
}

class _StratumButton extends StatelessWidget {
  final MiningModel model;

  const _StratumButton({required this.model});

  @override
  Widget build(BuildContext context) => model.status.running
      ? ModernButton('Stop', secondary: true, onPressed: model.stop)
      : ModernButton('Start', onPressed: model.start);
}

/// The state of the server, the target of its work, and how a miner connects.
class _StratumBody extends StatelessWidget {
  final MiningModel model;

  const _StratumBody({required this.model});

  @override
  Widget build(BuildContext context) {
    final status = model.status;
    final key = targetKey(status.target);
    final items = model.targetItems();
    final pools = items.where((item) => item.section == 'Pools').toList();
    final pool = pools.firstWhereOrNull((item) => item.value == key);
    final custom = key == customTargetKey;
    final payout = status.payoutAddress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (model.error case final error?) ModernFormError(error),
        ModernFactRow(
          icon: status.running ? SailSVGAsset.check : SailSVGAsset.stop,
          title: status.running ? 'Running' : 'Stopped',
          subtitle: 'For ASIC miners on your network',
        ),
        const ModernGroupTitle('Mine To'),
        ModernChoiceRow(
          key: const ValueKey('target_solo'),
          icon: SailSVGAsset.layers,
          title: 'Solo, Your Node',
          subtitle: 'No fee',
          selected: key == soloTargetKey,
          onTap: () => model.choose(soloTargetKey),
        ),
        if (pools.isNotEmpty)
          ModernRow(
            key: const ValueKey('target_pools'),
            icon: SailSVGAsset.boxes,
            title: pool?.label ?? 'Pools',
            subtitle: pool == null ? 'Smaller payouts more often' : pool.trailing.join(' · '),
            trailing: pool == null ? null : const _Selected(),
            onTap: () => ModernColumns.step(
              context,
              id: 'pools',
              phonePage: true,
              (context, close) => PoolChoicePanel(model: model, close: close),
            ),
          ),
        ModernRow(
          key: const ValueKey('target_custom'),
          icon: SailSVGAsset.share,
          title: 'Custom Pool',
          subtitle: status.target.url.isNotEmpty ? status.target.url : 'Address, worker and password',
          trailing: custom ? const _Selected() : null,
          onTap: () async {
            await model.choose(customTargetKey);
            if (context.mounted) {
              await openCustomPool(context, model);
            }
          },
        ),
        if (status.running) ...[
          const ModernGroupTitle('Connect a Miner'),
          ModernText(poolAddressInfo, size: 14, maxLines: 2, color: SailTheme.of(context).colors.textSecondary),
          ModernValueRow(
            'Pool Address',
            status.poolUrl.isEmpty ? _none : status.poolUrl,
            onTap: status.poolUrl.isEmpty ? null : () => copyValue(context, 'Pool address', status.poolUrl),
          ),
          const ModernValueRow('Worker', 'Any name'),
          ModernValueRow('Password', 'x', onTap: () => copyValue(context, 'Password', 'x')),
          if (custom) ModernValueRow('Pool Worker', status.target.worker),
        ],
        // A custom pool pays what its own worker name earns, so this address says nothing there.
        if (!custom)
          ModernValueRow(
            'Payout Address',
            payout.isEmpty ? _none : truncateMiddle(payout),
            onTap: payout.isEmpty ? null : () => copyValue(context, 'Payout address', payout),
          ),
      ],
    );
  }
}

/// The check and the chevron of a row that is selected and opens a panel.
class _Selected extends StatelessWidget {
  const _Selected();

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        SailSVG.fromAsset(SailSVGAsset.check, width: 16, height: 16, color: colors.text),
        SailSVG.fromAsset(SailSVGAsset.chevronRight, width: 16, height: 16, color: colors.textSecondary),
      ],
    );
  }
}

/// The pools that the work can go to, with a search.
class PoolChoicePanel extends StatefulWidget {
  final MiningModel model;
  final Future<void> Function() close;

  const PoolChoicePanel({super.key, required this.model, required this.close});

  @override
  State<PoolChoicePanel> createState() => _PoolChoicePanelState();
}

class _PoolChoicePanelState extends State<PoolChoicePanel> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _choose(String key) async {
    await widget.close();
    await widget.model.choose(key);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.model, _query]),
    builder: (context, _) {
      final query = _query.text.trim().toLowerCase();
      final pools = [
        for (final item in widget.model.targetItems())
          if (item.section == 'Pools' && (item.searchValue ?? item.label).toLowerCase().contains(query)) item,
      ];
      return ModernPanel(
        key: const ValueKey('pool_choice_panel'),
        title: 'Pools',
        close: widget.close,
        itemCount: pools.length,
        itemBuilder: (context, i) => ModernChoiceRow(
          key: ValueKey(pools[i].value),
          icon: SailSVGAsset.boxes,
          title: pools[i].label,
          subtitle: pools[i].trailing.join(' · '),
          selected: pools[i].value == widget.model.currentKey,
          onTap: () => _choose(pools[i].value),
        ),
        children: [
          ModernText(
            widget.model.targetDescription(''),
            size: 14,
            maxLines: 3,
            color: SailTheme.of(context).colors.textSecondary,
          ),
          const SizedBox(height: 12),
          ModernField(controller: _query, hint: 'Search pools'),
          const SizedBox(height: 8),
          if (pools.isEmpty) const ModernEmpty('No pool found'),
        ],
      );
    },
  );
}

/// Shows the form of a custom pool.
Future<void> openCustomPool(BuildContext context, MiningModel model) => ModernColumns.step(
  context,
  id: 'custom_pool',
  toggle: false,
  phonePage: true,
  (context, close) => CustomPoolPanel(model: model, close: close),
);

/// The form that sends the work to a pool that the user types in.
class CustomPoolPanel extends StatefulWidget {
  final MiningModel model;
  final Future<void> Function() close;

  const CustomPoolPanel({super.key, required this.model, required this.close});

  @override
  State<CustomPoolPanel> createState() => _CustomPoolPanelState();
}

class _CustomPoolPanelState extends State<CustomPoolPanel> {
  bool _saving = false;

  @override
  void dispose() {
    // The parent page can build in this frame, so the choice goes after it.
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.model.dropDraft());
    super.dispose();
  }

  Future<void> _mine() async {
    setState(() => _saving = true);
    final done = await widget.model.switchToCustom();
    if (!mounted) {
      return;
    }
    setState(() => _saving = false);
    if (done) {
      await widget.close();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) => ModernPanel(
      key: const ValueKey('custom_pool_panel'),
      title: 'Custom Pool',
      close: widget.close,
      locked: _saving,
      footer: ModernButton('Mine to This Pool', loading: _saving, onPressed: _mine),
      children: [
        ModernText(
          widget.model.targetDescription(customTargetKey),
          size: 14,
          maxLines: 3,
          color: SailTheme.of(context).colors.textSecondary,
        ),
        const SizedBox(height: 12),
        ModernFields(
          children: [
            ModernField(controller: widget.model.poolUrl, label: 'Pool Address', hint: 'stratum+tcp://'),
            ModernField(controller: widget.model.worker, label: 'Worker', hint: 'address.worker'),
            ModernField(controller: widget.model.password, label: 'Password', hint: 'x'),
          ],
        ),
        if (widget.model.serverError case final error?) ModernFormError(error),
      ],
    ),
  );
}

Future<void> _openSettings(BuildContext context) => ModernColumns.step(
  context,
  id: 'mining_settings',
  phonePage: true,
  (context, close) => MiningSettingsPanel(close: close),
);

/// The settings of the stratum server.
class MiningSettingsPanel extends StatefulWidget {
  final Future<void> Function() close;

  const MiningSettingsPanel({super.key, required this.close});

  @override
  State<MiningSettingsPanel> createState() => _MiningSettingsPanelState();
}

class _MiningSettingsPanelState extends State<MiningSettingsPanel> {
  final MiningSettingsForm _form = MiningSettingsForm();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await _form.save();
    if (!mounted) {
      return;
    }
    setState(() {
      _saving = false;
      _error = error;
    });
    if (error == null) {
      await widget.close();
    }
  }

  @override
  Widget build(BuildContext context) => ModernPanel(
    key: const ValueKey('mining_settings_panel'),
    title: 'Mining Settings',
    close: widget.close,
    locked: _saving,
    footer: ModernButton('Save', loading: _saving, onPressed: _save),
    children: [
      ModernFields(
        children: [
          ModernField(
            controller: _form.port,
            label: 'Port',
            hint: '3333',
            keyboardType: TextInputType.number,
          ),
          ModernField(
            controller: _form.minDifficulty,
            label: 'Minimum Difficulty',
            hint: '8192',
            keyboardType: TextInputType.number,
          ),
          ModernField(
            controller: _form.threads,
            label: 'CPU Threads',
            hint: '4',
            keyboardType: TextInputType.number,
          ),
        ],
      ),
      ModernSwitchRow(
        key: const ValueKey('settings_cpu'),
        icon: SailSVGAsset.pickaxe,
        title: 'Mine with This Computer',
        value: _form.cpuMining,
        onChanged: (next) => setState(() => _form.cpuMining = next),
      ),
      ModernSwitchRow(
        key: const ValueKey('settings_keep'),
        icon: SailSVGAsset.clock,
        title: 'Keep Mining When BitWindow Closes',
        value: _form.keepMining,
        onChanged: (next) => setState(() => _form.keepMining = next),
      ),
      if (_error case final error?) ModernFormError(error),
    ],
  );
}

/// The Mining page on regtest, where the user is the only miner.
class RegtestMiningView extends StatefulWidget {
  const RegtestMiningView({super.key});

  @override
  State<RegtestMiningView> createState() => _RegtestMiningViewState();
}

class _RegtestMiningViewState extends State<RegtestMiningView> {
  /// Survives the page, so a request to point at the automatic blocks opens the panel one time.
  static int _shown = 0;

  final GlobalKey _page = GlobalKey();

  RegtestMiningProvider get _miner => GetIt.I.get<RegtestMiningProvider>();

  @override
  void initState() {
    super.initState();
    _miner.addListener(_onMiner);
    _onMiner();
  }

  @override
  void dispose() {
    _miner.removeListener(_onMiner);
    super.dispose();
  }

  void _onMiner() {
    if (_miner.autoMinePointed <= _shown) {
      return;
    }
    _shown = _miner.autoMinePointed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_page.currentContext case final context?) {
        unawaited(_openAutoMine(context));
      }
    });
  }

  Future<void> _openAutoMine(BuildContext context) => ModernColumns.show(
    context,
    id: 'auto_mine',
    toggle: false,
    (context, close) => AutoMinePanel(close: close),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _miner,
    builder: (context, _) {
      final miner = _miner;
      return ModernToolPage(
        title: 'Mining',
        children: (context) => [
          ModernCard(
            key: _page,
            title: 'Regtest Mining',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ModernBigValue(formatWithThousandSpacers(miner.blocksFound), detail: 'Blocks Found'),
                const ModernNote('You are in regtest mode, so you are the only miner.'),
                ModernRow(
                  key: const ValueKey('auto_mine'),
                  icon: SailSVGAsset.refreshCw,
                  title: 'Find a Block Automatically',
                  subtitle: 'Every ${miner.intervalSeconds} ${miner.intervalSeconds == 1 ? 'second' : 'seconds'}',
                  trailing: ModernAmount(miner.autoMine ? 'On' : 'Off', '', chevron: true),
                  onTap: () => _openAutoMine(context),
                ),
                if (!miner.ready) const ModernEmpty('Waiting for the enforcer'),
                if (miner.error case final error?) ModernFormError(error),
                const SizedBox(height: 8),
                ModernButton(
                  'Find Next Block',
                  loading: miner.mining,
                  onPressed: miner.ready ? miner.mineOne : null,
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// The switch and the interval of the automatic blocks.
class AutoMinePanel extends StatefulWidget {
  final Future<void> Function() close;

  const AutoMinePanel({super.key, required this.close});

  @override
  State<AutoMinePanel> createState() => _AutoMinePanelState();
}

class _AutoMinePanelState extends State<AutoMinePanel> {
  final RegtestMiningProvider _miner = GetIt.I.get<RegtestMiningProvider>();
  late final AutoMineInterval _interval = AutoMineInterval(_miner);
  late int _seconds;

  @override
  void initState() {
    super.initState();
    _seconds = _miner.intervalSeconds;
    _miner.addListener(_onMiner);
  }

  /// Another part of the app, such as a script, can set the interval while the panel is open.
  void _onMiner() {
    if (_miner.intervalSeconds != _seconds) {
      _seconds = _miner.intervalSeconds;
      _interval.show();
    }
  }

  @override
  void dispose() {
    _miner.removeListener(_onMiner);
    if (_interval.waiting case final seconds?) {
      // The page of the miner can build in this frame, so the change goes after it.
      WidgetsBinding.instance.addPostFrameCallback((_) => _miner.setInterval(seconds));
    }
    _interval.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _miner,
    builder: (context, _) => ModernPanel(
      key: const ValueKey('auto_mine_panel'),
      title: 'Automatic Blocks',
      close: widget.close,
      children: [
        ModernSwitchRow(
          key: const ValueKey('auto_mine_switch'),
          icon: SailSVGAsset.refreshCw,
          title: 'Find a Block Automatically',
          value: _miner.autoMine,
          onChanged: (on) {
            _interval.apply();
            _miner.setAutoMine(on);
          },
        ),
        const SizedBox(height: 8),
        ModernField(
          controller: _interval.text,
          label: 'Seconds Between Two Blocks',
          hint: '60',
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: _interval.changed,
          onSubmitted: (_) {
            _interval.apply();
            _interval.show();
          },
        ),
      ],
    ),
  );
}
