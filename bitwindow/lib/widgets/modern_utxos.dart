import 'dart:math';

import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/coin_hold.dart';
import 'package:bitwindow/pages/wallet/denability_page.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/pages/wallet/wallet_utxos.dart';
import 'package:bitwindow/pages/wallet/widgets/utxo_distribution_chart.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/widgets/modern_deniability.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// The sort columns of [sortUtxos], with the label of each.
const _sortLabels = {
  'date': 'Date',
  'value': 'Amount',
  'label': 'Label',
  'frozen': 'Status',
  'deniability': 'Deniability',
  'splittable': 'Split',
  'output': 'Output',
  'address': 'Address',
  'path': 'Path',
};

String _titleOf(UnspentOutput utxo) {
  final label = coinLabel(utxo);
  return label.isNotEmpty ? label : (utxo.isChange ? 'Change' : 'No label');
}

/// The UTXOs page of the L1 wallet.
class UtxosView extends StatefulWidget {
  const UtxosView({super.key});

  @override
  State<UtxosView> createState() => _UtxosViewState();
}

class _UtxosViewState extends State<UtxosView> {
  final TextEditingController _query = TextEditingController();
  String _sort = 'date';
  bool _ascending = false;
  bool _hideFrozen = false;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _sortBy(String column) => setState(() {
    _ascending = column != _sort || !_ascending;
    _sort = column;
  });

  Future<void> _pickDates(BuildContext context, LatestUTXOsViewModel model) async {
    final picked = await showSailDateRangePicker(
      context: context,
      firstDate: DateTime(2009, 1, 3),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      model.setDateRange(picked);
    }
  }

  List<SailMenuEntity> _menu(BuildContext context, LatestUTXOsViewModel model, int frozen) => [
    SailMenuItem(
      onSelected: () => setState(() => _hideFrozen = !_hideFrozen),
      child: SailText.primary12('Hide Frozen ($frozen)', bold: _hideFrozen),
    ),
    SailMenuItem(
      onSelected: () => _pickDates(context, model),
      child: SailText.primary12('Select Dates', bold: model.dateRange != null),
    ),
    const SailMenuItemDivider(),
    ...sortMenuItems(_sortLabels, selected: _sort, ascending: _ascending, onSelected: _sortBy),
    const SailMenuItemDivider(),
    SailMenuItem(
      onSelected: () => ModernColumns.show(
        context,
        id: 'utxo_distribution_help',
        toggle: false,
        phonePage: true,
        (context, close) => _DistributionHelp(close: close),
      ),
      child: SailText.primary12('About UTXO Distribution'),
    ),
  ];

  @override
  Widget build(BuildContext context) => ViewModelBuilder<LatestUTXOsViewModel>.reactive(
    viewModelBuilder: LatestUTXOsViewModel.new,
    builder: (context, model, _) => ListenableBuilder(
      listenable: Listenable.merge([
        GetIt.I.get<FormatterProvider>(),
        GetIt.I.get<CoinSelectionProvider>(),
        GetIt.I.get<PsbtDraftProvider>(),
        GetIt.I.get<AddressBookProvider>(),
      ]),
      builder: (context, _) {
        final holds = CoinHolds.current();
        final all = model.entries;
        final frozen = model.loading ? 0 : all.where((utxo) => holds.isHeld(utxo.output)).length;
        final query = _query.text.trim().toLowerCase();
        final shown = sortUtxos(
          all.where(
            (utxo) => (!_hideFrozen || !holds.isHeld(utxo.output)) && (query.isEmpty || utxoMatchesSearch(utxo, query)),
          ),
          holds,
          column: _sort,
          ascending: _ascending,
        );
        return ModernToolPage(
          title: 'UTXOs',
          search: ModernSearch(_query, 'Search output, address, label'),
          menuItems: (context) => _menu(context, model, frozen),
          pills: [
            if (_hideFrozen) ModernFilterPill('No Frozen', onClear: () => setState(() => _hideFrozen = false)),
            if (model.dateRange case final range?)
              ModernFilterPill(
                '${formatDay(range.start)} – ${formatDay(range.end)}',
                onClear: () => model.setDateRange(null),
              ),
          ],
          children: (context) => [
            if (!model.loading)
              _Distribution(utxos: all, frozen: frozen, failed: model.readError != null, onOpen: _openBucket),
            ModernListSliver(
              title: 'Your UTXOs',
              error: model.readError,
              loadingText: model.loading ? 'Waiting for enforcer to start and wallet to sync..' : null,
              emptyText: query.isNotEmpty
                  ? 'No UTXOs match'
                  : _hideFrozen
                  ? 'No unfrozen UTXOs'
                  : 'No UTXOs in wallet',
              itemCount: shown.length,
              itemBuilder: (context, i) => _UtxoRow(utxo: shown[i], holds: holds, model: model),
            ),
          ],
        );
      },
    ),
  );

