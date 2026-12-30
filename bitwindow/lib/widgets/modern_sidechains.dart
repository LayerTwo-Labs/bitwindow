import 'dart:async';

import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/pages/sidechains/withdrawals_tab.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/sidechains/hosted_chains.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_move.dart';
import 'package:bitwindow/widgets/open_tool.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart' hide SidechainStatus;

/// The icon of the chain in [slot].
SailSVGAsset slotIcon(int slot) => chainRailIcon(Sidechain.fromSlot(slot)?.type ?? BinaryType.BINARY_TYPE_UNSPECIFIED);

/// A row with the chain of a panel. A tap selects another chain.
class ChainSelectRow extends StatelessWidget {
  final int slot;
  final String detail;
  final ValueChanged<int> onChanged;

  const ChainSelectRow({super.key, required this.slot, required this.detail, required this.onChanged});

  @override
  Widget build(BuildContext context) => Builder(
    builder: (context) => ModernRow(
      key: const ValueKey('panel_chain'),
      icon: slotIcon(slot),
      iconColor: slotColor(context, slot),
      title: chainName(slot),
      subtitle: detail,
      onTap: () => openRowMenu(context, [
        for (final chain in moveChains())
          SailMenuItem(onSelected: () => onChanged(chain.slot), child: SailText.primary13(chain.name)),
      ]),
    ),
  );
}

/// Opens the withdrawal bundles of [slot], or of the first chain. [m6id] opens one bundle. A [toggle] closes them when
/// they are open.
Future<void> showBundles(BuildContext context, {int? slot, String? m6id, bool toggle = true}) => ModernColumns.show(
  context,
  id: 'bundles:${slot ?? ''}:${m6id ?? ''}',
  toggle: toggle,
  phonePage: true,
  (context, close) => BundlesPanel(slot: slot, m6id: m6id, close: close),
);

/// The withdrawal bundles of one sidechain, with their votes.
class BundlesPanel extends StatefulWidget {
  final int? slot;
  final String? m6id;
  final Future<void> Function() close;

  const BundlesPanel({super.key, this.slot, this.m6id, required this.close});

  @override
  State<BundlesPanel> createState() => _BundlesPanelState();
}

class _BundlesPanelState extends State<BundlesPanel> {
  late int? _slot = widget.slot;

  @override
  Widget build(BuildContext context) {
    final hosted = GetIt.I.isRegistered<HostedChains>() ? GetIt.I.get<HostedChains>() : null;
    return ListenableBuilder(
      listenable: Listenable.merge([GetIt.I.get<SidechainProvider>(), GetIt.I.get<FormatterProvider>(), ?hosted]),
      builder: (context, _) {
        final slot = _slot ??= moveChains().firstOrNull?.slot;
        if (slot == null) {
          return ModernPanel(
            title: 'Withdrawal Explorer',
            close: widget.close,
            children: const [ModernEmpty('No sidechains are active yet')],
          );
        }
        final history = withdrawalHistoryFor(slot);
        return ListenableBuilder(
          listenable: history,
          builder: (context, _) => ModernPanelStack(
            home: (context) => _bundles(context, slot, history),
            first: switch (widget.m6id) {
              final id? => (context) => _BundlePanel(slot: slot, m6id: id, close: widget.close),
              null => null,
            },
          ),
        );
      },
    );
  }

