part of 'multisig_config_step.dart';

enum _SetupStep { home, device, watch, wallet, multisig, key, settings }

/// The Modern steps of [MultisigConfigStep].
class _ModernSetup extends StatelessWidget {
  final _MultisigConfigStepState state;

  const _ModernSetup({required this.state});

  bool get _busy => state._addingKey || state._building || state._leaving || state._restoringBackup;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: state._step == _SetupStep.home || state._leaving,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_busy) {
        _back();
      }
    },
    child: KeyedSubtree(
      key: ValueKey(state._step),
      child: switch (state._step) {
        _SetupStep.home => _home(context),
        _SetupStep.device => _device(context),
        _SetupStep.watch => _watch(context),
        _SetupStep.wallet => _wallet(context),
        _SetupStep.multisig => _multisig(context),
        _SetupStep.key => _key(context),
        _SetupStep.settings => _settings(context),
      },
    ),
  );

  Future<void> _back() async => state._openStep(switch (state._step) {
    _SetupStep.key => _SetupStep.multisig,
    _SetupStep.settings => state._isSingle && state._allFilled ? _SetupStep.wallet : _SetupStep.multisig,
    _ => _SetupStep.home,
  });

  Widget _home(BuildContext context) {
    final first = GetIt.I.get<WalletReaderProvider>().hasNoWallet;
    return ModernStep(
      title: first ? 'Set Up Your Wallet' : 'Add a Wallet',
      onBack: () async => Navigator.of(context).maybePop(),
      locked: _busy,
      error: state._error,
      children: [
        ModernRow(
          icon: SailSVGAsset.plus,
          title: 'Create a Wallet',
          subtitle: 'New seed phrase on this ${SailStyleValues.phoneLayout(context) ? 'phone' : 'computer'}',
          onTap: () => _seed(context, SeedEntryMode.generate),
        ),
        ModernRow(
          icon: SailSVGAsset.arrowDown,
          title: 'Paste a Seed Phrase',
          subtitle: '12 or 24 words',
          onTap: () => _seed(context, SeedEntryMode.importExisting),
        ),
        ModernRow(
          icon: SailSVGAsset.wallet,
          title: 'Restore from Backup',
          subtitle: state._restoringBackup ? 'Restoring the backup' : 'A BitWindow backup file',
          trailing: state._restoringBackup ? const LoadingIndicator() : null,
          onTap: () => state._restoreFromBackup(context),
        ),
        ModernRow(
          icon: SailSVGAsset.shield,
          title: 'Hardware Wallet',
          subtitle: 'Connect a device',
          onTap: () => _single(context, _SetupStep.device),
        ),
        ModernRow(
          icon: SailSVGAsset.layers,
          title: 'Multisig',
          subtitle: 'Several keys control the coins',
          onTap: () async {
            if (state._isSingle) {
              state._addKey();
            }
            state._openStep(_SetupStep.multisig);
          },
        ),
        ModernRow(
          icon: SailSVGAsset.eye,
          title: 'Watch-Only',
          subtitle: 'An xpub or a descriptor',
          onTap: () => _single(context, _SetupStep.watch),
        ),
      ],
    );
  }

  Future<void> _single(BuildContext context, _SetupStep step) async {
    if (await state._startSingle(context)) {
      state._openStep(step);
    } else if (context.mounted) {
      _keepKeys();
    }
  }

  Future<void> _seed(BuildContext context, SeedEntryMode mode) async {
    if (!await state._startSingle(context)) {
      if (context.mounted) {
        _keepKeys();
      }
    } else if (context.mounted) {
      await state._addKeyWith((index) => state._addSoftwareKeystore(context, index, mode: mode));
    }
  }

  /// Shows the keys that the user kept in place of a new key.
  void _keepKeys() => state._openStep(state._isSingle && state._allFilled ? _SetupStep.wallet : _SetupStep.multisig);

  Widget _device(BuildContext context) => ModernStep(
    title: 'Hardware Wallet',
    text: 'The device keeps the keys and signs each transaction.',
    onBack: _back,
    locked: _busy,
    error: state._error,
    buttons: [
      ModernButton(
        'Connect a Device',
        loading: state._addingKey,
        onPressed: state._pathError == null
            ? () => state._addKeyWith((index) => state._addFromDevice(context, index))
            : null,
      ),
    ],
    children: [
      ModernFields(children: [_addressType(), _path()]),
    ],
  );

  Widget _watch(BuildContext context) => ModernStep(
    title: 'Watch-Only',
    text: 'The wallet shows the coins of the key. It cannot spend them.',
    onBack: _back,
    locked: _busy,
    error: state._error,
    children: [
      ..._publicKeyRows(context),
      ModernRow(
        icon: SailSVGAsset.fileText,
        title: 'Import Descriptor',
        subtitle: 'Paste a descriptor, or a file with one',
        onTap: () async {
          if (await showImportDescriptorDialog(context) && context.mounted) {
            await _restored(context);
          }
        },
      ),
      const SizedBox(height: 12),
      _addressType(),
    ],
  );

  /// Gives control back after a wallet came from another step.
  Future<void> _restored(BuildContext context) => state._leaveWith(() async {
    final restored = state.widget.onRestored;
    if (restored != null) {
      await restored();
    } else {
      await GetIt.I.get<AppRouter>().replaceAll([const RootRoute()]);
    }
  });

  List<Widget> _publicKeyRows(BuildContext context) => [
    ModernRow(
      icon: SailSVGAsset.clipboardPaste,
      title: 'xPub / Watch-Only',
      subtitle: 'Paste an extended public key',
      onTap: () => state._addKeyWith((index) => state._addFromPaste(context, index)),
    ),
    ModernRow(
      icon: SailSVGAsset.fileArrowUp,
      title: 'Import File',
      subtitle: 'The key file of another wallet',
      onTap: () => state._addKeyWith((index) => state._addFromFile(context, index)),
    ),
    ModernRow(
      icon: SailSVGAsset.qrCode,
      title: 'Scan QR',
      subtitle: urCameraScanSupported ? 'With the camera' : 'Camera not available here',
      onTap: urCameraScanSupported ? () => state._addKeyWith((index) => state._addFromQr(context, index)) : null,
    ),
  ];

  Widget _wallet(BuildContext context) {
    final k = state._keystores.first;
    return ModernStep(
      title: 'Check Your Wallet',
      text: state._badgeLabel(k),
      onBack: _back,
      locked: _busy,
      error: state._error,
      buttons: [_create()],
      children: [..._keyFacts(context, 0, k), _settingsRow()],
    );
  }

  Widget _create() => ModernButton(
    'Create Wallet',
    loading: state._building || state._leaving,
    onPressed: state._allFilled ? () => state._leaveWith(state._next) : null,
  );

  Widget _settingsRow() => ModernRow(
    icon: SailSVGAsset.settings,
    title: 'Wallet Settings',
    subtitle: 'Descriptor, address type and provider',
    onTap: () async => state._openStep(_SetupStep.settings),
  );

  List<Widget> _keyFacts(BuildContext context, int index, CosignerKeystore k) => [
    ModernSavedRow(
      label: 'Key Name',
      hint: 'Key name',
      value: k.owner,
      onSave: (name) async {
        if (name.isEmpty) {
          return 'Enter a name';
        }
        state._renameSelected(k, name);
        return null;
      },
    ),
    if (k.source == CosignerSource.xpub)
      ModernSavedRow(
        icon: SailSVGAsset.key,
        label: 'xPub',
        hint: 'xpub',
        value: k.xpub,
        onSave: (xpub) async => state._swapXpub(index, xpub),
      ),
    ModernRow(
      icon: SailSVGAsset.copy,
      title: 'Copy xPub',
      subtitle: k.source == CosignerSource.xpub ? null : k.xpub,
      trailing: const SizedBox.shrink(),
      onTap: () => copyValue(context, 'xpub', k.xpub),
    ),
    if (k.held)
      ModernRow(
        icon: SailSVGAsset.eye,
        title: 'View Seed',
        subtitle: 'The words of this key',
        onTap: () => state._viewSeed(context, k),
      ),
    const SizedBox(height: 8),
    _path(),
    if (k.fingerprint != null && k.originPath != null) ...[
      const SizedBox(height: 8),
      ModernValueRow('Origin', '[${k.fingerprint}/${k.originPath}]'),
    ],
    const SizedBox(height: 8),
  ];

  Widget _path() {
    final editable = !state._keystores[state._selectedTab].isHardware;
    return ModernField(
      controller: state._path,
      focusNode: state._pathFocus,
      label: 'Derivation Path',
      hint: "m/84'/0'/0'",
      readOnly: !editable,
      detail: editable ? _pathHelp : _devicePathHelp,
      error: state._pathError,
      onChanged: (path) => state._onPathChanged(state._selectedTab, path),
      trailing: editable
          ? Builder(
              builder: (context) => ModernFieldButton(
                icon: SailSVGAsset.chevronDown,
                tooltip: 'Standard Paths',
                onTap: () => openRowMenu(context, [
                  for (final option in state._pathOptions)
                    SailMenuItem(
                      onSelected: () => unawaited(state._pickPath(state._selectedTab, option.path)),
                      child: SailText.primary13(
                        '${option.path}   ${option.label}',
                        bold: option.path == state._path.text,
                      ),
                    ),
                ]),
              ),
            )
          : null,
    );
  }

  Widget _addressType() => ModernSelect<String>(
    label: 'Address Type',
    options: {for (final type in state._scriptTypes) type: state._addressTypeLabel(type)},
    selected: state._scriptType,
    detail: state._addressTypeNote,
    onChanged: state._changeScriptType,
  );

  Widget _multisig(BuildContext context) => ModernStep(
    title: 'Multisig',
    text: 'Add a key for each cosigner. Software keys hold their seed on disk and sign here; the rest are signed elsewhere.',
    onBack: _back,
    locked: _busy,
    error: state._error,
    buttons: [_create()],
    children: [
      ModernSelect<int>(
        label: 'Signatures to Move Funds',
        options: {for (var m = 1; m <= state._total; m++) m: '$m of ${state._total}'},
        selected: state._threshold,
        onChanged: (m) => state._onQuorumChanged(m, state._total),
      ),
      const SizedBox(height: 8),
      for (final (i, k) in state._keystores.indexed)
        ModernRow(
          icon: k.isFilled ? SailSVGAsset.check : SailSVGAsset.key,
          title: k.owner,
          subtitle: k.isFilled ? state._badgeLabel(k) : 'No key yet',
          onTap: () async {
            state._selectTab(i);
            state._openStep(_SetupStep.key);
          },
        ),
      ModernRow(
        icon: SailSVGAsset.plus,
        title: 'Add a Key',
        trailing: const SizedBox.shrink(),
        onTap: state._total >= _MultisigConfigStepState._maxCosigners ? null : () async => state._addKey(),
      ),
      _settingsRow(),
    ],
  );

  Widget _key(BuildContext context) {
    final index = state._selectedTab;
    final k = state._keystores[index];
    final ready = state._pathError == null;
    final delete = ModernRow(
      icon: SailSVGAsset.trash,
      iconColor: context.sailTheme.colors.error,
      title: 'Delete Key',
      titleColor: context.sailTheme.colors.error,
      trailing: const SizedBox.shrink(),
      onTap: state._total > 1
          ? () async {
              state._removeKey(index);
              state._openStep(_SetupStep.multisig);
            }
          : null,
    );
    if (k.isFilled) {
      return ModernStep(
        title: k.owner,
        text: state._badgeLabel(k),
        onBack: _back,
        locked: _busy,
        error: state._error,
        children: [..._keyFacts(context, index, k), delete],
      );
    }
    Future<void> seed(SeedEntryMode mode) =>
        state._addKeyWith((index) => state._addSoftwareKeystore(context, index, mode: mode));
    return ModernStep(
      title: k.owner,
      onBack: _back,
      locked: _busy,
      error: state._error,
      children: [
        ModernRow(
          icon: SailSVGAsset.plus,
          title: 'Generate New Seed',
          onTap: ready ? () => seed(SeedEntryMode.generate) : null,
        ),
        ModernRow(
          icon: SailSVGAsset.arrowDown,
          title: 'Paste Seed Phrase',
          onTap: ready ? () => seed(SeedEntryMode.importExisting) : null,
        ),
        ..._publicKeyRows(context),
        ModernRow(
          icon: SailSVGAsset.shield,
          title: 'Hardware Wallet',
          onTap: ready ? () => state._addKeyWith((index) => state._addFromDevice(context, index)) : null,
        ),
        delete,
        const SizedBox(height: 8),
        _path(),
      ],
    );
  }

  Widget _settings(BuildContext context) => ModernStep(
    title: 'Wallet Settings',
    text: "Advanced settings. If you don't know what these are, you can safely ignore them.",
    onBack: _back,
    locked: _busy,
    error: state._error,
    children: [
      ModernFields(
        children: [
          ModernField(
            controller: state._descriptor,
            focusNode: state._descriptorFocus,
            label: 'Descriptor',
            hint: "wsh(sortedmulti(2,[fp/48'/1'/0'/2']tpub...,...))",
            lines: 4,
            error: state._descriptorError,
            onChanged: state._onDescriptorChanged,
          ),
          _addressType(),
          ModernSelect<String>(
            label: 'Provider',
            options: {'electrum': 'Electrum', if (state._bitcoinCoreAvailable) 'core': 'Bitcoin Core'},
            selected: state._effectiveProvider,
            onChanged: state._coreAvailable ? state._setProvider : null,
          ),
        ],
      ),
      const SizedBox(height: 8),
      ModernRow(
        icon: SailSVGAsset.fileText,
        title: 'Import File',
        subtitle: 'A multisig config of another wallet',
        onTap: () => state._importConfigFile(context),
      ),
    ],
  );
}