  Future<void> _openBucket(BuildContext context, UtxoBucket bucket, Offset position) async =>
      showBucketMenu(context, bucket, position);
}

class _UtxoRow extends StatelessWidget {
  final UnspentOutput utxo;
  final CoinHolds holds;
  final LatestUTXOsViewModel model;

  const _UtxoRow({required this.utxo, required this.holds, required this.model});

  Future<void> _open(BuildContext context, {bool toggle = true}) => ModernColumns.show(
    context,
    id: utxo.output,
    toggle: toggle,
    ofWallet: true,
    phonePage: true,
    (context, close) => UtxoPanel(model: model, output: utxo.output, close: close),
  );

  @override
  Widget build(BuildContext context) {
    final held = holds.isHeld(utxo.output);
    final pending = utxo.confirmations == 0;
    return GestureDetector(
      onSecondaryTapUp: (_) => openRowMenu(
        context,
        utxoMenuItems(context, utxo, onEditLabel: () => _open(context, toggle: false)),
      ),
      child: ModernRow(
        key: ValueKey('utxo_${utxo.output}'),
        icon: held ? SailSVGAsset.snowflake : SailSVGAsset.coins,
        accent: pending && !held,
        title: _titleOf(utxo),
        subtitle: [
          shortOutput(utxo.output),
          if (held)
            utxoStatus(utxo, holds)
          else if (pending)
            '0 confirmations'
          else if (utxo.hasReceivedAt())
            formatDay(utxo.receivedAt.toDateTime().toLocal()),
        ].join(' · '),
        trailing: ModernAmount(walletAmountText(utxo.valueSats.toInt()), walletUnitText(), chevron: true),
        onTap: () => _open(context),
      ),
    );
  }
}

/// The bars of the value ranges, and the counts of the coins.
class _Distribution extends StatelessWidget {
  final List<UnspentOutput> utxos;
  final int frozen;

  /// The last read failed, so the card shows no count of the last good read.
  final bool failed;
  final Future<void> Function(BuildContext context, UtxoBucket bucket, Offset position) onOpen;

