import 'package:auto_route/auto_route.dart' hide AutoRouterX;
import 'package:bitwindow/pages/wallet/wallet_checks.dart';
import 'package:bitwindow/providers/check_provider.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/widgets/v2_details.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

class CheckDetailViewModel extends BaseViewModel {
  Logger get log => GetIt.I.get<Logger>();
  final CheckProvider _checkProvider = GetIt.I.get<CheckProvider>();
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();
  final int checkId;

  Cheque? _check;
  bool _isLoading = false;
  @override
  String? modelError;
  String? actionError;
  String? fundError;
  bool _funding = false;
  FundQuote? _fundQuote;
  String? _fundQuotedKey;
  bool _fundQuoting = false;
  bool _sweeping = false;
  SweepQuote? _sweepQuote;
  String? _quotedKey;
  bool _quoting = false;

  Cheque? get check => _check;

  /// Why the last read of the checks of this wallet failed, or null.
  String? get readError => _checkProvider.modelError;

  /// What Sweep Check to Wallet moves and its fee, or null while it is read.
  SweepQuote? get sweepQuote => _sweepQuote;
  bool get isQuoting => _quoting;
  bool get canSweep => !_sweeping && !_quoting;
  bool get isLoading => _isLoading;

  /// What Fund with Wallet pays and its fee, or null while it is read.
  FundQuote? get fundQuote => _fundQuote;
  bool get isFundQuoting => _fundQuoting;
  bool get canFund => !_funding && !_fundQuoting;

  CheckDetailViewModel(this.checkId) {
    _check = _checkProvider.checks.firstWhereOrNull((c) => c.id.toInt() == checkId);
    _loadCheck();
    _checkProvider.addListener(_onCheckProviderChanged);
  }

  void _onCheckProviderChanged() {
    _loadCheck();
  }

  Future<void> _loadCheck() async {
    if (_check == null) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      _check = await _checkProvider.getCheck(checkId);
      modelError = null;
    } catch (e) {
      _check = null;
      modelError = e.toString().contains('cheque not found')
          ? 'Check not found'
          : 'Failed to load check: ${errorReason(e)}';
    }

