import 'dart:async';

import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/create_timestamp_page.dart';
import 'package:bitwindow/pages/wallet/verify_timestamp_page.dart';
import 'package:bitwindow/pages/wallet/wallet_timestamps.dart';
import 'package:bitwindow/providers/timestamp_provider.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

bool _waits(FileTimestamp timestamp) => const {'pending', 'confirming'}.contains(timestamp.status);

String _subtitle(FileTimestamp timestamp) {
  if (timestamp.status == 'pending') {
    return 'Waits for a block';
  }
  return [
    if (timestamp.status != 'confirmed') timestampStatusLabel(timestamp.status, timestamp.confirmations),
    if (timestamp.hasBlockHeight()) 'Block ${formatWithThousandSpacers(timestamp.blockHeight.toInt())}',
    if (timestamp.hasConfirmedAt()) formatDay(timestamp.confirmedAt.toDateTime().toLocal()),
  ].join(' · ');
}

/// The Timestamps page of the L1 wallet.
class TimestampsView extends StatefulWidget {
  const TimestampsView({super.key});

  @override
  State<TimestampsView> createState() => _TimestampsViewState();
}

class _TimestampsViewState extends State<TimestampsView> {
  final TimestampProvider _provider = GetIt.I.get<TimestampProvider>();
  final TextEditingController _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_provider.fetch());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _matches(FileTimestamp timestamp, String query) =>
      query.isEmpty ||
      [timestamp.filename, timestamp.fileHash, timestamp.txid].any((text) => text.toLowerCase().contains(query));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_provider, _query]),
    builder: (context, _) {
      final query = _query.text.trim().toLowerCase();
      final shown = _provider.timestamps.where((timestamp) => _matches(timestamp, query)).toList();
      return ModernToolPage(
        title: 'Timestamps',
        search: ModernSearch(_query, 'Search filename, hash, transaction'),
        children: (context) => [
          ModernActionRow(
            children: [
              ModernAction(
                icon: SailSVGAsset.clock,
                label: 'Timestamp File',
                onTap: () => showCreateTimestampPanel(context),
              ),
              ModernAction(
                icon: SailSVGAsset.check,
                label: 'Verify File',
                onTap: () => ModernColumns.show(
                  context,
                  id: 'timestamp_verify',
                  (context, close) => VerifyTimestampPanel(close: close),
                ),
              ),
            ],
          ),
          ModernListSliver(
            title: 'File Timestamps',
            error: _provider.modelError,
            emptyText: query.isEmpty ? 'No timestamps yet' : 'No timestamps match',
            itemCount: shown.length,
            itemBuilder: (context, i) => _TimestampRow(shown[i]),
          ),
        ],
      );
    },
  );
}

/// Opens the panel that timestamps a file.
Future<void> showCreateTimestampPanel(BuildContext context) =>
    ModernColumns.show(context, id: 'timestamp_create', (context, close) => CreateTimestampPanel(close: close));

class _TimestampRow extends StatelessWidget {
  final FileTimestamp timestamp;

  const _TimestampRow(this.timestamp);

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('timestamp_${timestamp.id}'),
    icon: timestamp.status == 'failed' ? SailSVGAsset.triangleAlert : SailSVGAsset.clock,
    accent: _waits(timestamp),
    title: timestamp.filename,
    subtitle: _subtitle(timestamp),
    onTap: () => ModernColumns.show(
      context,
      id: 'timestamp_${timestamp.id}',
      phonePage: true,
      (context, close) => TimestampPanel(id: timestamp.id.toInt(), close: close),
    ),
  );
}

/// One timestamp: its status, block, hash and transaction.
class TimestampPanel extends StatelessWidget {
  final int id;
  final Future<void> Function() close;

  const TimestampPanel({super.key, required this.id, required this.close});