  Widget _bundles(BuildContext context, int slot, WithdrawalHistoryProvider history) {
    final rows = _rowsOf(slot, history);
    void open(String id) => ModernPanelStack.of(context).push(
      (context) => _BundlePanel(slot: slot, m6id: id, close: widget.close),
    );
    return ModernPanel(
      title: 'Withdrawal Explorer',
      close: widget.close,
      footer: _bundleButtons(context, slot, widget.close, ack: rows.isNotEmpty),
      children: [
        ChainSelectRow(slot: slot, detail: 'Withdrawal bundles', onChanged: (slot) => setState(() => _slot = slot)),
        for (final warning in bundleWarnings(history)) _WarningCard(warning: warning, onSelect: open),
        const SizedBox(height: 8),
        if (rows.isEmpty) ModernEmpty('No withdrawal bundles for ${chainName(slot)} yet.'),
        for (final row in rows)
          ModernRow(
            key: ValueKey('bundle_${row.bundle.m6id}'),
            icon: _statusIcon(row, history),
            iconColor: _warningOf(row, history) != null ? SailTheme.of(context).colors.error : null,
            accent: row.bundle.status == 'pending' && _warningOf(row, history) == null,
            title: _statusText(row, history),
            titleColor: _warningOf(row, history) != null ? SailTheme.of(context).colors.error : null,
            subtitle:
                '${shortId(txidOrder(row.bundle.m6id))} · block ${formatWithThousandSpacers(row.bundle.blockHeight)}',
            trailing: switch (_acks(row, knownVotes(history, row.bundle.m6id), history.voteThreshold)) {
              final acks? => ModernAmount(acks, 'ACKs'),
              null => null,
            },
            onTap: () async => open(row.bundle.m6id),
          ),
        if (history.error case final error?) ModernCardError(error),
        const SizedBox(height: 12),
        ModernText(
          withdrawalsHelp,
          size: 14,
          maxLines: 8,
          color: SailTheme.of(context).colors.textSecondary,
        ),
      ],
    );
  }
}

String? _ackCount(int? votes, int threshold) => votes == null || threshold <= 0
    ? null
    : '${formatWithThousandSpacers(votes)} of ${formatWithThousandSpacers(threshold)}';

/// The ACKs of [row] while it is pending, such as "1 506 of 6 048".
String? _acks(WithdrawalRow row, int? votes, int threshold) =>
    row.bundle.status == 'pending' ? _ackCount(votes, threshold) : null;

/// [blocks] of [row] while it is pending, with digit groups.
String _blocks(WithdrawalRow row, int blocks) =>
    row.bundle.status == 'pending' ? formatWithThousandSpacers(blocks) : '-';

List<WithdrawalRow> _rowsOf(int slot, WithdrawalHistoryProvider history) => [
  for (final bundle in sortWithdrawals(
    GetIt.I.get<SidechainProvider>().sidechains.elementAtOrNull(slot)?.withdrawals ?? const [],
  ))
    withdrawalRow(bundle, votes: knownVotes(history, bundle.m6id), threshold: history.voteThreshold),
];

/// The word for a pending bundle that nobody must ACK, or null.
String? _warningOf(WithdrawalRow row, WithdrawalHistoryProvider history) => row.bundle.status != 'pending'
    ? null
    : history.isAttack(row.bundle.m6id)
    ? 'Attack'
    : history.isAbandoned(row.bundle.m6id)
    ? 'Dropped'
    : null;

String _statusText(WithdrawalRow row, WithdrawalHistoryProvider history) => _warningOf(row, history) ?? row.status;

SailSVGAsset _statusIcon(WithdrawalRow row, WithdrawalHistoryProvider history) => switch (row.bundle.status) {
  _ when _warningOf(row, history) != null => SailSVGAsset.triangleAlert,
  'pending' => SailSVGAsset.clock,
  'failed' => SailSVGAsset.x,
  _ => SailSVGAsset.check,
};

/// The buttons for the bundles of [slot]: the vote page when [ack], and the next bundle on the chain itself.
Widget? _bundleButtons(BuildContext context, int slot, Future<void> Function() close, {required bool ack}) {
  final module = hostedModules.firstWhereOrNull((m) => m.chain.slot == slot);
  final running = module != null && GetIt.I.get<BinaryProvider>().isSidechainUp(railBinary(module));
  if (!ack && !running) {
    return null;
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      if (ack) ModernButton('ACK Withdrawals', onPressed: () => openWithdrawalAdmin(slot)),
      if (running)
        ModernButton(
          'Next Bundle',
          secondary: true,
          onPressed: () async {
            await ModernPage.leave(context, close);
            withdrawalExplorerView.value = 1;
            await GetIt.I.get<ChainRail>().show({
              'chain': module.chain.registryKey,
              'tab': encodeRoute(const WithdrawalExplorerRoute()),
            });
          },
        ),
    ],
  );
}

/// Bundles that the mainchain votes on and that nobody must ACK.
class _WarningCard extends StatelessWidget {
  final BundleWarning warning;
  final ValueChanged<String> onSelect;