    _isLoading = false;
    notifyListeners();
    await Future.wait([_quoteSweep(), _quoteFunding()]);
  }

  /// Reads the payment of the sats the check still needs again when they change.
  Future<void> _quoteFunding() async {
    final check = _check;
    final missing = check == null || check.sweptTxid.isNotEmpty ? 0 : checkMissingSats(check);
    final key = missing > 0 ? '${check!.address}:$missing:${check.fundedTxids.join(',')}' : null;
    if (key == _fundQuotedKey || _funding) {
      return;
    }
    _fundQuotedKey = key;
    _fundQuote = null;
    fundError = null;
    if (key == null) {
      notifyListeners();
      return;
    }
    _fundQuoting = true;
    notifyListeners();
    try {
      final quote = await _checkProvider.quoteFunding(check!);
      if (_fundQuotedKey == key) {
        _fundQuote = quote;
      }
    } catch (e) {
      if (_fundQuotedKey == key) {
        _fundQuotedKey = null;
        fundError = 'Failed to read the payment: ${errorReason(e)}';
      }
    } finally {
      if (_fundQuotedKey == key || _fundQuotedKey == null) {
        _fundQuoting = false;
      }
      notifyListeners();
    }
  }

  /// Reads the sweep of the coins on the check again when they change.
  Future<void> _quoteSweep() async {
    final check = _check;
    final holdsCoins = check != null && check.sweptTxid.isEmpty && check.onCheckSats > 0;
    final wif = holdsCoins && check.hasPrivateKeyWif() ? check.privateKeyWif : '';
    final key = wif.isEmpty ? null : '$wif:${check!.onCheckSats}:${check.fundedTxids.join(',')}';
    if (key == _quotedKey || _sweeping) {
      return;
    }
    _quotedKey = key;
    _sweepQuote = null;
    if (key == null) {
      notifyListeners();
      return;
    }
    _quoting = true;
    _setActionError(null);
    try {
      final quote = await _checkProvider.quoteSweep(wif);
      if (_quotedKey == key) {
        _sweepQuote = quote;
        actionError = quote.problem;
      }
    } catch (e) {
      if (_quotedKey == key) {
        _quotedKey = null;
        actionError = 'Failed to read the sweep: ${errorReason(e)}';
      }
    } finally {
      _quoting = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _checkProvider.removeListener(_onCheckProviderChanged);
    super.dispose();
  }

  void copyAddress(BuildContext context) {
    if (_check != null) {
      Clipboard.setData(ClipboardData(text: _check!.address));
      showSailToast(context, 'Address copied to clipboard');
    }
  }

  void copyTxid(BuildContext context, String txid) {
    Clipboard.setData(ClipboardData(text: txid));
    showSailToast(context, 'Transaction ID copied to clipboard');
  }

  /// Pays the quote that the screen shows. With no quote, it reads the
  /// payment again, so the user sees the numbers before a send.
  /// [onDone] runs after the funding transaction is sent.
  Future<void> fundWithWallet(BuildContext context, {required VoidCallback onDone}) async {
    if (_check == null || _funding || _fundQuoting) {
      return;
    }
    final quote = _fundQuote;
    if (quote == null) {
      _fundQuotedKey = null;
      await _quoteFunding();
      return;
    }

    _funding = true;
    fundError = null;
    notifyListeners();
    try {
      final txid = await _checkProvider.fundCheck(quote);

      final network = GetIt.I.get<BitcoinConfProvider>().network;
      GetIt.I.get<NotificationProvider>().add(
        title: 'Transaction Sent',
        content: txid,
        dialogType: DialogType.info,
        links: [NotificationLink(text: 'View Transaction', url: mempoolTxUrl(txid, network))],
      );

      if (!context.mounted) {
        return;
      }
      onDone();
    } catch (e) {
      _fundQuote = null;
      _fundQuotedKey = null;
      fundError = 'Failed to fund check: ${errorReason(e)}';
    } finally {
      _funding = false;
      notifyListeners();
    }
  }

  void _setActionError(String? error) {
    actionError = error;
    notifyListeners();
  }

  /// [onDone] runs after the sweep transaction is sent.
  Future<void> sweepCheck(BuildContext context, {required VoidCallback onDone}) async {
    if (_sweeping || _quoting) {
      return;
    }
    if (!(_sweepQuote?.canSweep ?? false) && (_check?.privateKeyWif.isNotEmpty ?? false)) {
      // After a failed read or a refused quote the user sees the new numbers before a sweep.
      _quotedKey = null;
      await _quoteSweep();
      return;
    }

    _sweeping = true;
    try {
      await _sweepOnce(context, onDone);
    } finally {
      _sweeping = false;
    }
  }

  Future<void> _sweepOnce(BuildContext context, VoidCallback onDone) async {
    if (_check == null || _check!.onCheckSats == 0) {
      return;
    }

    if (!_check!.hasPrivateKeyWif() || _check!.privateKeyWif.isEmpty) {
      _setActionError('Private key not available - wallet may be locked');
      return;
    }

    final quote = _sweepQuote;
    if (quote == null || !quote.canSweep) {
      return;
    }

    _setActionError(null);
    try {
      final txid = (await _checkProvider.sweepCheck(quote)).txid;

      if (!context.mounted) {
        return;
      }

      showSailToast(context, 'Check swept! TXID: ${txid.substring(0, 10)}...');

      onDone();
    } catch (e) {
      if (!context.mounted) {
        return;
      }

      if (e.toString().toLowerCase().contains('wallet is locked')) {
        final isEncrypted = await _walletReader.isWalletEncrypted();
        if (!context.mounted) {
          return;
        }
        if (isEncrypted) {
          await showUnlockWalletDialog(context, message: 'Enter your wallet password to sweep checks');
          if (!context.mounted) {
            return;
          }
          if (_walletReader.isWalletUnlocked) {
            await _sweepOnce(context, onDone);
          }
        } else {
          _setActionError('Backend wallet not initialized. Please restart the app.');
        }
      } else {
        _sweepQuote = null;
        _quotedKey = null;
        _setActionError('Failed to sweep check: ${errorReason(e)}');
      }
    }
  }
}

@RoutePage()
class CheckDetailPage extends StatelessWidget {
  final int checkId;

