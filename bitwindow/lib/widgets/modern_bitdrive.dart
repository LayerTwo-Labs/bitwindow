import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/bitdrive_page.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

String _kind(String fileType, {required bool encrypted}) => encrypted
    ? 'Encrypted'
    : fileType == 'txt'
    ? 'Text'
    : fileType.toUpperCase();

/// The BitDrive page: the files that this wallet stored on the chain.
class BitDriveView extends StatelessWidget {
  final BitDriveViewModel model;

  const BitDriveView({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    final files = model.downloadedFiles;
    final pending = model.provider.pendingDownloads;
    final folder = model.bitdriveDir != null && !SailStyleValues.phoneLayout(context);
    return ModernToolPage(
      title: 'BitDrive',
      children: (context) => [
        ModernActionRow(
          children: [
            ModernAction(
              icon: SailSVGAsset.plus,
              label: 'Store',
              onTap: () => ModernColumns.show(
                context,
                id: 'bitdrive_store',
                ofWallet: true,
                (context, close) => BitDriveStorePanel(model: model, close: close),
              ),
            ),
            ModernAction(
              icon: SailSVGAsset.refreshCw,
              label: 'Scan',
              loading: model.isScanning,
              onTap: model.isScanning ? null : model.scanFiles,
            ),
            ModernAction(
              icon: SailSVGAsset.arrowDown,
              label: 'Download All',
              loading: model.isDownloading,
              onTap: pending.isEmpty || model.isDownloading ? null : model.downloadFiles,
            ),
            if (folder) ModernAction(icon: SailSVGAsset.folderOpen, label: 'Open Folder', onTap: model.openBitdriveDir),
          ],
        ),
        ModernListSliver(
          title: 'My Files',
          error: model.filesError,
          emptyText: 'No files downloaded yet',
          itemCount: pending.length + files.length,
          itemBuilder: (context, i) => i < pending.length
              ? _PendingRow(file: pending[i], model: model)
              : _FileRow(file: files[i - pending.length], model: model),
        ),
      ],
    );
  }
}

class _FileRow extends StatelessWidget {
  final BitDriveFile file;
  final BitDriveViewModel model;

  const _FileRow({required this.file, required this.model});

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('bitdrive_${file.txid}'),
    icon: SailSVGAsset.fileText,
    title: file.filename,
    subtitle: [
      _kind(file.fileType, encrypted: file.encrypted),
      formatFileSize(file.sizeBytes.toInt()),
      formatDay(bitDriveFileDate(file)),
    ].where((text) => text.isNotEmpty).join(' · '),
    onTap: () => ModernColumns.show(
      context,
      id: file.txid,
      ofWallet: true,
      (context, close) => _FilePanel(file: file, model: model, close: close),
    ),
  );
}

class _PendingRow extends StatelessWidget {
  final PendingFile file;
  final BitDriveViewModel model;

  const _PendingRow({required this.file, required this.model});

  @override
  Widget build(BuildContext context) => ModernFactRow(
    key: ValueKey('bitdrive_${file.txid}'),
    icon: SailSVGAsset.fileText,
    title: file.filename,
    subtitle: [
      'Not downloaded',
      _kind(file.fileType, encrypted: file.encrypted),
      if (file.timestamp > 0) formatDay(DateTime.fromMillisecondsSinceEpoch(file.timestamp * 1000)),
    ].where((text) => text.isNotEmpty).join(' · '),
    trailing: ModernLink('Download', onTap: model.isDownloading ? null : model.downloadFiles),
  );
}

/// One stored file: its type, size, date and transaction.
class _FilePanel extends StatelessWidget {
  final BitDriveFile file;
  final BitDriveViewModel model;
  final Future<void> Function() close;

