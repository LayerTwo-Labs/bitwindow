import 'dart:async';

import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/pages/explorer/widgets/output_owner.dart';
import 'package:bitwindow/pages/explorer/widgets/transaction_flow_diagram.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/utils/op_return.dart';
import 'package:bitwindow/utils/transaction_facts.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// Shows the transaction of [reader], over the open panel when there is one.
Future<void> openTransactionPanel(BuildContext context, TransactionReader Function() reader, {String? id}) async {
  await ModernColumns.step(
    context,
    id: id,
    phonePage: true,
    (context, close) => TransactionPanel(reader: reader, close: close),
  );
}

/// Shows a field for a transaction to decode.
Future<void> openDecodePanel(BuildContext context) => ModernColumns.step(
  context,
  id: 'decode',
  phonePage: true,
  (context, close) => DecodePanel(close: close),
);

Future<void> _openStep(BuildContext context, String txid, String title, List<Widget> children) => ModernColumns.step(
  context,
  id: '$txid $title',
  (context, close) => ModernPanel(title: title, close: close, children: children),
);

/// One transaction: its money, facts, inputs, outputs and bytes.
class TransactionPanel extends StatefulWidget {
  final TransactionReader Function() reader;
  final Future<void> Function() close;

  const TransactionPanel({super.key, required this.reader, required this.close});

  @override
  State<TransactionPanel> createState() => _TransactionPanelState();
}

class _TransactionPanelState extends State<TransactionPanel> {
  late final TransactionReader _reader = widget.reader();

  @override
  void initState() {
    super.initState();
    unawaited(_reader.read());
  }

  @override
  void dispose() {
    _reader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_reader, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final reader = _reader;
      final transaction = reader.transaction;
      final details = transaction?.details;
      return ModernPanel(
        key: const ValueKey('transaction_panel'),
        title: 'Transaction',
        close: widget.close,
        footer: reader.error == null ? null : ModernButton('Retry', onPressed: reader.read),
        children: [
          if (reader.error case final error?)
            ModernFormError(error)
          else if (transaction == null)
            const Padding(padding: EdgeInsets.symmetric(vertical: 48), child: LoadingIndicator())
          else ...[
            ModernBigValue(
              GetIt.I.get<FormatterProvider>().formatSats(details!.totalOutputSats.toInt()),
              detail: reader is WalletTransactionReader
                  ? 'Total Output · ${details.confirmations == 0 ? 'Unconfirmed' : confirmationsText(details.confirmations)}'
                  : 'Total Output',
            ),
            TransactionFacts(
              transaction: transaction,
              walletTx: reader is WalletTransactionReader ? reader.walletTx : null,
            ),
            TransactionParts(transaction: transaction),
          ],
        ],
      );
    },
  );
}

/// The facts of a transaction as value rows.
class TransactionFacts extends StatelessWidget {
  final DecodedTransaction transaction;

  /// The history row of the transaction in the active wallet.
  final WalletTransaction? walletTx;

  /// Shows the sum of the outputs, for a page with no large value.
  final bool withTotalOutput;

  const TransactionFacts({super.key, required this.transaction, this.walletTx, this.withTotalOutput = false});

  @override
  Widget build(BuildContext context) {
    final details = transaction.details;
    final formatter = GetIt.I.get<FormatterProvider>();
    final warning = details.warningMessage.trim();
    String size(String text) => details.vsizeVbytes > 0 ? text : 'Unknown';
    Widget copied(String label, String value) =>
        ModernValueRow(label, shortId(value), onTap: () => copyValue(context, label, value));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (warning.isNotEmpty) ModernFormError(warning),
        if (walletTx case final tx?) ...[
          for (final (label, value) in walletTransactionRows(tx, formatter)) ModernValueRow(label, value),
          const ModernGroupTitle('Details'),
        ],
        copied('TXID', details.txid),
        if (details.blockhash.isNotEmpty) copied('Block Hash', details.blockhash),
        if (transaction.isPsbt)
          ModernValueRow('Signed', '${transaction.signedInputs}/${details.inputs.length} inputs signed'),
        ModernValueRow('Fee', feeText(transaction)),
        ModernValueRow('Fee Rate', feeRateText(transaction)),
        ModernValueRow('Total Input', totalInputText(transaction)),
        if (withTotalOutput) ModernValueRow('Total Output', formatter.formatSats(details.totalOutputSats.toInt())),
        ModernValueRow('Size', size('${details.sizeBytes} bytes')),
        ModernValueRow('Virtual Size', size('${details.vsizeVbytes} vbytes')),
        ModernValueRow('Weight', size('${details.weightWu} WU')),
        ModernValueRow('Version', '${details.version}'),
        ModernValueRow('Lock Time', '${details.locktime}'),
      ],
    );
  }
}