  const CheckDetailPage({super.key, @PathParam('id') required this.checkId});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<CheckDetailViewModel>.reactive(
      viewModelBuilder: () => CheckDetailViewModel(checkId),
      builder: (context, model, child) {
        final title = model.check == null
            ? 'Check'
            : 'Check for ${formatCheckSats(model.check!.expectedAmountSats.toInt())}';

        return SailScaffold(
          backgroundColor: SailTheme.of(context).colors.background,
          appBar: SailAppBar.build(context, title: SailText.primary20(title)),
          body: Builder(
            builder: (context) {
              if (model.isLoading) {
                return const Center(child: LoadingIndicator());
              }

              if (model.modelError != null || model.check == null) {
                return Center(
                  child: SailColumn(
                    spacing: SailStyleValues.padding16,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SailText.primary15(model.modelError ?? 'Check not found'),
                      SailButton(label: 'Go Back', onPressed: () async => Navigator.of(context).pop()),
                    ],
                  ),
                );
              }

              final check = model.check!;
              final phone = SailStyleValues.phoneLayout(context);
              final swept = check.sweptTxid.isNotEmpty;
              final awaitingFunding = !swept && check.fundedTxids.isEmpty;
              final partlyFunded = !swept && check.fundedTxids.isNotEmpty && !check.funded;
              final colors = context.sailTheme.colors;
              final statusColor = swept
                  ? colors.text.withValues(alpha: 0.5)
                  : check.funded
                  ? colors.success
                  : colors.orange;
              final buttonWidth = phone ? double.infinity : 400.0;

              return SafeArea(
                child: SingleChildScrollView(
                  child: Center(
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 600),
                      padding: EdgeInsets.all(phone ? SailStyleValues.padding16 : SailStyleValues.padding40),
                      child: _PhonePanel(
                        phone: phone,
                        child: SailColumn(
                          spacing: phone ? SailStyleValues.padding16 : SailStyleValues.padding20,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          mainAxisAlignment: MainAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (phone)
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(shape: BoxShape.circle, color: statusColor),
                                  )
                                else
                                  SizedBox(
                                    width: 32,
                                    height: 32,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        Container(
                                          width: 32,
                                          height: 32,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: statusColor.withValues(alpha: 0.2),
                                          ),
                                        ),
                                        Container(
                                          width: 20,
                                          height: 20,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: statusColor.withValues(alpha: 0.5),
                                          ),
                                        ),
                                        Container(
                                          width: 12,
                                          height: 12,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: statusColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                SizedBox(width: phone ? SailStyleValues.padding08 : SailStyleValues.padding12),
                                SailText.primary13(swept ? 'Swept' : _statusLabel(check)),
                              ],
                            ),
                            if (model.readError case final error?)
                              SizedBox(
                                width: buttonWidth,
                                child: SailInlineError('Failed to read the checks: $error'),
                              ),
                            if (!awaitingFunding)
                              SizedBox(
                                width: phone ? double.infinity : 520,
                                child: CheckAmounts(check: check),
                              ),
                            if (awaitingFunding)
                              Container(
                                padding: const EdgeInsets.all(SailStyleValues.padding20),
                                decoration: BoxDecoration(
                                  color: context.sailTheme.colors.backgroundSecondary,
                                  borderRadius: context.sailTheme.chrome.radiusSmall,
                                ),
                                child: QrImageView(
                                  data: check.address,
                                  version: QrVersions.auto,
                                  size: 200,
                                  backgroundColor: context.sailTheme.colors.backgroundSecondary,
                                  eyeStyle: QrEyeStyle(
                                    color: context.sailTheme.colors.text,
                                    eyeShape: QrEyeShape.square,
                                  ),
                                  dataModuleStyle: QrDataModuleStyle(
                                    color: context.sailTheme.colors.text,
                                    dataModuleShape: QrDataModuleShape.square,
                                  ),
                                ),
                              ),
                            if (awaitingFunding && phone)
                              Row(
                                children: [
                                  Expanded(child: SailText.primary13(displayAddress(check.address))),
                                  const SizedBox(width: SailStyleValues.padding08),
                                  CopyButton(text: displayAddress(check.address)),
                                ],
                              ),
                            if (awaitingFunding && !phone)
                              SailRow(
                                spacing: SailStyleValues.padding08,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Flexible(
                                    child: SailText.primary13(
                                      displayAddress(check.address),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                  CopyButton(text: displayAddress(check.address)),
                                ],
                              ),
                            if (!swept &&
                                check.onCheckSats > 0 &&
                                check.hasPrivateKeyWif() &&
                                check.privateKeyWif.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.all(SailStyleValues.padding16),
                                decoration: BoxDecoration(
                                  color: context.sailTheme.colors.backgroundSecondary,
                                  borderRadius: context.sailTheme.chrome.radiusSmall,
                                  border: Border.all(color: context.sailTheme.colors.orange.withValues(alpha: 0.3)),
                                ),
                                child: SailColumn(
                                  spacing: SailStyleValues.padding08,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        SailSVG.icon(SailSVGAsset.iconWarning, width: 16),
                                        const SizedBox(width: SailStyleValues.padding08),
                                        SailText.primary13('Private Key (WIF)', bold: true),
                                      ],
                                    ),
                                    SailText.secondary12(
                                      'Share this private key with the recipient. They can import it into most Bitcoin wallets to access the funds.',
                                    ),
                                    SailRow(
                                      spacing: SailStyleValues.padding08,
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Flexible(
                                          child: SailSelectableText(
                                            check.privateKeyWif,
                                            style: TextStyle(
                                              fontFamily: SailFonts.mono,
                                              fontSize: 12,
                                              color: context.sailTheme.colors.text,
                                            ),
                                          ),
                                        ),
                                        CopyButton(secret: true, text: check.privateKeyWif),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            if (model.fundQuote case final quote? when awaitingFunding || partlyFunded)
                              SizedBox(
                                width: phone ? double.infinity : 520,
                                child: CheckFundPreview(quote: quote),
                              ),
                            if (awaitingFunding || partlyFunded)
                              SizedBox(
                                width: buttonWidth,
                                child: _FundButton(
                                  model: model,
                                  partlyFunded: partlyFunded,
                                  onDone: () => Navigator.of(context).pop(),
                                ),
                              ),
                            if (model.fundError != null && (awaitingFunding || partlyFunded))
                              SizedBox(width: buttonWidth, child: SailInlineError(model.fundError!)),
                            if (model.sweepQuote case final quote?
                                when !swept && check.onCheckSats > 0 && quote.preview.hasFunds)
                              SizedBox(
                                width: phone ? double.infinity : 520,
                                child: CheckSweepPreview(preview: quote.preview),
                              ),
                            if (!swept && check.onCheckSats > 0)
                              SizedBox(
                                width: buttonWidth,
                                child: SailButton(
                                  label: 'Sweep Check to Wallet',
                                  loading: model.isQuoting,
                                  disabled: !model.canSweep,
                                  onPressed: () async =>
                                      model.sweepCheck(context, onDone: () => Navigator.of(context).pop()),
                                ),
                              ),
                            if (model.actionError != null)
                              SizedBox(width: buttonWidth, child: SailInlineError(model.actionError!)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

String formatCheckSats(int sats) => '${(sats / 100000000).toStringAsFixed(8)} ${activeTicker.symbol}';

/// Sweep txid the server stores for a check cashed outside this wallet.
const sweptOutsideTxid = 'swept_externally';

/// The amounts of a funded or swept check, and its sweep transaction.
class CheckAmounts extends StatelessWidget {
  final Cheque check;

  const CheckAmounts({super.key, required this.check});

  @override
  Widget build(BuildContext context) {
    final swept = check.sweptTxid.isNotEmpty;
    final cashed = check.cashedSats.toInt();
    final missing = checkMissingSats(check);
    return SailColumn(
      spacing: SailStyleValues.padding08,
      children: [
        _AmountRow(label: 'Check Amount', value: formatCheckSats(check.expectedAmountSats.toInt())),
        if (swept) ...[
          _AmountRow(label: 'Amount Swept', value: formatCheckSats(cashed)),
          if (check.sweptTxid == sweptOutsideTxid)
            const _AmountRow(label: 'Sweep Transaction', value: 'Cashed outside this wallet')
          else
            _AmountRow(
              label: 'Sweep Transaction',
              value: '${check.sweptTxid.substring(0, 10)}…${check.sweptTxid.substring(check.sweptTxid.length - 7)}',
              copyValue: check.sweptTxid,
            ),
        ] else ...[
          if (cashed > 0) _AmountRow(label: 'Cashed', value: formatCheckSats(cashed)),
          _AmountRow(label: 'On the Check', value: formatCheckSats(check.onCheckSats.toInt())),
          if (missing > 0) _AmountRow(label: 'Still to Fund', value: formatCheckSats(missing)),
        ],
      ],
    );
  }
}

class _AmountRow extends StatelessWidget {
  final String label;
  final String value;
  final String? copyValue;

  const _AmountRow({required this.label, required this.value, this.copyValue});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: SailText.secondary13(label)),
        SailText.primary13(value),
        if (copyValue != null) ...[
          const SizedBox(width: SailStyleValues.padding08),
          CopyButton(text: copyValue!),
        ],
      ],
    );
  }
}

String _statusLabel(Cheque check) => check.funded
    ? 'Funded'
    : check.fundedTxids.isNotEmpty
    ? 'Partially Funded'
    : 'Awaiting Funding';

/// The phone form puts the page content in one panel.
class _PhonePanel extends StatelessWidget {
  final bool phone;
  final Widget child;

  const _PhonePanel({required this.phone, required this.child});

  @override
  Widget build(BuildContext context) => phone ? SailCard(child: child) : child;
}

/// The side panel of one check, opened from a row of the checks table.
class CheckDetailPanel extends StatelessWidget {
  final int checkId;
  final Future<void> Function() onClose;

  const CheckDetailPanel({super.key, required this.checkId, required this.onClose});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<CheckDetailViewModel>.reactive(
      key: ValueKey(checkId),
      viewModelBuilder: () => CheckDetailViewModel(checkId),
      builder: (context, model, child) {
        final check = model.check;
        final title = check == null ? 'Check' : 'Check for ${formatCheckSats(check.expectedAmountSats.toInt())}';
        if (model.isLoading) {
          return SailSidePanel(
            title: title,
            onClose: onClose,
            child: const Center(child: LoadingIndicator()),
          );
        }
        if (model.modelError != null || check == null) {
          return SailSidePanel(
            title: title,
            onClose: onClose,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding32),
              child: SailColumn(
                spacing: SailStyleValues.padding12,
                children: [
                  SailText.primary13(model.modelError ?? 'Check not found'),
                  SailButton(label: 'Go Back', variant: ButtonVariant.secondary, onPressed: onClose),
                ],
              ),
            ),
          );
        }
        return SailSidePanel(
          title: title,
          onClose: onClose,
          menuItems: () => _menu(context, model, check),
          child: _CheckPanelBody(model: model, check: check, onClose: onClose),
        );
      },
    );
  }

  List<SailMenuEntity> _menu(BuildContext context, CheckDetailViewModel model, Cheque check) {
    final swept = check.sweptTxid.isNotEmpty;
    return [
      if (!swept && check.fundedTxids.isNotEmpty && !check.funded)
        SailMenuItem(
          onSelected: () => model.fundWithWallet(context, onDone: onClose),
          child: SailText.primary12('Fund the Rest with Wallet'),
        ),
      SailMenuItem(
        onSelected: () =>
            openUrl(Uri.parse(mempoolAddressUrl(check.address, GetIt.I.get<BitcoinConfProvider>().network))),
        child: SailText.primary12('View on mempool.space'),
      ),
      SailMenuItem(
        onSelected: () => confirmDeleteCheck(context, check, onDeleted: onClose),
        child: SailText.primary12('Delete', color: SailTheme.of(context).colors.error),
      ),
    ];
  }
}

class _CheckPanelBody extends StatelessWidget {
  final CheckDetailViewModel model;
  final Cheque check;
  final Future<void> Function() onClose;

  const _CheckPanelBody({required this.model, required this.check, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final swept = check.sweptTxid.isNotEmpty;
    final awaitingFunding = !swept && check.fundedTxids.isEmpty;
    final partlyFunded = !swept && check.fundedTxids.isNotEmpty && !check.funded;
    final funded = check.hasActualAmountSats() ? check.actualAmountSats.toInt() : 0;
    final cashed = check.cashedSats.toInt();
    final holdsCoins = !swept && check.onCheckSats > 0;
    final missing = checkMissingSats(check);
    final showKey = holdsCoins && check.hasPrivateKeyWif() && check.privateKeyWif.isNotEmpty;

    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelHeadline(value: formatCheckSats(check.expectedAmountSats.toInt())),
        Align(
          alignment: Alignment.centerLeft,
          child: SailStatusPill(label: checkStatusLabel(check), tone: checkStatusTone(check)),
        ),
        if (model.fundQuote case final quote? when awaitingFunding || partlyFunded) CheckFundPreview(quote: quote),
        if (awaitingFunding || partlyFunded)
          _FundButton(model: model, partlyFunded: partlyFunded, onDone: () => onClose()),
        if (model.fundError != null && (awaitingFunding || partlyFunded)) SailInlineError(model.fundError!),
        if (model.sweepQuote case final quote? when holdsCoins && quote.preview.hasFunds)
          CheckSweepPreview(preview: quote.preview),
        if (holdsCoins)
          SailButton(
            label: 'Sweep Check to Wallet',
            loading: model.isQuoting,
            disabled: !model.canSweep,
            onPressed: () async => model.sweepCheck(context, onDone: () => onClose()),
          ),
        if (model.actionError != null) SailInlineError(model.actionError!),
        if (awaitingFunding) ...[
          const SailDetailHeading('Address'),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              Center(
                child: QrImageView(
                  data: check.address,
                  version: QrVersions.auto,
                  size: 200,
                  backgroundColor: colors.background,
                  eyeStyle: QrEyeStyle(color: colors.text, eyeShape: QrEyeShape.square),
                  dataModuleStyle: QrDataModuleStyle(color: colors.text, dataModuleShape: QrDataModuleShape.square),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: SailText.primary13(displayAddress(check.address), overflow: null)),
                  const SizedBox(width: SailStyleValues.padding08),
                  CopyButton(text: displayAddress(check.address)),
                ],
              ),
            ],
          ),
        ],
        if (showKey) ...[
          Row(
            children: [
              SailSVG.fromAsset(SailSVGAsset.circleAlert, width: 14, height: 14, color: colors.orange),
              const SizedBox(width: SailStyleValues.padding08),
              SailText.primary13('Private Key (WIF)', bold: true),
            ],
          ),
          SailDetailGroup(
            fill: SailDetailFill.canvas,
            children: [
              SailText.secondary12(
                'Share this private key with the recipient. They can import it into most Bitcoin wallets to access the funds.',
              ),
              Row(
                children: [
                  Expanded(
                    child: SailSelectableText(
                      check.privateKeyWif,
                      style: TextStyle(fontFamily: SailFonts.mono, fontSize: 12, color: colors.text),
                    ),
                  ),
                  const SizedBox(width: SailStyleValues.padding08),
                  CopyButton(secret: true, text: check.privateKeyWif),
                ],
              ),
            ],
          ),
        ],
        const SailDetailHeading('Details'),
        SailDetailGroup(
          fill: SailDetailFill.canvas,
          children: [
            SailDetailLine(wrap: true, label: 'Created', value: formatCheckDate(check)),
            SailDetailLine(wrap: true, label: 'Address', value: shortHash(displayAddress(check.address))),
            SailDetailLine(
              wrap: true,
              label: 'Expected Amount',
              value: formatCheckSats(check.expectedAmountSats.toInt()),
            ),
            SailDetailLine(
              wrap: true,
              label: 'Funded Amount',
              value: check.fundedTxids.isNotEmpty && check.hasActualAmountSats() ? formatCheckSats(funded) : '-',
            ),
            if (!swept && cashed > 0) ...[
              SailDetailLine(wrap: true, label: 'Cashed', value: formatCheckSats(cashed)),
              SailDetailLine(wrap: true, label: 'On the Check', value: formatCheckSats(check.onCheckSats.toInt())),
            ],
            if (!swept && check.fundedTxids.isNotEmpty && missing > 0)
              SailDetailLine(wrap: true, label: 'Still to Fund', value: formatCheckSats(missing)),
            if (swept && check.sweptTxid == sweptOutsideTxid)
              const SailDetailLine(wrap: true, label: 'Sweep Transaction', value: 'Cashed outside this wallet'),
            if (swept && check.sweptTxid != sweptOutsideTxid)
              SailDetailLine(
                wrap: true,
                label: 'Sweep Transaction',
                value: shortHash(check.sweptTxid),
                trailing: CopyButton(text: check.sweptTxid),
              ),
          ],
        ),
      ],
    );
  }
}