/// Shows the words of a key that is on disk.
class _SeedStep extends StatelessWidget {
  final CosignerKeystore keystore;

  const _SeedStep({required this.keystore});

  @override
  Widget build(BuildContext context) => ModernStep(
    title: '${keystore.owner} Seed',
    text: 'Anyone with these words can spend from this key.',
    onBack: ModernStep.closer(context),
    actions: [
      ModernRoundButton(
        icon: SailSVGAsset.copy,
        tooltip: 'Copy',
        onCard: true,
        onTap: () => copySecretToClipboard(keystore.mnemonic ?? ''),
      ),
    ],
    buttons: [ModernButton('Close', onPressed: ModernStep.closer(context))],
    children: [
      SailMnemonicGrid(
        words: (keystore.mnemonic ?? '').split(' '),
        columns: SailStyleValues.phoneLayout(context) ? 2 : 3,
      ),
    ],
  );
}

/// The descriptors of a multisig wallet that now exists.
class _MultisigExportStep extends StatelessWidget {
  final wmpb.CreateMultisigWalletResponse export;
  final String? coldcardConfig;

  const _MultisigExportStep({required this.export, required this.coldcardConfig});

  @override
  Widget build(BuildContext context) {
    final coldcard = coldcardConfig;
    return ModernStep(
      title: 'Multisig Wallet Created',
      done: true,
      text: 'Back up these descriptors. Paste the command into Bitcoin Core to watch this wallet there.',
      buttons: [ModernButton('Done', onPressed: ModernStep.closer(context))],
      children: [
        _value(context, 'Receive Descriptor', export.receiveDescriptor),
        _value(context, 'Change Descriptor', export.changeDescriptor),
        _value(context, 'Bitcoin Core Import', multisigCoreImportCommand(export)),
        if (coldcard != null) ...[
          _value(context, 'Coldcard Multisig Setup', coldcard),
          ModernRow(
            icon: SailSVGAsset.download,
            title: 'Save Coldcard File',
            trailing: const SizedBox.shrink(),
            onTap: () => _saveColdcardFile(context, coldcard),
          ),
          const ModernText(
            'Save this and import it on the Coldcard once (Settings → Multisig Wallets → '
            'Import). Required before the Coldcard will sign.',
            size: 14,
            maxLines: 6,
          ),
        ],
      ],
    );
  }

  Widget _value(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Row(
          children: [
            Expanded(child: ModernText(label, size: 14, color: context.sailTheme.colors.textSecondary)),
            ModernLink('Copy', onTap: () => copyValue(context, label, value)),
          ],
        ),
        ModernText(value, size: 14, maxLines: 40),
      ],
    ),
  );
}