  const _FilePanel({required this.file, required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    return ModernPanel(
      title: file.filename,
      close: close,
      footer: phone
          ? ModernButton(
              'Share',
              onPressed: () =>
                  tryOrToast(context, 'Could not share the file', () => model.shareDownloadedFile(file.filename)),
            )
          : model.bitdriveDir == null
          ? null
          : ModernButton('Open Folder', onPressed: model.openBitdriveDir),
      children: [
        ModernValueRow('Type', _kind(file.fileType, encrypted: false)),
        ModernValueRow('Encrypted', file.encrypted ? 'Yes' : 'No'),
        ModernValueRow('Size', formatFileSize(file.sizeBytes.toInt())),
        ModernValueRow('Date', formatTime(bitDriveFileDate(file))),
        ModernValueRow(
          'Transaction',
          shortId(file.txid),
          onTap: () => copyValue(context, 'Transaction ID', file.txid),
        ),
        const ModernGroupTitle('Other Actions'),
        ModernRow(
          icon: SailSVGAsset.arrowRightLeft,
          title: 'Show Transaction',
          onTap: () => showTransactionDetails(context, file.txid),
        ),
      ],
    );
  }
}

/// Stores a text or a file on the chain.
class BitDriveStorePanel extends StatefulWidget {
  final BitDriveViewModel model;
  final Future<void> Function() close;

  const BitDriveStorePanel({super.key, required this.model, required this.close});

  @override
  State<BitDriveStorePanel> createState() => _BitDriveStorePanelState();
}

class _BitDriveStorePanelState extends State<BitDriveStorePanel> {
  late bool _file = widget.model.selectedFileContent != null;

  Future<void> _store() async {
    await widget.model.store(context);
    if (widget.model.storeError == null) {
      await widget.model.loadFiles();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      final chosen = model.selectedFileName;
      final ready = _file ? model.selectedFileContent != null : model.textController.text.isNotEmpty;
      return ModernPanel(
        title: 'Store',
        close: widget.close,
        locked: model.isBusy,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (model.storeError case final error?) ModernFormError(error),
            ModernButton(
              'Store on ${activeTicker.name}',
              loading: model.isBusy,
              onPressed: ready && model.canStore ? _store : null,
            ),
          ],
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: ModernPillTabs(
              labels: const ['Text', 'File'],
              selected: _file ? 1 : 0,
              onChanged: (i) => setState(() => _file = i == 1),
            ),
          ),
          const SizedBox(height: 14),
          if (_file) ...[
            ModernRow(
              key: const ValueKey('bitdrive_choose'),
              icon: SailSVGAsset.fileText,
              title: chosen ?? 'Choose File',
              subtitle: chosen == null ? 'No file selected' : formatFileSize(model.selectedFileContent?.length ?? 0),
              trailing: chosen == null
                  ? null
                  : ModernFieldButton(icon: SailSVGAsset.x, tooltip: 'Clear', onTap: model.clearSelectedFile),
              onTap: () => model.pickFile(context),
            ),
            if (model.fileError case final error?) ModernCardError(error),
          ] else
            ModernField(
              key: const ValueKey('bitdrive_text'),
              controller: model.textController,
              hint: 'Write anything here...',
              lines: 5,
              error: model.textError,
            ),
          const SizedBox(height: 4),
          ModernSwitchRow(
            title: 'Encrypt',
            subtitle: 'With the key of this wallet',
            value: model.shouldEncrypt,
            onChanged: model.onEncryptChanged,
          ),
          const SizedBox(height: 4),
          ModernField(
            key: const ValueKey('bitdrive_fee_rate'),
            controller: model.feeController,
            label: 'Fee Rate (${activeTicker.feeRate})',
            hint: '1',
            keyboardType: TextInputType.number,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                ModernFieldButton(
                  icon: SailSVGAsset.arrowDown,
                  tooltip: 'Lower the Fee Rate',
                  onTap: () async => model.adjustFeeRate(-1),
                ),
                ModernFieldButton(
                  icon: SailSVGAsset.arrowUp,
                  tooltip: 'Raise the Fee Rate',
                  onTap: () async => model.adjustFeeRate(1),
                ),
              ],
            ),
          ),
          ModernNote('The data stays on ${activeTicker.name} forever. Nobody can delete it.'),
        ],
      );
    },
  );
}