/// What a sweep of the check moves, its fee and what the wallet receives.
class CheckSweepPreview extends StatelessWidget {
  final SweepPreview preview;

  const CheckSweepPreview({super.key, required this.preview});

  @override
  Widget build(BuildContext context) {
    return SailDetailGroup(
      fill: SailDetailFill.canvas,
      children: [
        SailDetailLine(wrap: true, label: 'On the Check', value: formatCheckSats(preview.amountSats)),
        SailDetailLine(wrap: true, label: 'Network Fee', value: formatCheckSats(preview.feeSats)),
        SailDetailLine(wrap: true, label: 'You Receive', value: formatCheckSats(preview.receiveSats)),
      ],
    );
  }
}

/// What Fund with Wallet pays to the check, its fee, and what leaves the wallet.
class CheckFundPreview extends StatelessWidget {
  final FundQuote quote;

  const CheckFundPreview({super.key, required this.quote});

  @override
  Widget build(BuildContext context) {
    return SailDetailGroup(
      fill: SailDetailFill.canvas,
      children: [
        SailDetailLine(wrap: true, label: 'To the Check', value: formatCheckSats(quote.amountSats)),
        SailDetailLine(wrap: true, label: 'Network Fee', value: formatCheckSats(quote.feeSats)),
        SailDetailLine(wrap: true, label: 'From Your Wallet', value: formatCheckSats(quote.totalSats)),
      ],
    );
  }
}

