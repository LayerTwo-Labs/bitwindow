import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/wallet_multisig_lounge.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/widgets/create_multisig_modal.dart';
import 'package:bitwindow/widgets/fund_group_modal.dart';
import 'package:bitwindow/widgets/import_psbt_modal.dart';
import 'package:bitwindow/widgets/import_txid_modal.dart';
import 'package:bitwindow/widgets/multisig_key_modal.dart';
import 'package:bitwindow/widgets/psbt_coordinator_modal.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

Widget _footer({String? error, required Widget button}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [if (error != null) ModernFormError(error), button],
);

String _groupDetail(MultisigGroup group) =>
    '${group.m} of ${group.n} · ${GetIt.I.get<FormatterProvider>().formatSats(btcToSatoshi(group.balance))}';

/// Opens the panel that makes a group.
Future<void> showNewMultisigGroup(BuildContext context) => ModernColumns.show(
  context,
  id: 'multisig_new',
  ofWallet: true,
  phonePage: true,
  (context, close) => NewMultisigGroupPanel(close: close),
);

/// Makes a multisig group: its name, its key counts and its keys.
class NewMultisigGroupPanel extends StatelessWidget {
  final Future<void> Function() close;

  const NewMultisigGroupPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<CreateMultisigModalViewModel>.reactive(
    viewModelBuilder: CreateMultisigModalViewModel.new,
    onViewModelReady: (model) => model.init(),
    builder: (context, model, _) => ModernPanelStack(
      onHome: model.clearError,
      home: (context) => _home(context, model),
    ),
  );

  Future<void> _save(CreateMultisigModalViewModel model) async {
    if (await model.saveCheckedGroup()) {
      await close();
    }
  }

  Widget _home(BuildContext context, CreateMultisigModalViewModel model) {
    final stack = ModernPanelStack.of(context);
    final full = model.keys.length >= model.n;
    return ModernPanel(
      key: const ValueKey('multisig_new_panel'),
      title: 'New Multisig Group',
      close: close,
      busy: model.isBusy,
      footer: _footer(
        error: model.modalError,
        button: ModernButton(
          'Save Multisig Group',
          loading: model.isBusy && model.canSaveGroup,
          onPressed: model.canProceed && model.canSaveGroup && !model.isBusy ? () => _save(model) : null,
        ),
      ),
      children: [
        ModernFields(
          children: [
            ModernField(
              key: const ValueKey('multisig_name'),
              controller: model.nameController,
              label: 'Multisig Group Name',
              hint: 'Enter a name for your multisig group',
            ),
            ModernLabelled(
              error: model.parameterError,
              child: ModernFieldPair(
                children: [
                  for (final (label, hint, controller) in [
                    ('Required Signatures', '2', model.mController),
                    ('Total Keys', '3', model.nController),
                  ])
                    ModernField(
                      key: ValueKey(label),
                      controller: controller,
                      label: label,
                      hint: hint,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    ),
                ],
              ),
            ),
          ],
        ),
        const ModernGroupTitle('Keys'),
        for (final (i, key) in model.keys.indexed)
          ModernRow(
            key: ValueKey('multisig_key_$i'),
            icon: SailSVGAsset.shield,
            title: key.owner,
            subtitle: key.derivationPath,
            trailing: ModernFieldButton(
              icon: SailSVGAsset.x,
              tooltip: 'Remove',
              onTap: () async => model.removeKey(i),
            ),
            onTap: () async => stack.push((context) => _KeyDetails(signer: key, close: close)),
          ),
        ModernRow(
          key: const ValueKey('multisig_add_key'),
          icon: SailSVGAsset.plus,
          title: 'Add Public Key',
          subtitle: full && model.n > 0 ? 'Maximum keys reached' : '${model.keys.length} of ${model.n} keys',
          onTap: full || !model.canProceed || model.isBusy
              ? null
              : () async {
                  if (await model.startKeys()) {
                    stack.push((_) => _KeyForm(model: model, close: close));
                  }
                },
        ),
        ModernRow(
          key: const ValueKey('multisig_store'),
          icon: SailSVGAsset.layers,
          title: 'Store on Chain',
          trailing: _ValueLink(model.shouldNotBroadcast ? 'Off' : 'On'),
          onTap: () async => stack.push((_) => _StoreStep(model: model, close: close)),
        ),
      ],
    );
  }
}

