import 'package:bitwindow/pages/cusf2/vault_tab.dart' show promptFields;
import 'package:bitwindow/providers/bip360p_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/bip360p/cusf/mainchain/v1/bip360.pb.dart' as b360;

/// Sweep plain UTXOs into P2QH outputs signed with a post-quantum scheme.
class QuantumTab extends StatefulWidget {
  const QuantumTab({super.key});

  @override
  State<QuantumTab> createState() => _QuantumTabState();
}

class _QuantumTabState extends State<QuantumTab> {
  Bip360pProvider get _provider => GetIt.I.get<Bip360pProvider>();
  TransactionProvider get _transactions => GetIt.I.get<TransactionProvider>();

  b360.P2qhScheme _scheme = b360.P2qhScheme.P2QH_SCHEME_MLDSA;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_provider, _transactions]),
      builder: (context, _) {
        final rows = [
          ..._transactions.standardUtxos.map(_UtxoRow.plain),
          ..._transactions.p2qhUtxos.map(_UtxoRow.p2qh),
        ];
        return SailRow(
          spacing: SailStyleValues.padding16,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: SailCard(
                title: 'Your UTXOs',
                subtitle:
                    'Red outputs in your wallet can be spent by a quantum computer. Sweep them into a P2QH output.',
                error: _provider.error,
                widgetHeaderEnd: SailButton(
                  label: _provider.recovering ? 'Scanning…' : 'Rescan',
                  variant: ButtonVariant.outline,
                  small: true,
                  onPressed: _provider.rpc.connected && !_provider.recovering ? _rescan : null,
                ),
                child: SailSkeletonizer(
                  description: 'Waiting for the BIP360+ enforcer..',
                  enabled: !_provider.rpc.connected,
                  child: _UtxoTable(rows: rows, onSweep: _sweep, onSpend: _spend),
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: SailCard(
                title: 'Select Quantum-Resistant Signature',
                widgetHeaderEnd: SailTooltip(
                  message: _schemeHelp,
                  child: SailSVG.fromAsset(SailSVGAsset.iconQuestion),
                ),
                child: SailColumn(
                  spacing: SailStyleValues.padding08,
                  children: [
                    for (final scheme in _schemes)
                      SailRadioButton<b360.P2qhScheme>(
                        value: scheme,
                        groupValue: _scheme,
                        label: _schemeLabel(scheme),
                        onChanged: (v) => setState(() => _scheme = v),
                      ),
                    const SailSpacing(SailStyleValues.padding08),
                    SailText.secondary13(_schemeDescription(_scheme)),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _rescan() async {
    try {
      final found = await _provider.rescan();
      if (mounted) {
        showSnackBar(context, 'Rescan found $found quantum addresses holding coins');
      }
    } catch (e) {
      if (mounted) {
        showSnackBar(context, 'Rescan failed: $e');
      }
    }
  }

  Future<void> _sweep(_UtxoRow row) async {
    final utxo = row.utxo;
    final confirmed = await showThemedDialog<bool>(
      context: context,
      builder: (dialogContext) => SailAlertCard(
        title: 'Sweep ${formatBitcoin(satoshiToBTC(utxo.valueSats.toInt()))}?',
        subtitle:
            'Sends this output from your wallet to a new ${_schemeLabel(_scheme)} P2QH address held by the '
            'BIP360+ enforcer, minus a $bip360FeeSats sat fee.',
        confirmText: 'Sweep',
        onConfirm: () async => Navigator.of(dialogContext).pop(true),
        onCancel: () async => Navigator.of(dialogContext).pop(false),
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      final txid = await _provider.sweep(utxo, _scheme);
      if (mounted) {
        showSnackBar(context, 'Swept in $txid');
      }
    } catch (e) {
      if (mounted) {
        showSnackBar(context, 'Sweep failed: $e');
      }
    }
  }

  Future<void> _spend(_UtxoRow row) async {
    final values = await promptFields(
      context,
      title: 'Spend P2QH output',
      subtitle: 'Mined by the enforcer itself: stock nodes will not relay this spend.',
      fields: const [('destination', 'Destination address'), ('amount', 'Amount (BTC)')],
      confirmText: 'Spend',
    );
    if (values == null || !mounted) {
      return;
    }
    try {
      final sats = Int64((double.parse(values['amount']!) * 100000000).round());
      final txid = await _provider.spendP2qh(row.txid, row.vout, values['destination']!, sats);
      if (mounted) {
        showSnackBar(context, 'Queued spend $txid');
      }
    } catch (e) {
      if (mounted) {
        showSnackBar(context, 'Spend failed: $e');
      }
    }
  }
}

const _schemes = [
  b360.P2qhScheme.P2QH_SCHEME_MLDSA,
  b360.P2qhScheme.P2QH_SCHEME_SLH,
  b360.P2qhScheme.P2QH_SCHEME_HYBRID_EC_SLH,
  b360.P2qhScheme.P2QH_SCHEME_SCHNORR,
];

const _schemeHelp =
    'A P2QH (BIP 360) output commits to a script leaf whose signature check is '
    'overloaded by signature size: 64 bytes is Schnorr, ~2420 is ML-DSA-44, '
    '~7856 is SLH-DSA. The BIP360+ enforcer validates the spend; a stock node '
    'sees it as anyone-can-spend.';

String _schemeLabel(b360.P2qhScheme scheme) => switch (scheme) {
  b360.P2qhScheme.P2QH_SCHEME_MLDSA => 'ML-DSA-44 [recommended]',
  b360.P2qhScheme.P2QH_SCHEME_SLH => 'SLH-DSA-SHA2-128s',
  b360.P2qhScheme.P2QH_SCHEME_HYBRID_EC_SLH => 'Hybrid EC + SLH-DSA',
  _ => 'Schnorr (not post-quantum)',
};

String _schemeDescription(b360.P2qhScheme scheme) => switch (scheme) {
  b360.P2qhScheme.P2QH_SCHEME_MLDSA =>
    'Lattice-based (FIPS 204). 2420-byte signatures, 1312-byte keys. The smallest post-quantum option.',
  b360.P2qhScheme.P2QH_SCHEME_SLH =>
    'Hash-based (FIPS 205). 7856-byte signatures, 32-byte keys. Relies only on hash functions.',
  b360.P2qhScheme.P2QH_SCHEME_HYBRID_EC_SLH =>
    'One leaf needs both a Schnorr and an SLH-DSA signature. Safe while either scheme holds.',
  _ => 'Plain secp256k1 Schnorr inside a P2QH output. Exercises the path without quantum resistance.',
};

/// Status of a P2QH output whose spend sits in the enforcer's block template.
const queuedSpendLabel = 'Queued — waiting for a BIP360+ block';

/// One table row: a plain wallet UTXO or a P2QH output, both wallet coins.
class _UtxoRow {
  final UnspentOutput utxo;
  final bool protected;

  _UtxoRow.plain(this.utxo) : protected = false;
  _UtxoRow.p2qh(this.utxo) : protected = true;

  String get id => utxo.output;
  bool get queued => utxo.pendingSpendTxid.isNotEmpty;
  Int64 get valueSats => utxo.valueSats;
  String get address => utxo.address;
  String get txid => utxo.output.split(':').first;
  int get vout => int.parse(utxo.output.split(':').last);
}

class _UtxoTable extends StatelessWidget {
  final List<_UtxoRow> rows;
  final Future<void> Function(_UtxoRow) onSweep;
  final Future<void> Function(_UtxoRow) onSpend;

  const _UtxoTable({required this.rows, required this.onSweep, required this.onSpend});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailTable(
      getRowId: (i) => rows[i].id,
      rowCount: rows.length,
      rowBackgroundColor: (i) => rows[i].protected ? null : theme.colors.error.withValues(alpha: 0.15),
      minColumnWidths: const {3: 150},
      emptyPlaceholder: 'No outputs yet.',
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: 'Output'),
        SailTableHeaderCell(name: 'Address'),
        SailTableHeaderCell(name: 'Amount'),
        SailTableHeaderCell(name: 'Status'),
        SailTableHeaderCell(name: ''),
      ],
      rowBuilder: (context, i, selected) {
        final row = rows[i];
        return [
          SailTableCell(
            value: '${row.id.substring(0, 8)}…${row.id.substring(row.id.indexOf(':'))}',
            copyValue: row.id,
            monospace: true,
          ),
          SailTableCell(value: truncateMiddle(row.address, keep: 10), copyValue: row.address, monospace: true),
          SailTableCell(value: formatBitcoin(satoshiToBTC(row.valueSats.toInt()))),
          SailTableCell(
            value: row.queued
                ? queuedSpendLabel
                : row.protected
                ? (row.utxo.label.isEmpty ? 'Quantum-resistant' : row.utxo.label)
                : 'Vulnerable',
            textColor: row.queued
                ? theme.colors.orange
                : row.protected
                ? theme.colors.success
                : theme.colors.error,
          ),
          SailTableCell(
            value: '',
            width: 88,
            child: row.protected
                ? SailButton(
                    label: 'send',
                    variant: ButtonVariant.outline,
                    insideTable: true,
                    onPressed: row.queued ? null : () => onSpend(row),
                  )
                : SailButton(label: 'sweep', insideTable: true, onPressed: () => onSweep(row)),
          ),
        ];
      },
    );
  }
}