/// The rows that open the inputs, the outputs, the diagram and the bytes of a transaction in the same panel.
class TransactionParts extends StatelessWidget {
  final DecodedTransaction transaction;

  const TransactionParts({super.key, required this.transaction});

  @override
  Widget build(BuildContext context) {
    final details = transaction.details;
    final stack = ModernPanelStack.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ModernGroupTitle('Contents'),
        ModernRow(
          key: const ValueKey('tx_inputs'),
          icon: SailSVGAsset.arrowDown,
          title: 'Inputs (${details.inputs.length})',
          onTap: () async => stack.push(
            (context) => ModernPanel(
              title: 'Inputs',
              close: stack.pop,
              itemCount: details.inputs.length,
              itemBuilder: (context, i) => TransactionInputRow(txid: details.txid, input: details.inputs[i]),
              children: [if (details.inputs.isEmpty) const ModernEmpty('No inputs')],
            ),
          ),
        ),
        ModernRow(
          key: const ValueKey('tx_outputs'),
          icon: SailSVGAsset.arrowUp,
          title: 'Outputs (${details.outputs.length})',
          onTap: () async => stack.push(
            (context) => ModernPanel(
              title: 'Outputs',
              close: stack.pop,
              itemCount: details.outputs.length,
              itemBuilder: (context, i) => TransactionOutputRow(txid: details.txid, output: details.outputs[i]),
              children: [if (details.outputs.isEmpty) const ModernEmpty('No outputs')],
            ),
          ),
        ),
        ModernRow(
          key: const ValueKey('tx_diagram'),
          icon: SailSVGAsset.split,
          title: 'Diagram',
          onTap: () async => stack.push(
            (context) => ModernPanel(
              title: 'Diagram',
              close: stack.pop,
              children: [TransactionFlowDiagram(transaction: transaction)],
            ),
          ),
        ),
        ModernRow(
          key: const ValueKey('tx_bytes'),
          icon: SailSVGAsset.fileText,
          title: 'Bytes',
          onTap: () async {
            final bytes = TransactionBytes(details.hex);
            stack.push(
              (context) => ModernPanel(
                title: 'Bytes',
                close: stack.pop,
                itemCount: bytes.fields.length,
                itemBuilder: (context, i) => _ByteRow(field: bytes.fields[i]),
                children: [_BytesHead(bytes: bytes)],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// One input. A tap opens its details.
class TransactionInputRow extends StatelessWidget {
  final String txid;
  final TransactionInput input;

  const TransactionInputRow({super.key, required this.txid, required this.input});

  @override
  Widget build(BuildContext context) {
    final coinbase = input.isCoinbase;
    final address = input.address.isEmpty ? '' : displayAddress(input.address);
    final previous = '${input.prevTxid}:${input.prevVout}';
    final value = coinbase ? 'N/A' : inputValueText(input);
    return ModernRow(
      icon: SailSVGAsset.arrowDown,
      title: coinbase ? 'Coinbase' : (address.isEmpty ? 'Unknown' : middleEllipsis(address, keep: 8)),
      subtitle: coinbase ? 'New coins' : shortOutput(previous),
      trailing: coinbase || !input.hasKnownValue
          ? ModernAmount(value, '', chevron: true)
          : ModernAmount(walletAmountText(input.valueSats.toInt()), walletUnitText(), chevron: true),
      onTap: () => _openStep(context, txid, 'Input ${input.index}', [
        ModernBigValue(value),
        if (address.isNotEmpty) ModernValueRow('Address', address, onTap: () => copyValue(context, 'Address', address)),
        if (!coinbase)
          ModernValueRow('Previous Output', previous, onTap: () => copyValue(context, 'Previous output', previous)),
        ModernValueRow('Sequence', '${input.sequence}'),
      ]),
    );
  }
}

/// One output. A tap opens its details.
class TransactionOutputRow extends StatelessWidget {
  final String txid;
  final TransactionOutput output;

  const TransactionOutputRow({super.key, required this.txid, required this.output});

  @override
  Widget build(BuildContext context) {
    final message = output.scriptType == 'nulldata' ? opReturnText(output.scriptPubkeyHex) : null;
    final address = output.address.isEmpty ? '' : displayAddress(output.address);
    final owner = outputOwnerLabel(output);
    final sats = output.valueSats.toInt();
    return ModernRow(
      icon: SailSVGAsset.arrowUp,
      title: address.isNotEmpty
          ? middleEllipsis(address, keep: 8)
          : message == null
          ? 'Unknown'
          : 'OP_RETURN: $message',
      subtitle: [?owner, output.scriptType].join(' · '),
      trailing: ModernAmount(walletAmountText(sats), walletUnitText(), chevron: true),
      onTap: () => _openStep(context, txid, 'Output ${output.index}', [
        ModernBigValue(GetIt.I.get<FormatterProvider>().formatSats(sats)),
        if (address.isNotEmpty) ModernValueRow('Address', address, onTap: () => copyValue(context, 'Address', address)),
        if (message != null)
          ModernValueRow('OP_RETURN', message, onTap: () => copyValue(context, 'OP_RETURN', message)),
        if (owner != null) ModernValueRow('Owner', owner),
        ModernValueRow('Type', output.scriptType),
      ]),
    );
  }
}

/// The fields of a raw transaction, or the reason why it has none.
class TransactionBytes {
  final String hex;
  final ParsedTransaction? parsed;
  final String? error;

  const TransactionBytes._(this.hex, this.parsed, this.error);

  factory TransactionBytes(String hex) {
    if (hex.isEmpty) {
      return TransactionBytes._(hex, null, null);
    }
    try {
      return TransactionBytes._(hex, parseTransactionHex(hex), null);
    } on TxParseException catch (e) {
      return TransactionBytes._(hex, null, e.message);
    }
  }

  List<TxByteField> get fields => parsed?.fields ?? const [];
}

class _BytesHead extends StatelessWidget {
  final TransactionBytes bytes;

  const _BytesHead({required this.bytes});

  @override
  Widget build(BuildContext context) {
    final parsed = bytes.parsed;
    if (bytes.hex.isEmpty) {
      return const ModernEmpty('No raw data available');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ModernText(
                parsed == null
                    ? 'Raw Hex'
                    : '${parsed.isSegwit ? 'SegWit' : 'Legacy'} · ${parsed.inputCount} in · ${parsed.outputCount} out'
                          ' · ${bytes.hex.length ~/ 2} bytes',
                size: 14,
                color: SailTheme.of(context).colors.textSecondary,
              ),
            ),
            ModernLink('Copy Hex', onTap: () => copyValue(context, 'Transaction hex', bytes.hex)),
          ],
        ),
        if (bytes.error case final error?) ModernCardError('Could not decode the fields ($error).'),
        if (parsed == null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: ModernText(bytes.hex, size: 14, maxLines: 1000),
          ),
      ],
    );
  }
}

/// One field of the raw transaction. A tap copies its bytes.
class _ByteRow extends StatelessWidget {
  static const int _shownHex = 200;

  final TxByteField field;

  const _ByteRow({required this.field});

  @override
  Widget build(BuildContext context) {
    final grey = SailTheme.of(context).colors.textSecondary;
    final long = field.hex.length > _shownHex;
    return SailTappable(
      onTap: () => copyValue(context, field.label, field.hex),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 2,
          children: [
            Row(
              spacing: 16,
              children: [
                Expanded(child: ModernText(field.label, size: 14, bold: true)),
                if (field.value case final value?) Expanded(child: ModernText(value, size: 14, align: TextAlign.end)),
              ],
            ),
            ModernText(
              'Byte ${field.offset} · ${field.length} byte${field.length == 1 ? '' : 's'}',
              size: 14,
              color: grey,
            ),
            ModernText(long ? '${field.hex.substring(0, _shownHex)}…' : field.hex, size: 14, maxLines: 8, color: grey),
          ],
        ),
      ),
    );
  }
}