  @override
  Widget build(BuildContext context) {
    final provider = GetIt.I.get<TimestampProvider>();
    return ListenableBuilder(
      listenable: provider,
      builder: (context, _) {
        final timestamp = provider.timestamps.firstWhereOrNull((timestamp) => timestamp.id.toInt() == id);
        if (timestamp == null) {
          return ModernPanel(
            title: 'Timestamp Details',
            close: close,
            children: const [ModernEmpty('Timestamp not found')],
          );
        }
        final confirmed = timestamp.status == 'confirmed' || timestamp.status == 'confirming';
        return ModernPanel(
          key: const ValueKey('timestamp_panel'),
          title: timestamp.filename,
          close: close,
          footer: timestamp.hasTxid()
              ? ModernButton('View in Explorer', onPressed: () => showTransactionDetails(context, timestamp.txid))
              : null,
          children: [
            ModernFactRow(
              icon: switch (timestamp.status) {
                'confirmed' => SailSVGAsset.badgeCheck,
                'failed' => SailSVGAsset.triangleAlert,
                _ => SailSVGAsset.clock,
              },
              title: switch (timestamp.status) {
                'confirmed' => 'Timestamped',
                'confirming' => 'Confirming',
                _ => timestampStatusLabel(timestamp.status, timestamp.confirmations),
              },
              subtitle: timestamp.status == 'pending'
                  ? 'Waits for a block'
                  : timestamp.hasConfirmedAt()
                  ? formatConfirmedAt(timestamp)
                  : null,
            ),
            if (timestamp.hasBlockHeight())
              ModernValueRow('Block', formatWithThousandSpacers(timestamp.blockHeight.toInt())),
            if (confirmed) ModernValueRow('Confirmations', '${timestamp.confirmations}'),
            ModernValueRow(
              'File Hash',
              shortId(timestamp.fileHash),
              onTap: () => copyValue(context, 'Hash', timestamp.fileHash),
            ),
            if (timestamp.hasTxid())
              ModernValueRow(
                'Transaction ID',
                shortId(timestamp.txid),
                onTap: () => copyValue(context, 'Transaction ID', timestamp.txid),
              ),
            const ModernGroupTitle('Other Actions'),
            ModernRow(
              icon: SailSVGAsset.copy,
              title: 'Copy Hash',
              onTap: () => copyValue(context, 'Hash', timestamp.fileHash),
            ),
          ],
        );
      },
    );
  }
}

/// Selects a file and timestamps it. Then it shows the new timestamp.
class CreateTimestampPanel extends StatefulWidget {
  final Future<void> Function() close;

  const CreateTimestampPanel({super.key, required this.close});

  @override
  State<CreateTimestampPanel> createState() => _CreateTimestampPanelState();
}

class _CreateTimestampPanelState extends State<CreateTimestampPanel> {
  int? _created;

  @override
  Widget build(BuildContext context) {
    if (_created case final id?) {
      return TimestampPanel(id: id, close: widget.close);
    }
    return ViewModelBuilder<CreateTimestampViewModel>.reactive(
      viewModelBuilder: CreateTimestampViewModel.new,
      builder: (context, model, _) {
        final chosen = model.selectedFile != null;
        return ModernPanel(
          title: 'Timestamp a File',
          close: widget.close,
          locked: model.isCreating,
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (model.modelError case final error?) ModernFormError(error),
              ModernButton(
                'Timestamp File',
                loading: model.isCreating,
                onPressed: chosen
                    ? () => model.timestampFile(
                        context,
                        onCreated: (timestamp) => setState(() => _created = timestamp.id.toInt()),
                      )
                    : null,
              ),
            ],
          ),
          children: [
            ModernRow(
              key: const ValueKey('timestamp_choose'),
              icon: SailSVGAsset.fileText,
              title: chosen ? model.selectedFilename ?? 'Unknown' : 'Choose File',
              subtitle: chosen ? model.fileSizeFormatted : 'No file selected',
              onTap: model.pickFile,
            ),
            const ModernNote(createTimestampText),
          ],
        );
      },
    );
  }
}

/// Checks if a file has a timestamp on the chain.
class VerifyTimestampPanel extends StatelessWidget {
  final Future<void> Function() close;

  const VerifyTimestampPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<VerifyTimestampViewModel>.reactive(
    viewModelBuilder: VerifyTimestampViewModel.new,
    builder: (context, model, _) {
      final found = model.verificationResult?.timestamp;
      final error = model.modelError;
      return ModernPanel(
        title: 'Verify a Timestamp',
        close: close,
        footer: ModernButton('Choose File', loading: model.isVerifying, onPressed: model.pickAndVerifyFile),
        children: [
          if (found == null && error == null) const ModernNote(verifyTimestampText),
          if (found != null) ...[
            ModernFactRow(
              icon: SailSVGAsset.badgeCheck,
              title: found.filename,
              subtitle: found.hasConfirmedAt() ? 'Timestamped ${formatConfirmedAt(found)}' : 'Timestamped',
            ),
            if (found.hasBlockHeight()) ModernValueRow('Block', formatWithThousandSpacers(found.blockHeight.toInt())),
            if (found.hasTxid())
              ModernValueRow(
                'Transaction',
                shortId(found.txid),
                onTap: () => copyValue(context, 'Transaction ID', found.txid),
              ),
          ],
          if (error != null) ...[
            if (model.selectedFilename case final name?) ModernFactRow(icon: SailSVGAsset.triangleAlert, title: name),
            ModernCardError(error),
          ],
        ],
      );
    },
  );
}