/// A value and a chevron at the end of a row.
class _ValueLink extends StatelessWidget {
  final String value;

  const _ValueLink(this.value);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      ModernText(value),
      SailSVG.fromAsset(
        SailSVGAsset.chevronRight,
        width: 14,
        height: 14,
        color: SailTheme.of(context).colors.textSecondary,
      ),
    ],
  );
}

class _StoreStep extends StatelessWidget {
  final CreateMultisigModalViewModel model;
  final Future<void> Function() close;

  const _StoreStep({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Store on Chain',
    close: close,
    children: [
      ModernChoiceRow(
        icon: SailSVGAsset.layers,
        title: 'On',
        subtitle: 'A transaction stores the group',
        selected: !model.shouldNotBroadcast,
        onTap: () async => model.setShouldNotBroadcast(false),
      ),
      ModernChoiceRow(
        icon: SailSVGAsset.x,
        title: 'Off',
        subtitle: 'Not recommended',
        selected: model.shouldNotBroadcast,
        onTap: () async => model.setShouldNotBroadcast(true),
      ),
      const ModernNote(
        'With Off, you must manually back up the multisig configuration. This is very risky but in some situations has '
        'a privacy benefit',
      ),
    ],
  );
}

/// The form of one key of the new group.
class _KeyForm extends StatelessWidget {
  final CreateMultisigModalViewModel model;
  final Future<void> Function() close;

  const _KeyForm({required this.model, required this.close});

  Future<void> _save(BuildContext context) async {
    final stack = ModernPanelStack.of(context);
    final keys = model.keys.length;
    await model.saveKey();
    if (model.keys.length > keys) {
      await stack.pop();
    }
  }

  @override
  Widget build(BuildContext context) => ModernPanel(
    key: const ValueKey('multisig_key_form'),
    title: 'Add Public Key',
    close: close,
    locked: model.isBusy,
    footer: _footer(
      error: model.modalError,
      button: ModernButton('Save Key', onPressed: model.canSaveKey && !model.isBusy ? () => _save(context) : null),
    ),
    children: [
      ModernFields(
        children: [
          ModernField(
            key: const ValueKey('multisig_owner'),
            controller: model.ownerController,
            label: 'Owner Name',
            hint: 'Key owner name',
          ),
          ModernField(
            key: const ValueKey('multisig_xpub'),
            controller: model.pubkeyController,
            label: 'Extended Public Key (xPub)',
            hint: 'Paste xPub or generate wallet xPub',
            lines: 4,
            trailing: ModernFieldButton(
              icon: SailSVGAsset.clipboardPaste,
              tooltip: 'Paste',
              onTap: model.pastePublicKey,
            ),
          ),
          ModernField(
            key: const ValueKey('multisig_path'),
            controller: model.pathController,
            label: 'Derivation Path',
            hint: "m/84'/1'/0'/0/0",
          ),
          ModernField(
            key: const ValueKey('multisig_fingerprint'),
            controller: model.fingerprintController,
            label: 'Master Fingerprint (Optional)',
            hint: 'e.g., d34db33f',
          ),
        ],
      ),
      const SizedBox(height: 8),
      ModernRow(
        key: const ValueKey('multisig_generate'),
        icon: SailSVGAsset.key,
        title: 'Generate Wallet xPub',
        onTap: model.canGenerateKey ? model.generatePublicKey : null,
      ),
      ModernRow(
        key: const ValueKey('multisig_import_key'),
        icon: SailSVGAsset.folderOpen,
        title: 'Import Key',
        onTap: () => model.importKeyFromFile(context),
      ),
    ],
  );
}

class _KeyDetails extends StatelessWidget {
  final MultisigKey signer;
  final Future<void> Function() close;

  const _KeyDetails({required this.signer, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: signer.owner,
    close: close,
    children: [
      ModernValueRow('Type', signer.isWallet ? 'Wallet key' : 'External key'),
      ModernValueRow('Path', signer.derivationPath),
      ModernValueRow(
        'xPub',
        middleEllipsis(signer.xpub, keep: 8),
        onTap: () => copyValue(context, 'xPub', signer.xpub),
      ),
      if (signer.fingerprint case final fingerprint?) ModernValueRow('Fingerprint', fingerprint),
    ],
  );
}

/// Opens the panel that shows the next key of this wallet.
Future<void> showMultisigKey(BuildContext context) => ModernColumns.show(
  context,
  id: 'multisig_key',
  ofWallet: true,
  phonePage: true,
  (context, close) => MultisigKeyPanel(close: close),
);

/// The next key of this wallet for a group of another person. Save writes it to a file.
class MultisigKeyPanel extends StatelessWidget {
  final Future<void> Function() close;