/// The field, the error and the button that decode a transaction.
class _DecodeField extends StatelessWidget {
  final TransactionDecoder decoder;

  const _DecodeField({required this.decoder});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ModernField(
        key: const ValueKey('decode_input'),
        controller: decoder.input,
        label: 'Txid, Raw Transaction Hex, or Base64 PSBT',
        hint: 'txid / transaction hex / base64 PSBT',
        lines: 4,
        error: decoder.error,
      ),
    ],
  );
}

/// Decodes a transaction in a panel.
class DecodePanel extends StatefulWidget {
  final Future<void> Function() close;

  const DecodePanel({super.key, required this.close});

  @override
  State<DecodePanel> createState() => _DecodePanelState();
}

class _DecodePanelState extends State<DecodePanel> {
  final TransactionDecoder _decoder = TransactionDecoder();

  @override
  void dispose() {
    _decoder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_decoder, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) => ModernPanel(
      key: const ValueKey('decode_panel'),
      title: 'Load Transaction',
      close: widget.close,
      footer: ModernButton('Decode', loading: _decoder.loading, onPressed: _decoder.read),
      children: [
        _DecodeField(decoder: _decoder),
        if (_decoder.transaction case final transaction?) ...[
          ModernGroupTitle(decodedFormLabel(transaction)),
          TransactionFacts(transaction: transaction, withTotalOutput: true),
          TransactionParts(transaction: transaction),
        ],
      ],
    ),
  );
}