  const _WarningCard({required this.warning, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final red = SailTheme.of(context).colors.error;
    return Container(
      key: ValueKey(warning.key),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: red.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          ModernText(
            warning.title,
            bold: true,
            maxLines: 3,
            color: red,
          ),
          ModernText(warning.text, size: 14, maxLines: 5),
          for (final id in warning.ids) ModernLink('${shortId(id)} ›', onTap: () async => onSelect(id)),
        ],
      ),
    );
  }
}

/// One bundle, with every field that the mainchain gives.
class _BundlePanel extends StatelessWidget {
  final int slot;
  final String m6id;
  final Future<void> Function() close;

  const _BundlePanel({required this.slot, required this.m6id, required this.close});

  @override
  Widget build(BuildContext context) {
    final history = withdrawalHistoryFor(slot);
    final row = _rowsOf(slot, history).firstWhereOrNull((r) => sameM6id(r.bundle.m6id, m6id));
    final hash = row == null ? m6id : txidOrder(row.bundle.m6id);
    final attack = history.isAttack(m6id);
    final abandoned = history.isAbandoned(m6id);
    final votes = knownVotes(history, m6id);
    return ModernPanel(
      key: const ValueKey('bundle_panel'),
      title: 'Withdrawal Bundle',
      close: close,
      footer: _bundleButtons(context, slot, close, ack: true),
      children: [
        ModernFactRow(icon: slotIcon(slot), title: chainName(slot), subtitle: 'Slot $slot'),
        const SizedBox(height: 8),
        ModernValueRow('Withdrawal Hash', hash, onTap: () => copyValue(context, 'Withdrawal hash', hash)),
        if (row != null) ...[
          ModernValueRow('Status', _statusText(row, history)),
          ModernValueRow('Block', formatWithThousandSpacers(row.bundle.blockHeight)),
          ModernValueRow('Age', _blocks(row, row.bundle.age)),
          ModernValueRow('Max Age', _blocks(row, row.bundle.maxAge)),
          ModernValueRow('ACKs', _acks(row, votes, history.voteThreshold) ?? '-'),
          // The mainchain pays a bundle that has more votes than the threshold.
          ModernValueRow(
            'Approved',
            row.bundle.status == 'pending' && votes == history.voteThreshold ? 'No' : row.approved,
          ),
          ModernValueRow('Paid Out', row.paidOut),
        ] else ...[
          if (attack) ModernValueRow('Status', 'ATTACK: not built by ${chainName(slot)}'),
          if (abandoned) ModernValueRow('Status', 'DROPPED by ${chainName(slot)}'),
          if (_ackCount(votes, history.voteThreshold) case final acks?) ModernValueRow('ACKs', acks),
        ],
        if (attack || abandoned) ...[
          const SizedBox(height: 12),
          ModernText(
            attack ? attackWarning : abandonedWarning,
            size: 14,
            maxLines: 5,
            color: SailTheme.of(context).colors.error,
          ),
        ],
      ],
    );
  }
}

/// Opens the active sidechains. A [slot] opens that chain.
Future<void> showSidechainList(BuildContext context, {int? slot}) => ModernColumns.show(
  context,
  id: 'sidechains:${slot ?? ''}',
  phonePage: true,
  (context, close) => ViewModelBuilder<SidechainsViewModel>.reactive(
    viewModelBuilder: () => SidechainsViewModel(),
    builder: (context, model, _) => ModernPanelStack(
      home: (context) => _SidechainList(model: model, close: close),
      first: slot == null ? null : (context) => _SidechainPanel(model: model, slot: slot, close: close),
    ),
  ),
);

class _SidechainList extends StatelessWidget {
  final SidechainsViewModel model;
  final Future<void> Function() close;