  const MultisigKeyPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<MultisigKeyModalViewModel>.reactive(
    viewModelBuilder: MultisigKeyModalViewModel.new,
    onViewModelReady: (model) => model.init(),
    builder: (context, model, _) {
      final info = model.keyInfo;
      return ModernPanel(
        key: const ValueKey('multisig_get_key_panel'),
        title: 'Get Multisig Key',
        close: close,
        footer: _footer(
          error: model.modalError ?? model.saveError,
          button: ModernButton(
            'Save Key',
            onPressed: info == null || model.isBusy
                ? null
                : () async {
                    if (await model.saveKey(context)) {
                      await close();
                    }
                  },
          ),
        ),
        children: [
          if (model.isBusy)
            const ModernSkeletonRows(description: 'Loading the key...')
          else if (info != null) ...[
            ModernField(
              key: const ValueKey('multisig_key_name'),
              controller: model.keyNameController,
              label: 'Key Name',
              hint: 'Enter a name for this key (e.g., "Alice-Key1", "MyWalletKey")',
            ),
            const SizedBox(height: 8),
            for (final (label, value) in [
              ('Key Index', info['index'].toString()),
              ('Derivation Path', info['path'] as String),
              ('Extended Public Key', info['xpub'] as String),
              if (info['fingerprint'] case final String fingerprint) ('Key Fingerprint', fingerprint),
              if (info['originPath'] case final String path) ('Origin Path', path),
            ])
              ModernValueRow(label, middleEllipsis(value, keep: 8), onTap: () => copyValue(context, label, value)),
            const ModernGroupTitle('Instructions'),
            ModernText(multisigKeyInstructions, size: 14, maxLines: 20),
          ],
        ],
      );
    },
  );
}

/// Opens the panel that funds [group], or the group that the user selects.
Future<void> showFundGroup(BuildContext context, MultisigLoungeViewModel model, {MultisigGroup? group}) =>
    ModernColumns.show(
      context,
      id: 'multisig_fund:${group?.id}',
      ofWallet: true,
      phonePage: true,
      (context, close) => FundGroupPanel(model: model, group: group, close: close),
    );

/// Gives an address that funds a group. Each visit takes one address of the group.
class FundGroupPanel extends StatelessWidget {
  final MultisigLoungeViewModel model;

  /// Null shows the groups first.
  final MultisigGroup? group;
  final Future<void> Function() close;

  const FundGroupPanel({super.key, required this.model, this.group, required this.close});

  Future<void> _fund(FundGroupModalViewModel fund, MultisigGroup group) async {
    if (!fund.isBusy) {
      await fund.selectGroup(group, before: () => model.ensureWatchWalletLoaded(group));
    }
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<FundGroupModalViewModel>.reactive(
    viewModelBuilder: () => FundGroupModalViewModel(
      groups: [
        ...group == null ? model.multisigGroups : [group!],
      ],
    ),
    onViewModelReady: (fund) async {
      await fund.init();
      if (group case final group? when fund.modalError == null) {
        await _fund(fund, group);
      }
    },
    builder: (context, fund, _) {
      final selected = fund.selectedGroup;
      final address = fund.currentAddress;
      if (selected != null && address.isNotEmpty) {
        return ModernPanel(
          key: const ValueKey('multisig_fund_panel'),
          title: 'Fund ${selected.name}',
          close: close,
          footer: ModernButton('Copy', onPressed: () => copyValue(context, 'Funding Address', address)),
          children: [
            const ModernNote('Send Bitcoin to this address to fund the multisig group'),
            ModernQr(data: address, address: address, label: 'Funding Address'),
          ],
        );
      }
      return ModernPanel(
        key: const ValueKey('multisig_fund_panel'),
        title: group == null ? 'Select Multisig Group to Fund' : 'Fund ${group!.name}',
        close: close,
        locked: fund.isBusy,
        footer: fund.modalError == null ? null : ModernFormError(fund.modalError!),
        children: [
          if (fund.groups.isEmpty) const ModernEmpty('No multisig groups available'),
          for (final group in fund.groups)
            ModernRow(
              key: ValueKey('multisig_fund_${group.id}'),
              icon: SailSVGAsset.shield,
              title: group.name,
              subtitle: _groupDetail(group),
              trailing: fund.isBusy && group.id == selected?.id
                  ? const SizedBox.square(dimension: 16, child: LoadingIndicator())
                  : null,
              onTap: () => _fund(fund, group),
            ),
        ],
      );
    },
  );
}

/// Opens the panel that spends from a group. The user selects the group when more than one has coins.
Future<void> showMultisigSpend(BuildContext context, MultisigLoungeViewModel model) => ModernColumns.show(
  context,
  id: 'multisig_spend',
  ofWallet: true,
  phonePage: true,
  (context, close) {
    final groups = model.multisigGroups.where((group) => group.balance > 0).toList();
    return groups.length == 1
        ? SpendPanel(group: groups.single, close: close, onDone: close)
        : ModernPanelStack(
            home: (context) => _SpendGroups(groups: groups, close: close),
          );
  },
);

class _SpendGroups extends StatelessWidget {
  final List<MultisigGroup> groups;
  final Future<void> Function() close;