/// The Decode Transaction page.
class DecodePage extends StatelessWidget {
  final TransactionDecoder decoder;

  const DecodePage({super.key, required this.decoder});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([decoder, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final transaction = decoder.transaction;
      return ModernToolPage(
        title: 'Decode Transaction',
        children: (context) => [
          ModernCard(
            child: Column(
              spacing: modernGap,
              children: [
                _DecodeField(decoder: decoder),
                ModernButton('Decode', loading: decoder.loading, onPressed: decoder.read),
              ],
            ),
          ),
          if (transaction != null) ..._result(transaction),
        ],
      );
    },
  );

  List<Widget> _result(DecodedTransaction transaction) {
    final details = transaction.details;
    final bytes = TransactionBytes(details.hex);
    return [
      ModernCard(
        title: decodedFormLabel(transaction),
        child: TransactionFacts(transaction: transaction, withTotalOutput: true),
      ),
      ModernListSliver(
        title: 'Inputs (${details.inputs.length})',
        emptyText: 'No inputs',
        itemCount: details.inputs.length,
        itemBuilder: (context, i) => TransactionInputRow(txid: details.txid, input: details.inputs[i]),
      ),
      ModernListSliver(
        title: 'Outputs (${details.outputs.length})',
        emptyText: 'No outputs',
        itemCount: details.outputs.length,
        itemBuilder: (context, i) => TransactionOutputRow(txid: details.txid, output: details.outputs[i]),
      ),
      ModernListSliver(
        title: 'Bytes',
        top: _BytesHead(bytes: bytes),
        emptyText: '',
        itemCount: bytes.fields.length,
        itemBuilder: (context, i) => _ByteRow(field: bytes.fields[i]),
      ),
    ];
  }
}