/// Fund with Wallet, or Fund the Rest with Wallet for a check that holds part of its amount.
class _FundButton extends StatelessWidget {
  final CheckDetailViewModel model;
  final bool partlyFunded;
  final VoidCallback onDone;

  const _FundButton({required this.model, required this.partlyFunded, required this.onDone});

  @override
  Widget build(BuildContext context) {
    return SailButton(
      label: partlyFunded ? 'Fund the Rest with Wallet' : 'Fund with Wallet',
      variant: partlyFunded ? ButtonVariant.secondary : ButtonVariant.primary,
      loading: model.isFundQuoting,
      disabled: !model.canFund,
      onPressed: () async => model.fundWithWallet(context, onDone: onDone),
    );
  }
}

String checkStatusLabel(Cheque check) => check.sweptTxid.isNotEmpty ? 'Swept' : _statusLabel(check);

SailStatusTone checkStatusTone(Cheque check) {
  if (check.sweptTxid.isNotEmpty) {
    return SailStatusTone.neutral;
  }
  return check.funded ? SailStatusTone.success : SailStatusTone.warning;
}

String formatCheckDate(Cheque check) => formatChequeDate(check.createdAt);

/// Asks to delete [check], then deletes it. A funded check that is not swept shows a toast and stays.
Future<void> confirmDeleteCheck(BuildContext context, Cheque check, {Future<void> Function()? onDeleted}) async {
  if (check.onCheckSats > 0 && check.sweptTxid.isEmpty) {
    showSailToast(context, 'Cannot delete funded check. Sweep the funds first.');
    return;
  }

  final confirmed = context.sailTheme.isClassic
      ? await _askDeleteCheck(context, check)
      : await confirmInPanel(
          context,
          title: 'Delete Check',
          text: [_deleteCheckText, if (_mayHoldCoins(check)) _keepKeyText].join('\n\n'),
          action: 'Delete',
          destructive: true,
        );

  if (confirmed != true || !context.mounted) {
    return;
  }
  try {
    await GetIt.I.get<CheckProvider>().deleteCheck(check.id.toInt());
  } on WalletException catch (e) {
    if (context.mounted) {
      showSailToast(context, 'Could not delete the check: ${e.message}');
    }
    return;
  }
  if (!context.mounted) {
    return;
  }
  showSailToast(context, 'Check deleted successfully');
  await onDeleted?.call();
}

const _deleteCheckText = 'Are you sure you want to delete this check?';
const _keepKeyText = 'Make sure you have backed up the private key if funds were sent to this address.';

/// True for a check that shows no coins, but whose address can hold some.
bool _mayHoldCoins(Cheque check) => check.fundedTxids.isEmpty || check.hasSweptTxid();

Future<bool?> _askDeleteCheck(BuildContext context, Cheque check) => showThemedDialog<bool>(
  context: context,
  builder: (context) => SailDialog(
    title: 'Delete Check',
    withCloseButton: true,
    action: SailDialogAction(
      label: 'Delete',
      variant: ButtonVariant.destructive,
      onPressed: () async => Navigator.of(context).pop(true),
    ),
    child: SailColumn(
      spacing: SailStyleValues.padding12,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.secondary13(_deleteCheckText),
        if (_mayHoldCoins(check))
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(SailStyleValues.padding12),
            decoration: BoxDecoration(
              color: context.sailTheme.colors.background,
              borderRadius: context.sailTheme.chrome.radius,
            ),
            child: SailText.primary13(_keepKeyText, overflow: null),
          ),
      ],
    ),
  ),
);