  const _SpendGroups({required this.groups, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Select Multisig Group',
    close: close,
    children: [
      if (groups.isEmpty) const ModernEmpty('No funded multisig groups available.'),
      for (final group in groups)
        ModernRow(
          key: ValueKey('multisig_spend_${group.id}'),
          icon: SailSVGAsset.shield,
          title: group.name,
          subtitle: '${_groupDetail(group)} · ${group.utxos} UTXOs',
          onTap: () async => ModernPanelStack.of(context).push(
            (_) => SpendPanel(group: group, close: close, onDone: close),
          ),
        ),
    ],
  );
}

/// Makes an unsigned transaction that spends from [group].
class SpendPanel extends StatelessWidget {
  final MultisigGroup group;
  final Future<void> Function() close;
  final Future<void> Function() onDone;

  /// The coins that a new draft can spend. Null reads them from the lounge.
  final SpendableCoins? coins;

  const SpendPanel({super.key, required this.group, required this.close, required this.onDone, this.coins});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<CreateTransactionViewModel>.reactive(
    viewModelBuilder: () => CreateTransactionViewModel(group: group, coins: coins),
    builder: (context, model, _) {
      final formatter = GetIt.I.get<FormatterProvider>();
      return ModernPanel(
        key: const ValueKey('multisig_spend_panel'),
        title: 'Create Transaction',
        close: close,
        busy: model.isCreating,
        footer: _footer(
          error: model.modalError,
          button: ModernButton(
            'Create Transaction',
            loading: model.isCreating,
            onPressed: model.canCreateTransaction && !model.isCreating
                ? () async {
                    if (await model.createTransaction()) {
                      await onDone();
                    }
                  }
                : null,
          ),
        ),
        children: [
          ModernBigValue(formatter.formatSats(model.coins.freeSats), detail: 'Available in ${group.name}'),
          ModernFields(
            children: [
              ModernField(
                key: const ValueKey('multisig_destination'),
                controller: model.destinationController,
                label: 'Destination Address',
                hint: 'Enter destination address',
                error: model.addressError,
                trailing: ModernFieldButton(
                  icon: SailSVGAsset.clipboardPaste,
                  tooltip: 'Paste',
                  onTap: () => pasteInto(model.destinationController),
                ),
              ),
              ModernField(
                key: const ValueKey('multisig_amount'),
                controller: model.amountController,
                label: 'Amount (${activeTicker.symbol})',
                hint: '0.00',
                error: model.amountError,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: const [AmountInputFormatter(BitcoinUnit.btc)],
                trailing: ModernLink('Max', onTap: model.useMaxAmount),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ModernValueRow('Spends From', '${group.m} of ${group.n} · ${model.coins.freeCount} UTXOs'),
          if (model.coins.heldSats > 0)
            ModernNote(
              'Open drafts hold ${formatter.formatSats(model.coins.heldSats)}. Void a draft to spend it.',
            ),
          const ModernNote(multisigFeeNote),
        ],
      );
    },
  );
}

/// Opens the panel that imports a group from a transaction.
Future<void> showImportTxid(BuildContext context, MultisigLoungeViewModel model) => ModernColumns.show(
  context,
  id: 'multisig_import_txid',
  ofWallet: true,
  phonePage: true,
  (context, close) => ImportTxidPanel(lounge: model, close: close),
);

/// Imports the group that a transaction stores.
class ImportTxidPanel extends StatelessWidget {
  final MultisigLoungeViewModel lounge;
  final Future<void> Function() close;

  const ImportTxidPanel({super.key, required this.lounge, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ImportTxidModalViewModel>.reactive(
    viewModelBuilder: ImportTxidModalViewModel.new,
    builder: (context, model, _) => ModernPanel(
      key: const ValueKey('multisig_import_txid_panel'),
      title: 'Import from TXID',
      close: close,
      busy: model.isBusy,
      footer: _footer(
        error: model.modalError,
        button: ModernButton(
          'Import',
          loading: model.isBusy,
          onPressed: model.isBusy || model.txidController.text.trim().isEmpty
              ? null
              : () async {
                  if (await model.importFromTxid(context)) {
                    await close();
                    await lounge.refreshData();
                  }
                },
        ),
      ),
      children: [
        ModernField(
          key: const ValueKey('multisig_txid'),
          controller: model.txidController,
          label: 'Transaction ID (TXID)',
          hint: 'Enter or paste transaction ID',
          lines: 3,
          detail: model.loadingStatus,
          trailing: ModernFieldButton(
            icon: SailSVGAsset.clipboardPaste,
            tooltip: 'Paste',
            onTap: model.pasteFromClipboard,
          ),
        ),
        const SizedBox(height: 8),
        const ModernNote(importTxidNote),
      ],
    ),
  );
}

/// Opens the panel that imports a PSBT export file.
Future<void> showImportPsbt(BuildContext context, MultisigLoungeViewModel model) => ModernColumns.show(
  context,
  id: 'multisig_import_psbt',
  ofWallet: true,
  phonePage: true,
  (context, close) => ImportPsbtPanel(groups: model.multisigGroups, close: close),
);

/// Imports a PSBT export file to one of [groups].
class ImportPsbtPanel extends StatelessWidget {
  final List<MultisigGroup> groups;
  final Future<void> Function() close;

  const ImportPsbtPanel({super.key, required this.groups, required this.close});

  Future<void> _import(BuildContext context, ImportPsbtModel model) async {
    final done = await model.importPsbt();
    if (done == null || !context.mounted) {
      return;
    }
    showSailToast(context, done, variant: SailToastVariant.success);
    await close();
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ImportPsbtModel>.reactive(
    viewModelBuilder: ImportPsbtModel.new,
    builder: (context, model, _) {
      final data = model.data;
      return ModernPanel(
        key: const ValueKey('multisig_import_psbt_panel'),
        title: 'Import PSBT',
        close: close,
        busy: model.isBusy,
        footer: _footer(
          error: model.failure,
          button: ModernButton(
            'Import',
            loading: model.isBusy,
            onPressed: model.isBusy || data == null ? null : () => _import(context, model),
          ),
        ),
        children: [
          ModernSelect<String>(
            key: const ValueKey('multisig_import_group'),
            label: 'Select Multisig Group',
            hint: groups.isEmpty ? 'No multisig groups available' : 'Choose a multisig group',
            options: {for (final group in groups) group.id: '${group.name} (${group.m} of ${group.n})'},
            selected: model.groupId,
            onChanged: groups.isEmpty ? null : (id) => model.groupId = id,
          ),
          const SizedBox(height: 8),
          ModernRow(
            key: const ValueKey('multisig_import_file'),
            icon: SailSVGAsset.fileText,
            title: model.fileName ?? 'Choose File',
            subtitle: model.fileName == null
                ? 'Select a JSON file containing the PSBT export'
                : 'Choose different file',
            onTap: model.pickFile,
          ),
          if (data != null) ...[
            ModernValueRow('Transaction', '${data['transaction_id']}'),
            ModernValueRow('Status', data['is_signed'] == true ? 'Signed' : 'Unsigned'),
            if (data['key_owner'] case final owner?) ModernValueRow('Key', '$owner'),
            if (data['exported_at'] case final String time) ModernValueRow('Exported', _exported(time)),
          ],
        ],
      );
    },
  );

  static String _exported(String time) => switch (DateTime.tryParse(time)) {
    final parsed? => formatTime(parsed),
    null => time,
  };
}
