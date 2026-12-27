import 'dart:async';

import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/widgets/modern_hd_explorer.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

class HDWalletTab extends StatelessWidget {
  const HDWalletTab({super.key});

  @override
  Widget build(BuildContext context) => context.sailTheme.isClassic ? const _HDWalletView() : const ModernHDExplorer();
}

class _HDWalletView extends StatelessWidget {
  const _HDWalletView();

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<HDWalletViewModel>.reactive(
      viewModelBuilder: () => HDWalletViewModel(),
      builder: (context, model, child) {
        if (SailStyleValues.phoneLayout(context)) {
          return SingleChildScrollView(
            child: SailColumn(
              spacing: SailStyleValues.padding16,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PhoneControlsCard(model: model),
                _AddressesSection(model: model),
              ],
            ),
          );
        }
        return SailPageWithPanel(
          panel: _ControlsPanel(model: model),
          child: _AddressesSection(model: model),
        );
      },
    );
  }
}

/// The seed form and the keys, in the fixed panel at the right of the desktop page.
class _ControlsPanel extends StatelessWidget {
  final HDWalletViewModel model;

  const _ControlsPanel({required this.model});

  @override
  Widget build(BuildContext context) {
    final empty = model.mnemonicController.text.isEmpty;
    return SailSidePanel(
      title: 'HD Wallet Explorer',
      panelWidth: 480,
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.errorMessage != null) SailInlineError(model.errorMessage!),
          Row(
            children: [
              Expanded(child: SailText.primary13('Mnemonic Seed', bold: true)),
              SailButton(
                label: model.hideSecrets ? 'Show' : 'Hide',
                onPressed: () async => model.toggleSecretVisibility(),
                variant: ButtonVariant.outline,
              ),
              const SizedBox(width: SailStyleValues.padding08),
              SailRowMenuButton(
                items: () => [
                  SailMenuItem(onSelected: model.useWalletMnemonic, child: SailText.primary12('Use Wallet')),
                  SailMenuItem(onSelected: model.generateRandomMnemonic, child: SailText.primary12('Random')),
                  if (!empty) ...[
                    SailMenuItem(
                      onSelected: () => model.copyMnemonic(context),
                      child: SailText.primary12('Copy'),
                    ),
                    SailMenuItem(onSelected: model.clearAll, child: SailText.primary12('Clear')),
                  ],
                ],
              ),
            ],
          ),
          _MnemonicField(model: model),
          SailText.primary13('Derivation Path', bold: true),
          SailTextField(
            controller: model.derivationPathController,
            hintText: model.defaultDerivationPath,
            size: TextFieldSize.small,
          ),
          SailButton(
            label: 'Derive Addresses',
            onPressed: !model.canDeriveAddresses ? null : model.deriveAddresses,
            variant: model.canDeriveAddresses ? ButtonVariant.primary : ButtonVariant.secondary,
          ),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              for (final (label, value, secret) in model.keyRows)
                SailStackedDetail(
                  monospace: false,
                  label: '$label:',
                  value: model.displayKey(value, secret),
                  onCopy: value.isEmpty ? null : () => model.copyToClipboard(context, value, label, secret: secret),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MnemonicField extends StatelessWidget {
  final HDWalletViewModel model;

  const _MnemonicField({required this.model});

  @override
  Widget build(BuildContext context) {
    return SailTextField(
      controller: model.mnemonicController,
      hintText: 'Enter mnemonic seed phrase',
      obscureText: model.hideSecrets,
      size: TextFieldSize.small,
    );
  }
}

class _PhoneControlsCard extends StatelessWidget {
  final HDWalletViewModel model;

  const _PhoneControlsCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final empty = model.mnemonicController.text.isEmpty;
    return SailCard(
      title: 'HD Wallet Explorer',
      error: model.errorMessage,
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailText.primary13('Mnemonic Seed'),
          SailRow(
            spacing: SailStyleValues.padding08,
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              SailButton(
                label: 'Use Wallet',
                onPressed: model.useWalletMnemonic,
                variant: ButtonVariant.secondary,
                small: true,
              ),
              SailButton(
                label: 'Random',
                onPressed: model.generateRandomMnemonic,
                variant: ButtonVariant.secondary,
                small: true,
              ),
            ],
          ),
          _MnemonicField(model: model),
          SailRow(
            spacing: SailStyleValues.padding08,
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              SailButton(
                label: 'Copy',
                onPressed: empty ? null : () async => await model.copyMnemonic(context),
                variant: ButtonVariant.secondary,
                small: true,
              ),
              SailButton(
                label: 'Clear',
                onPressed: empty ? null : () async => model.clearAll(),
                variant: ButtonVariant.secondary,
                small: true,
              ),
              SailButton(
                label: model.hideSecrets ? 'Show' : 'Hide',
                onPressed: () async => model.toggleSecretVisibility(),
                variant: ButtonVariant.secondary,
                small: true,
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: SailTextField(
                  label: 'Derivation Path',
                  controller: model.derivationPathController,
                  hintText: model.defaultDerivationPath,
                  size: TextFieldSize.small,
                ),
              ),
              const SizedBox(width: SailStyleValues.padding12),
              SailButton(
                label: 'Derive Addresses',
                onPressed: !model.canDeriveAddresses ? null : model.deriveAddresses,
                variant: model.canDeriveAddresses ? ButtonVariant.primary : ButtonVariant.secondary,
              ),
            ],
          ),
          SailColumn(
            spacing: 0,
            withDivider: true,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (label, value, secret) in model.keyRows)
                SailStackedValueRow(
                  label: label,
                  value: model.displayKey(value, secret),
                  strongLabel: true,
                  action: SailButton(
                    label: 'Copy',
                    variant: ButtonVariant.ghost,
                    small: true,
                    onPressed: value.isEmpty
                        ? null
                        : () async => await model.copyToClipboard(context, value, label, secret: secret),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AddressesSection extends StatelessWidget {
  final HDWalletViewModel model;

  const _AddressesSection({required this.model});

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    final controls = [
      SailButton(
        label: model.hidePrivateKeys ? 'Show Private Keys' : 'Hide Private Keys',
        onPressed: () async => model.togglePrivateKeyVisibility(),
        variant: phone ? ButtonVariant.secondary : ButtonVariant.ghost,
        small: phone,
      ),
      if (phone) const Spacer() else const SizedBox(width: SailStyleValues.padding16),
      SailButton(
        label: 'Prev',
        onPressed: model.canGoPrevious ? () async => await model.changePage(false) : null,
        variant: phone ? ButtonVariant.secondary : ButtonVariant.ghost,
        small: phone,
      ),
      const SizedBox(width: SailStyleValues.padding08),
      SailText.primary13('Page ${model.currentPage + 1}'),
      const SizedBox(width: SailStyleValues.padding08),
      SailButton(
        label: 'Next',
        onPressed: model.canGoNext ? () async => await model.changePage(true) : null,
        variant: phone ? ButtonVariant.secondary : ButtonVariant.ghost,
        small: phone,
      ),
    ];
    final table = ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, child) => AddressTable(
        entries: model.derivedEntries,
        hidePrivateKeys: model.hidePrivateKeys,
        showWalletUse: model.walletTracksKeys,
        shrinkWrap: phone,
      ),
    );
    return SailCard(
      title: 'Derived Addresses',
      subtitle: '${model.derivedEntries.length} address(es)',
      bottomPadding: false,
      widgetHeaderEnd: phone ? null : Row(mainAxisSize: MainAxisSize.min, children: controls),
      child: phone
          ? SailColumn(
              spacing: SailStyleValues.padding08,
              children: [
                Row(children: controls),
                table,
              ],
            )
          : table,
    );
  }
}

class HDWalletViewModel extends BaseViewModel {
  WalletReaderProvider get _reader => GetIt.I.get<WalletReaderProvider>();
  BalanceProvider get _balance => GetIt.I.get<BalanceProvider>();
  final TextEditingController mnemonicController = TextEditingController();
  BitcoinConfProvider get _conf => GetIt.I.get<BitcoinConfProvider>();
  late final TextEditingController derivationPathController = TextEditingController(text: defaultDerivationPath);

  /// The BIP84 receive chain of the wallet on the active network.
  String get defaultDerivationPath => "m/84'/${_conf.usesMainnetParams ? 0 : 1}'/0'/0";

  List<HDWalletEntry> _derivedEntries = [];
  String? _errorMessage;
  int _currentPage = 0;
  // The page of the last request. A refresh reads it, so it does not undo a page change.
  int _askedPage = 0;
  static const int _entriesPerPage = 20;

  String _masterSeed = '';
  String _xpriv = '';
  String _xpub = '';
  String _bip47PaymentCode = '';
  String _watchDescriptor = '';
  bool _walletTracksKeys = false;
  // The mnemonic and the path that the keys on the screen come from.
  String? _shownMnemonic;
  String? _shownPath;
  // An answer from an older run, or from before Clear, must not show its keys.
  int _exploreRun = 0;
  bool _hideSecrets = true;
  bool _hidePrivateKeys = true;

  // The orchestrator explores this wallet by its stored seed, so its passphrase counts.
  String? _walletId;
  String _walletMnemonic = '';

  // Getters
  List<HDWalletEntry> get derivedEntries => _derivedEntries;
  String? get errorMessage => _errorMessage;
  int get currentPage => _currentPage;
  String get masterSeed => _masterSeed;
  String get xpriv => _xpriv;
  String get xpub => _xpub;
  String get bip47PaymentCode => _bip47PaymentCode;
  String get watchDescriptor => _watchDescriptor;

  /// True when the rows are keys of a chain of the active wallet, so each row has its use.
  bool get walletTracksKeys => _walletTracksKeys;
  bool get hideSecrets => _hideSecrets;
  bool get hidePrivateKeys => _hidePrivateKeys;
  bool get hasMnemonic => mnemonicController.text.trim().isNotEmpty;
  bool get canGoPrevious => _currentPage > 0 && _derivedEntries.isNotEmpty;
  bool get canGoNext => _derivedEntries.isNotEmpty;
  bool get canDeriveAddresses => hasMnemonic && derivationPathController.text.trim().isNotEmpty;
  bool get _exploresWallet => _walletId != null && mnemonicController.text.trim() == _walletMnemonic;

  /// Each key of the seed: its name, its value, and if it is a secret.
  List<(String, String, bool)> get keyRows => [
    ('BIP47 Payment Code', bip47PaymentCode, false),
    ('Master Seed', masterSeed, true),
    ('XPRIV', xpriv, true),
    ('XPUB', xpub, false),
    ('Watch Descriptor', watchDescriptor, false),
  ];

  /// [value], or dots while the secrets are hidden.
  String displayKey(String value, bool secret) => secret && hideSecrets && value.isNotEmpty ? _hiddenKey * 2 : value;

  OrchestratorWalletRPC get _orchestratorWallet => GetIt.I.get<OrchestratorRPC>().wallet;

  HDWalletViewModel() {
    mnemonicController.addListener(_onInputChange);
    derivationPathController.addListener(_onInputChange);
    _reader.addListener(_onWalletChange);
    _balance.addListener(_onBalanceChange);
  }

  // Each payment to or from the wallet changes its balance and the use of its keys.
  void _onBalanceChange() {
    if (!_walletTracksKeys) {
      return;
    }
    unawaited(_explore(_askedPage).then((_) => notifyListeners()));
  }

  // Keys of another mnemonic or path must not stay on the screen.
  void _onInputChange() {
    if (_shownMnemonic != null && !_inputsAre(_shownMnemonic!, _shownPath!)) {
      _dropKeys();
    }
    notifyListeners();
  }

  bool _inputsAre(String mnemonic, String path) =>
      mnemonicController.text.trim() == mnemonic && derivationPathController.text.trim() == path;

  void _dropKeys() {
    _exploreRun++;
    _shownMnemonic = null;
    _shownPath = null;
    _masterSeed = '';
    _xpriv = '';
    _xpub = '';
    _bip47PaymentCode = '';
    _watchDescriptor = '';
    _walletTracksKeys = false;
    _derivedEntries = [];
    _currentPage = 0;
    _askedPage = 0;
  }

  void _onWalletChange() {
    final active = _reader.activeWallet?.id;
    if (_walletId == null || active == _walletId) {
      return;
    }
    // A seed that the user typed is not of the old wallet, so it stays until a lock.
    if (active != null && hasMnemonic && !_exploresWallet) {
      _walletId = active;
      _walletMnemonic = '';
      return;
    }
    clearAll();
    derivationPathController.text = defaultDerivationPath;
  }

  Future<void> useWalletMnemonic() async {
    _errorMessage = null;
    final wallet = _reader.activeWallet;
    if (wallet == null) {
      _errorMessage = "Couldn't load wallet mnemonic";
      notifyListeners();
      return;
    }

    final run = ++_exploreRun;
    try {
      final explored = await _orchestratorWallet.exploreSeed(
        walletId: wallet.id,
        basePath: '',
        startIndex: 0,
        count: 0,
      );
      if (run != _exploreRun || _reader.activeWallet?.id != wallet.id) {
        return;
      }
      _hideSecrets = true;
      _hidePrivateKeys = true;
      _walletId = wallet.id;
      _walletMnemonic = explored.mnemonic;
      mnemonicController.text = explored.mnemonic;
      derivationPathController.text = explored.basePath;
    } catch (e) {
      if (run == _exploreRun) {
        _errorMessage = 'Error loading wallet mnemonic: ${extractConnectException(e)}';
      }
    } finally {
      notifyListeners();
    }
  }

  Future<void> generateRandomMnemonic() async {
    _errorMessage = null;

    try {
      final mnemonic = await _orchestratorWallet.generateMnemonic();
      _hideSecrets = true;
      _hidePrivateKeys = true;
      mnemonicController.text = mnemonic;
    } catch (e) {
      _errorMessage = 'Error generating random mnemonic: ${extractConnectException(e)}';
    } finally {
      notifyListeners();
    }
  }

  Future<void> deriveAddresses() async {
    final mnemonic = mnemonicController.text.trim();
    if (mnemonic.isEmpty) {
      _errorMessage = 'Please enter a mnemonic seed phrase';
      notifyListeners();
      return;
    }

    await _explore(0);
    notifyListeners();
  }

  /// Shows the keys of [page]. A failure keeps the page on the screen, without its use.
  Future<void> _explore(int page) async {
    final mnemonic = mnemonicController.text.trim();
    final path = derivationPathController.text.trim();
    final run = ++_exploreRun;
    _askedPage = page;
    _errorMessage = null;
    try {
      final walletId = _exploresWallet ? _walletId! : '';
      final explored = await _orchestratorWallet.exploreSeed(
        mnemonic: walletId.isEmpty ? mnemonic : '',
        walletId: walletId,
        basePath: path,
        startIndex: page * _entriesPerPage,
        count: _entriesPerPage,
      );
      if (run != _exploreRun || !_inputsAre(mnemonic, path)) {
        return;
      }
      _shownMnemonic = mnemonic;
      _shownPath = path;
      _currentPage = page;
      _masterSeed = explored.seedHex;
      _xpriv = explored.xprv;
      _xpub = explored.xpub;
      _bip47PaymentCode = explored.bip47PaymentCode;
      _watchDescriptor = explored.watchDescriptor;
      _walletTracksKeys = explored.walletTracksKeys;
      _derivedEntries = [
        for (final key in explored.keys)
          HDWalletEntry(
            path: key.path,
            address: key.address,
            publicKey: key.publicKey,
            privateKey: key.wif,
            used: key.useKnown ? key.used : null,
            balanceSats: key.useKnown ? key.balanceSats.toInt() : null,
          ),
      ];
      if (explored.useError.isNotEmpty) {
        _errorMessage = "Couldn't read Used and Balance: ${explored.useError}";
      }
    } catch (e) {
      if (run == _exploreRun) {
        _derivedEntries = [for (final entry in _derivedEntries) entry.withoutUse()];
        _errorMessage = 'Error deriving keys: ${extractConnectException(e)}';
      }
    }
  }

  Future<void> changePage(bool next) async {
    if (!next && _currentPage == 0) {
      return;
    }
    await _explore(next ? _currentPage + 1 : _currentPage - 1);
    notifyListeners();
  }

  void clearAll() {
    _walletId = null;
    _walletMnemonic = '';
    _hideSecrets = true;
    _hidePrivateKeys = true;
    _dropKeys();
    mnemonicController.clear();
    _errorMessage = null;

    notifyListeners();
  }

  void toggleSecretVisibility() {
    _hideSecrets = !_hideSecrets;
    notifyListeners();
  }

  void togglePrivateKeyVisibility() {
    _hidePrivateKeys = !_hidePrivateKeys;
    notifyListeners();
  }

  Future<void> copyMnemonic(BuildContext context) async {
    await copySecretToClipboard(mnemonicController.text);
    if (context.mounted) {
      showSailToast(context, 'Mnemonic copied to clipboard');
    }
  }

  Future<void> copyToClipboard(BuildContext context, String text, String label, {bool secret = false}) async {
    if (secret) {
      await copySecretToClipboard(text);
    } else {
      await Clipboard.setData(ClipboardData(text: text));
    }
    if (context.mounted) {
      showSailToast(context, '${label.replaceAll(':', '')} copied to clipboard');
    }
  }

  @override
  void dispose() {
    _reader.removeListener(_onWalletChange);
    _balance.removeListener(_onBalanceChange);
    mnemonicController.removeListener(_onInputChange);
    derivationPathController.removeListener(_onInputChange);
    mnemonicController.dispose();
    derivationPathController.dispose();
    super.dispose();
  }
}

class AddressTable extends StatelessWidget {
  final List<HDWalletEntry> entries;
  final bool hidePrivateKeys;
  // Adds the Used and Balance columns, from the wallet that watches the keys.
  final bool showWalletUse;
  final bool shrinkWrap;

  const AddressTable({
    super.key,
    required this.entries,
    required this.hidePrivateKeys,
    this.showWalletUse = false,
    this.shrinkWrap = true,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _table(context, narrow: showWalletUse && constraints.maxWidth < 560),
  );

  Widget _table(BuildContext context, {required bool narrow}) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final privateKeyColumn = showWalletUse ? 5 : 3;
    final showPrivateKeys = !showWalletUse || !hidePrivateKeys;
    return SailTable(
      phoneColumns: [0, 1, if (showWalletUse) 3, if (!hidePrivateKeys) privateKeyColumn],
      getRowId: (index) => entries.isEmpty ? 'empty$index' : entries[index].path,
      shrinkWrap: shrinkWrap,
      headerBuilder: (context) => [
        const SailTableHeaderCell(name: 'Path'),
        const SailTableHeaderCell(name: 'Address'),
        if (showWalletUse) ...[
          const SailTableHeaderCell(name: 'Used'),
          const SailTableHeaderCell(name: 'Balance'),
        ],
        const SailTableHeaderCell(name: 'Public Key'),
        if (showPrivateKeys) const SailTableHeaderCell(name: 'Private Key (WIF)'),
      ],
      rowBuilder: (context, row, selected) {
        final entry = entries[row];
        return [
          SailTableCell(
            value: narrow ? _chainPath(entry.path) : entry.path,
            copyValue: entry.path,
            monospace: true,
            hugContent: true,
          ),
          _middleCutCell(displayAddress(entry.address), fill: !showWalletUse),
          if (showWalletUse) ...[
            SailTableCell(
              value: switch (entry.used) {
                true => 'Yes',
                false => 'No',
                null => '—',
              },
              hugContent: true,
            ),
            SailTableCell(
              value: switch (entry.balanceSats) {
                final sats? => formatter.formatSats(sats),
                null => '—',
              },
              monospace: true,
              hugContent: true,
            ),
          ],
          _middleCutCell(entry.publicKey),
          if (showPrivateKeys)
            hidePrivateKeys
                ? SailTableCell(value: '•' * _keyPreviewLength, monospace: true, hugContent: true)
                : _keyCell(entry.privateKey),
        ];
      },
      rowCount: entries.isEmpty ? 0 : entries.length,
      emptyPlaceholder: 'Enter a mnemonic and derivation path to derive addresses',
    );
  }
}

const _hiddenKey = '••••••••••••••••';
const _keyPreviewLength = 12;

/// The chain and the index of [path], for a table with no room for the account.
String _chainPath(String path) => '…/${path.split('/').reversed.take(2).toList().reversed.join('/')}';

/// A private key cell, [_keyPreviewLength] characters wide, that ends with an ellipsis; a copy gives the full key.
SailTableCell _keyCell(String key) => SailTableCell(
  value: key.characters.take(_keyPreviewLength).toString(),
  copyValue: key,
  monospace: true,
  hugContent: true,
  child: SailText.primary13(key, monospace: true, overflow: TextOverflow.ellipsis),
);

/// An address or public key cell that keeps both ends; a copy gives the full value.
SailTableCell _middleCutCell(String value, {bool fill = false}) {
  final cut = middleEllipsis(value, keep: 7);
  return SailTableCell(
    value: cut,
    copyValue: value,
    monospace: true,
    fill: fill,
    hugContent: !fill,
    child: SailText.primary13(cut, monospace: true, overflow: TextOverflow.ellipsis),
  );
}

class HDWalletEntry {
  final String path;
  final String address;
  final String publicKey;
  final String privateKey;
  // If a transaction pays to the address, and what it holds. Null when the wallet did not read it.
  final bool? used;
  final int? balanceSats;

  HDWalletEntry({
    required this.path,
    required this.address,
    required this.publicKey,
    required this.privateKey,
    this.used,
    this.balanceSats,
  });

  HDWalletEntry withoutUse() =>
      HDWalletEntry(path: path, address: address, publicKey: publicKey, privateKey: privateKey);
}