  const _SidechainList({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<FormatterProvider>(),
    builder: (context, _) {
      final active = model.sidechains.nonNulls.toList();
      return ModernPanel(
        title: 'All Sidechains',
        close: close,
        children: [
          if (active.isEmpty)
            ModernEmpty(
              model.sidechainsLoaded ? 'No sidechains are active yet' : 'Reading the sidechain slots...',
            ),
          for (final overview in active)
            ModernRow(
              key: ValueKey('sidechain_${overview.info.slot}'),
              icon: slotIcon(overview.info.slot),
              iconColor: slotColor(context, overview.info.slot),
              title: overview.info.title,
              subtitle: [
                'Slot ${overview.info.slot}',
                ?model.statusFor(overview.info.slot)?.label,
              ].join(' · '),
              trailing: ModernAmount(
                walletAmountText(overview.info.balanceSatoshi.toInt()),
                walletUnitText(),
                chevron: true,
              ),
              onTap: () async => ModernPanelStack.of(context).push(
                (context) => _SidechainPanel(model: model, slot: overview.info.slot, close: close),
              ),
            ),
        ],
      );
    },
  );
}

/// One sidechain: its node, its coins on L1, and the fields of its proposal.
class _SidechainPanel extends StatelessWidget {
  final SidechainsViewModel model;
  final int slot;
  final Future<void> Function() close;

  const _SidechainPanel({required this.model, required this.slot, required this.close});

  @override
  Widget build(BuildContext context) {
    final overview = model.sidechains.elementAtOrNull(slot);
    if (overview == null) {
      return ModernPanel(
        title: chainName(slot),
        close: close,
        children: const [ModernEmpty('This sidechain is not active')],
      );
    }
    final info = overview.info;
    final chain = model.sidechainForSlot(slot);
    final status = model.statusFor(slot);
    final step = model.nodeStep(context, slot);
    final balance = seedlessNote(info.title) == null ? model.yourBalance(slot) : null;
    final version = chain == null ? null : sidechainVersionLabel(chain);
    Widget hash(String label, String value) => ModernValueRow(
      label,
      value.isEmpty ? '—' : shortId(value),
      onTap: value.isEmpty ? null : () => copyValue(context, label, value),
    );
    return ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) {
        final formatter = GetIt.I.get<FormatterProvider>();
        return ModernPanel(
          key: ValueKey('sidechain_panel_$slot'),
          title: info.title,
          close: close,
          menuItems: () => model.menuItems(
            context,
            slot,
            details: false,
            beforeOpen: ModernPage.covers(context) ? () => ModernPage.leave(context, close) : null,
          ),
          footer: chain == null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    if (chain.updateAvailable && (step == null || step.run != null))
                      ModernButton(
                        'Update ${chainName(slot)}',
                        secondary: true,
                        onPressed: () => model.update(context, chain),
                      ),
                    if (step != null)
                      ModernButton(step.label, onPressed: step.run)
                    else if (hostedModuleFor(chain) != null)
                      ModernButton(
                        'Open ${chainName(slot)}',
                        onPressed: () async {
                          if (ModernPage.covers(context)) {
                            await ModernPage.leave(context, close);
                          }
                          await openSidechain(chain);
                        },
                      ),
                  ],
                ),
          children: [
            if (status != null)
              ModernFactRow(icon: slotIcon(slot), title: status.label, subtitle: status.detail)
            else
              ModernFactRow(icon: slotIcon(slot), title: 'Slot $slot'),
            const SizedBox(height: 8),
            if (balance != null) ModernValueRow('Your Balance', formatter.formatBTC(balance.confirmed)),
            ModernValueRow('Coins on ${activeTicker.name}', formatter.formatSats(info.balanceSatoshi.toInt())),
            if (info.chaintipTxid.isNotEmpty)
              ModernValueRow(
                'Chaintip Transaction',
                '${shortId(info.chaintipTxid)} ›',
                onTap: () => showLoadTransactionDialog(context, txid: info.chaintipTxid),
              ),
            const ModernGroupTitle('Details'),
            ModernValueRow('Number', '${info.slot}'),
            if (info.description.isNotEmpty) ModernValueRow('Description', info.description),
            ModernValueRow('Version', '${info.nversion}'),
            if (version != null) ModernValueRow('Program', version),
            hash('Hash ID 1', info.hashid1),
            hash('Hash ID 2', info.hashid2),
            const ModernGroupTitle('Actions'),
            ModernRow(
              icon: SailSVGAsset.arrowDown,
              title: 'Deposit',
              onTap: () => showMove(context, chain: moveChainOf(slot, info.title), deposit: true),
            ),
            ModernRow(
              icon: SailSVGAsset.search,
              title: 'Withdrawal Bundles',
              onTap: () => showBundles(context, slot: slot),
            ),
          ],
        );
      },
    );
  }
}