  const _Distribution({required this.utxos, required this.frozen, required this.failed, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final buckets = utxoBuckets(
      failed ? const [] : utxos,
      labels: SailStyleValues.phoneLayout(context) ? phoneUtxoBucketLabels : utxoBucketLabels,
    );
    final most = buckets.map((bucket) => bucket.count).reduce(max);
    final largest = utxos.fold(0, (most, utxo) => max(most, utxo.valueSats.toInt()));
    String value(String text) => failed ? '-' : text;
    return ModernCard(
      title: 'UTXO Distribution',
      trailing: !failed && hasSmallUtxos(buckets)
          ? ModernLink(
              'Consolidate Small UTXOs',
              onTap: () async => WalletPage.openSubtab(WalletPage.consolidateSubtabLabel),
            )
          : null,
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 8,
            children: [
              for (final (i, bucket) in buckets.indexed)
                Expanded(
                  child: _Bar(
                    key: ValueKey('utxo_bar_$i'),
                    bucket: bucket,
                    most: most,
                    failed: failed,
                    onOpen: onOpen,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ModernSumRow('UTXOs', value('${utxos.length}')),
          ModernSumRow('Frozen', value('$frozen')),
          ModernSumRow('Largest', value(GetIt.I.get<FormatterProvider>().formatSats(largest))),
        ],
      ),
    );
  }
}

class _DistributionHelp extends StatelessWidget {
  final Future<void> Function() close;

  const _DistributionHelp({required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    key: const ValueKey('utxo_distribution_help_panel'),
    title: 'About UTXO Distribution',
    close: close,
    children: [
      ModernFields(
        children: [
          for (final note in utxoDistributionNotes(SailStyleValues.phoneLayout(context) ? 'Tap' : 'Click'))
            ModernText(note, maxLines: 12),
        ],
      ),
    ],
  );
}

/// The count, the bar and the label of one value range. A tap opens its menu.
class _Bar extends StatelessWidget {
  static const double _height = 32;

  final UtxoBucket bucket;
  final int most;
  final bool failed;
  final Future<void> Function(BuildContext context, UtxoBucket bucket, Offset position) onOpen;

  const _Bar({super.key, required this.bucket, required this.most, required this.failed, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final empty = bucket.count == 0;
    return SelectionContainer.disabled(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: empty ? null : (details) => onOpen(context, bucket, details.globalPosition),
        onSecondaryTapUp: empty ? null : (details) => onOpen(context, bucket, details.globalPosition),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ModernText(failed ? '-' : '${bucket.count}', size: 14),
            const SizedBox(height: 4),
            Container(
              height: empty ? 1 : max(4, _height * bucket.count / most),
              decoration: BoxDecoration(
                color: empty
                    ? colors.divider
                    : bucket.count == most
                    ? colors.orange
                    : colors.textTertiary.withValues(alpha: 0.4),
                borderRadius: empty ? null : BorderRadius.circular(5),
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: ModernText(bucket.label, size: 12, color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// One coin: its amount, status, details and actions.
class UtxoPanel extends StatelessWidget {
  final LatestUTXOsViewModel model;
  final String output;
  final Future<void> Function() close;

  const UtxoPanel({super.key, required this.model, required this.output, required this.close});

  Future<String?> _saveLabel(String label) async {
    try {
      await GetIt.I.get<CoinSelectionProvider>().setLabel(output, label);
      return null;
    } catch (e) {
      return 'BitWindow could not save the label: ${errorText(e)}';
    }
  }

  @override
  Widget build(BuildContext context) => ModernPanelStack(home: _home);

  Widget _home(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      model,
      GetIt.I.get<FormatterProvider>(),
      GetIt.I.get<CoinSelectionProvider>(),
      GetIt.I.get<PsbtDraftProvider>(),
      GetIt.I.get<AddressBookProvider>(),
    ]),
    builder: (context, _) {
      final utxo = model.entries.firstWhereOrNull((utxo) => utxo.output == output);
      if (utxo == null) {
        return ModernPanel(title: 'UTXO', close: close, children: const [ModernEmpty('Not in this wallet')]);
      }
      final holds = CoinHolds.current();
      final hold = holds.of(output);
      final lockedBy = hold == CoinHold.locked ? lockingDraftName(output) : null;
      final split = utxoSplitText(utxo);
      final denied = denialStatus(utxo) != DenialStatus.none;
      final txid = output.split(':').first;
      final address = displayAddress(utxo.address);
      return ModernPanel(
        key: const ValueKey('utxo_panel'),
        title: _titleOf(utxo),
        close: close,
        menuItems: () => [MempoolMenuItem(txid: txid)],
        footer: ModernButton(
          'Send This UTXO',
          onPressed: hold == CoinHold.none ? () => sendCoins(context, [output]) : null,
        ),
        children: [
          ModernBigValue(
            GetIt.I.get<FormatterProvider>().formatSats(utxo.valueSats.toInt()),
            detail: '${utxoStatus(utxo, holds)} · ${confirmationsText(utxo.confirmations)}',
          ),
          ModernValueRow('Output', shortOutput(output), onTap: () => copyValue(context, 'Output', output)),
          ModernValueRow(
            'Address',
            middleEllipsis(address, keep: 10),
            onTap: () => copyValue(context, 'Address', address),
          ),
          if (utxo.derivationPath.isNotEmpty)
            ModernValueRow(
              'Path',
              utxo.derivationPath,
              onTap: () => copyValue(context, 'Path', utxo.derivationPath),
            ),
          if (utxo.hasReceivedAt()) ModernValueRow('Date', formatTime(utxo.receivedAt.toDateTime().toLocal())),
          if (utxo.isChange) const ModernValueRow('Change', 'Yes'),
          if (lockedBy != null) ModernValueRow('Locked By', lockedBy),
          if (denied || split != null) ...[
            const ModernGroupTitle('Privacy'),
            if (denied) ModernValueRow('Deniability', denialStatusWithHops(utxo)),
            if (split != null) ModernValueRow('Split', split),
          ],
          const ModernGroupTitle('Other Actions'),
          ModernSavedRow(
            key: const ValueKey('utxo_label'),
            label: 'Label',
            hint: 'No label',
            value: coinLabel(utxo),
            onSave: _saveLabel,
          ),
          ModernRow(
            key: const ValueKey('utxo_freeze'),
            icon: SailSVGAsset.snowflake,
            title: coinFreezeMenuLabel(output),
            onTap: () => toggleCoinFreeze(context, output),
          ),
          if (!denied)
            ModernRow(
              key: const ValueKey('utxo_deny'),
              icon: SailSVGAsset.eyeOff,
              title: 'Deny',
              onTap: hold == CoinHold.none
                  ? () async => ModernPanelStack.of(context).push(
                      (context) => DenyPanel(output: output, valueSats: utxo.valueSats.toInt(), close: close),
                    )
                  : null,
            ),
          ModernRow(
            key: const ValueKey('utxo_transaction'),
            icon: SailSVGAsset.arrowRightLeft,
            title: 'Show Transaction',
            onTap: () => showTransactionDetails(context, txid),
          ),
        ],
      );
    },
  );
}
