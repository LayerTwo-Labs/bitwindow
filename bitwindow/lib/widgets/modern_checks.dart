import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/cash_check_page.dart';
import 'package:bitwindow/pages/wallet/check_detail_page.dart';
import 'package:bitwindow/pages/wallet/create_check_page.dart';
import 'package:bitwindow/pages/wallet/wallet_checks.dart';
import 'package:bitwindow/providers/check_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/widgets/modern_private_key.dart';
import 'package:bitwindow/widgets/no_wallet_card.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

String _amount(int sats) => GetIt.I.get<FormatterProvider>().formatSats(sats);

bool _swept(Cheque check) => check.sweptTxid.isNotEmpty;

bool _needsFunds(Cheque check) => !_swept(check) && !check.funded;

bool _holdsCoins(Cheque check) => !_swept(check) && check.onCheckSats > 0;

String _statusOf(Cheque check) => _swept(check)
    ? 'Swept'
    : check.funded
    ? 'Funded'
    : check.fundedTxids.isNotEmpty
    ? 'Partly funded'
    : 'Unfunded';

String? _dayOf(Cheque check) => check.createdAt.seconds == 0 ? null : formatDay(check.createdAt.toDateTime().toLocal());

String _fundLabel(Cheque check) => check.fundedTxids.isEmpty ? 'Fund with Wallet' : 'Fund the Rest with Wallet';

Future<void> _openExplorer(Cheque check) =>
    openUrl(Uri.parse(mempoolAddressUrl(check.address, GetIt.I.get<BitcoinConfProvider>().network)));

/// Opens the form for a new check: a panel in Modern, a page in Classic.
Future<void> openWriteCheck(BuildContext context) => context.sailTheme.isClassic
    ? GetIt.I.get<AppRouter>().push(const CreateCheckRoute())
    : ModernColumns.show(
        context,
        id: 'write_check',
        ofWallet: true,
        phonePage: true,
        (context, close) => WriteCheckPanel(close: close),
      );

Future<void> _openCashCheck(BuildContext context) => ModernColumns.show(
  context,
  id: 'cash_check',
  ofWallet: true,
  phonePage: true,
  (context, close) => CashCheckPanel(close: close),
);

/// The Checks page of the L1 wallet.
class ChecksView extends StatelessWidget {
  const ChecksView({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ChecksTabViewModel>.reactive(
    viewModelBuilder: ChecksTabViewModel.new,
    onViewModelReady: (model) => model.refresh(),
    builder: (context, model, _) => ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) => ModernToolPage(
        title: 'Checks',
        children: (context) => [
          ModernActionRow(
            children: [
              ModernAction(
                key: const ValueKey('check_write'),
                icon: SailSVGAsset.iconPen,
                label: 'Write a Check',
                onTap: () => openWriteCheck(context),
              ),
              ModernAction(
                key: const ValueKey('check_cash'),
                icon: SailSVGAsset.arrowDown,
                label: 'Cash a Check',
                onTap: () => _openCashCheck(context),
              ),
            ],
          ),
          ModernListSliver(
            title: 'Your Checks',
            error: model.modelError,
            loadingText: model.read || model.checks.isNotEmpty ? null : 'Loading checks',
            emptyText: 'Checks let you transfer ${activeTicker.name} to anyone. The recipient can cash a check later.',
            itemCount: model.checks.length,
            itemBuilder: (context, i) => _CheckRow(model.checks[i]),
          ),
        ],
      ),
    ),
  );
}

class _CheckRow extends StatelessWidget {
  final Cheque check;

  const _CheckRow(this.check);

  Future<void> _open(BuildContext context, {bool toggle = true}) => ModernColumns.show(
    context,
    id: 'check_${check.id}',
    toggle: toggle,
    ofWallet: true,
    phonePage: true,
    (context, close) => CheckPanel(checkId: check.id.toInt(), close: close),
  );

  @override
  Widget build(BuildContext context) => GestureDetector(
    onSecondaryTapUp: (_) => openRowMenu(context, [
      SailMenuItem(
        onSelected: () => _open(context, toggle: false),
        child: SailText.primary12(check.fundedTxids.isEmpty ? 'Fund Check' : 'View Details'),
      ),
      SailMenuItem(onSelected: () => _openExplorer(check), child: SailText.primary12('View on mempool.space')),
      SailMenuItem(
        onSelected: () => confirmDeleteCheck(context, check),
        child: SailText.primary12('Delete', color: context.sailTheme.colors.error),
      ),
    ]),
    child: ModernRow(
      key: ValueKey('check_${check.id}'),
      icon: SailSVGAsset.clipboardPaste,
      accent: _needsFunds(check),
      title: shortId(displayAddress(check.address)),
      subtitle: [_statusOf(check), ?_dayOf(check)].join(' · '),
      trailing: ModernAmount(
        walletAmountText(check.expectedAmountSats.toInt()),
        walletUnitText(),
        chevron: true,
      ),
      onTap: () => _open(context),
    ),
  );
}

/// One check: its amount and status, its address or its key, and the payment to or from it.
class CheckPanel extends StatelessWidget {
  final int checkId;
  final Future<void> Function() close;

  const CheckPanel({super.key, required this.checkId, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<CheckDetailViewModel>.reactive(
    viewModelBuilder: () => CheckDetailViewModel(checkId),
    builder: (context, model, _) => ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) => ModernPanelStack(
        home: (context) => _CheckHome(model: model, close: close),
      ),
    ),
  );
}

class _CheckHome extends StatelessWidget {
  static const _keyNote =
      'Share this private key with the recipient. They can import it into most Bitcoin wallets to access the funds.';

  final CheckDetailViewModel model;
  final Future<void> Function() close;

  const _CheckHome({required this.model, required this.close});

  Future<void> _push(BuildContext context, WidgetBuilder panel) async => ModernPanelStack.of(context).push(panel);

  @override
  Widget build(BuildContext context) {
    final check = model.check;
    if (check == null) {
      return ModernPanel(
        key: const ValueKey('check_panel'),
        title: 'Check',
        close: close,
        children: [
          if (model.isLoading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: LoadingIndicator()),
            )
          else
            ModernEmpty(model.modelError ?? 'Check not found'),
        ],
      );
    }
    final swept = _swept(check);
    final holdsCoins = _holdsCoins(check);
    final needsFunds = _needsFunds(check);
    final awaitsFunds = needsFunds && check.fundedTxids.isEmpty;
    final cashed = check.cashedSats.toInt();
    final missing = checkMissingSats(check);
    final address = displayAddress(check.address);
    final wif = holdsCoins ? check.privateKeyWif : '';
    return ModernPanel(
      key: const ValueKey('check_panel'),
      title: 'Check',
      close: close,
      footer: holdsCoins
          ? _SweepButton(model: model, close: close)
          : needsFunds
          ? _FundButton(model: model, check: check, close: close)
          : null,
      children: [
        if (model.readError case final error? when ModernPage.of(context))
          ModernCardError('Failed to read the checks: $error'),
        ModernBigValue(_amount(check.expectedAmountSats.toInt()), detail: _statusOf(check)),
        if (awaitsFunds)
          ModernQr(data: check.address, address: address)
        else
          ModernValueRow(
            'Address',
            middleEllipsis(address, keep: 6),
            onTap: () => copyValue(context, 'Address', address),
          ),
        if (check.createdAt.seconds != 0) ModernValueRow('Created', formatChequeDate(check.createdAt)),
        if (!awaitsFunds && check.hasActualAmountSats())
          ModernValueRow('Funded Amount', _amount(check.actualAmountSats.toInt())),
        if (cashed > 0 && !(swept && cashed == check.actualAmountSats.toInt()))
          ModernValueRow(swept ? 'Amount Swept' : 'Cashed', _amount(cashed)),
        if (!swept && cashed > 0) ModernValueRow('On the Check', _amount(check.onCheckSats.toInt())),
        if (needsFunds && !awaitsFunds && missing > 0) ModernValueRow('Still to Fund', _amount(missing)),
        if (swept)
          check.sweptTxid == sweptOutsideTxid
              ? const ModernValueRow('Sweep Transaction', 'Cashed outside this wallet')
              : ModernValueRow(
                  'Sweep Transaction',
                  shortId(check.sweptTxid),
                  onTap: () => copyValue(context, 'Transaction ID', check.sweptTxid),
                ),
        if (wif.isNotEmpty)
          ModernValueRow(
            'Private Key',
            hiddenKey,
            key: const ValueKey('check_key'),
            onTap: () => copyValue(context, 'Private key', wif, secret: true),
          ),
        if (holdsCoins) _SweepRows(model) else if (needsFunds) _FundRows(model),
        const ModernGroupTitle('Other Actions'),
        if (wif.isNotEmpty)
          ModernRow(
            key: const ValueKey('check_show_key'),
            icon: SailSVGAsset.eye,
            title: 'Show Private Key',
            onTap: () => _push(context, (context) => PrivateKeyPanel(wif: wif, note: _keyNote, close: close)),
          ),
        if (holdsCoins && needsFunds)
          ModernRow(
            key: const ValueKey('check_fund_rest'),
            icon: SailSVGAsset.coins,
            title: 'Fund the Rest with Wallet',
            onTap: () => _push(context, (context) => _FundPanel(model: model, close: close)),
          ),
        ModernRow(
          key: const ValueKey('check_explorer'),
          icon: SailSVGAsset.externalLink,
          title: 'View on mempool.space',
          onTap: () => _openExplorer(check),
        ),
        ModernRow(
          key: const ValueKey('check_delete'),
          icon: SailSVGAsset.trash,
          title: 'Delete',
          onTap: () => confirmDeleteCheck(context, check, onDeleted: close),
        ),
      ],
    );
  }
}

/// The payment that adds the missing coins to a check with a part of its amount.
class _FundPanel extends StatelessWidget {
  final CheckDetailViewModel model;
  final Future<void> Function() close;

  const _FundPanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final check = model.check;
    if (check == null || !_needsFunds(check)) {
      return ModernPanel(title: 'Fund Check', close: close, children: const [ModernEmpty('This check is funded')]);
    }
    return ModernPanel(
      title: 'Fund Check',
      close: close,
      footer: _FundButton(model: model, check: check, close: close),
      children: [
        ModernBigValue(_amount(checkMissingSats(check)), detail: 'Still to Fund'),
        _FundRows(model),
      ],
    );
  }
}

String _quoted(int? sats, {required bool reading}) => sats == null ? (reading ? '…' : '-') : _amount(sats);

class _FundRows extends StatelessWidget {
  final CheckDetailViewModel model;

  const _FundRows(this.model);

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ModernValueRow('Network Fee', _quoted(model.fundQuote?.feeSats, reading: model.isFundQuoting)),
      ModernValueRow('From Your Wallet', _quoted(model.fundQuote?.totalSats, reading: model.isFundQuoting)),
    ],
  );
}

class _SweepRows extends StatelessWidget {
  final CheckDetailViewModel model;

  const _SweepRows(this.model);

  @override
  Widget build(BuildContext context) {
    final quote = model.sweepQuote;
    final preview = quote != null && quote.preview.hasFunds ? quote.preview : null;
    return Column(
      children: [
        ModernValueRow('Network Fee', _quoted(preview?.feeSats, reading: model.isQuoting)),
        ModernValueRow('You Receive', _quoted(preview?.receiveSats, reading: model.isQuoting)),
      ],
    );
  }
}

class _FundButton extends StatelessWidget {
  final CheckDetailViewModel model;
  final Cheque check;
  final Future<void> Function() close;

  const _FundButton({required this.model, required this.check, required this.close});

  @override
  Widget build(BuildContext context) => _FooterButton(
    label: _fundLabel(check),
    error: model.fundError,
    loading: !model.canFund,
    onPressed: () => model.fundWithWallet(context, onDone: () => close()),
  );
}

class _SweepButton extends StatelessWidget {
  final CheckDetailViewModel model;
  final Future<void> Function() close;

  const _SweepButton({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => _FooterButton(
    label: 'Sweep to Wallet',
    error: model.actionError,
    loading: !model.canSweep,
    onPressed: () async {
      await model.sweepCheck(context, onDone: () => close());
      model.rebuildUi();
    },
  );
}

/// The main button of a panel, under the error of its action.
class _FooterButton extends StatelessWidget {
  final String label;
  final String? error;
  final bool loading;
  final Future<void> Function()? onPressed;

  const _FooterButton({required this.label, required this.error, required this.loading, required this.onPressed});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (error case final error?) ModernFormError(error),
      ModernButton(label, loading: loading, onPressed: onPressed),
    ],
  );
}

/// Makes a check, then shows it.
class WriteCheckPanel extends StatefulWidget {
  final Future<void> Function() close;

  const WriteCheckPanel({super.key, required this.close});

  @override
  State<WriteCheckPanel> createState() => _WriteCheckPanelState();
}

class _WriteCheckPanelState extends State<WriteCheckPanel> {
  final CreateCheckModel _model = CreateCheckModel();
  final AmountController _amount = AmountController();
  int? _created;

  @override
  void initState() {
    super.initState();
    _amount.addListener(_model.clearFailure);
  }

  @override
  void dispose() {
    _amount.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final id = await _model.create(context, _amount.text.text, _amount.unit);
    if (id != null && mounted) {
      setState(() => _created = id);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_created case final id?) {
      return CheckPanel(checkId: id, close: widget.close);
    }
    return WalletPanelGate(
      title: 'Write a Check',
      close: widget.close,
      builder: (context) => ListenableBuilder(
        listenable: _model,
        builder: (context, _) => ModernPanel(
          key: const ValueKey('write_check_panel'),
          title: 'Write a Check',
          close: widget.close,
          locked: _model.creating,
          footer: _FooterButton(
            label: 'Create',
            error: _model.failure,
            loading: _model.creating,
            onPressed: _create,
          ),
          children: [
            ModernAmountField(controller: _amount),
            ModernText(
              'How Much Should the Check Be For?',
              align: TextAlign.center,
              maxLines: 2,
              color: context.sailTheme.colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Sweeps the private key of a check to the wallet.
class CashCheckPanel extends StatefulWidget {
  final Future<void> Function() close;

  const CashCheckPanel({super.key, required this.close});

  @override
  State<CashCheckPanel> createState() => _CashCheckPanelState();
}

class _CashCheckPanelState extends State<CashCheckPanel> {
  final CashCheckModel _model = CashCheckModel();
  SweepChequeResult? _result;

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _cash() async {
    final result = await _model.cash(context);
    if (result != null && mounted) {
      setState(() => _result = result);
    }
  }

  @override
  Widget build(BuildContext context) => WalletPanelGate(
    title: 'Cash a Check',
    close: widget.close,
    builder: (context) => ListenableBuilder(
      listenable: Listenable.merge([_model, GetIt.I.get<FormatterProvider>()]),
      builder: (context, _) => switch (_result) {
        final result? => _done(context, result),
        null => _form(context),
      },
    ),
  );

  Widget _done(BuildContext context, SweepChequeResult result) => ModernPanel(
    title: 'Cash a Check',
    close: widget.close,
    footer: ModernButton('Done', onPressed: widget.close),
    children: [
      ModernDone(
        title: 'Your Check Was Cashed',
        rows: [
          ModernText(
            'Funds are on their way to your wallet',
            maxLines: 2,
            color: context.sailTheme.colors.textSecondary,
          ),
          const SizedBox(height: 12),
          ModernSumRow('Amount', _amount(result.receiveSats)),
          ModernSumRow(
            'Transaction',
            shortId(result.txid),
            chevron: false,
            onTap: () => copyValue(context, 'Transaction ID', result.txid),
          ),
        ],
      ),
    ],
  );

  Widget _form(BuildContext context) {
    final preview = switch (_model.quote?.preview) {
      final preview? when preview.hasFunds => preview,
      _ => null,
    };
    String shown(int? sats) => _quoted(sats, reading: _model.checking);
    return ModernPanel(
      key: const ValueKey('cash_check_panel'),
      title: 'Cash a Check',
      close: widget.close,
      locked: _model.cashing,
      footer: _FooterButton(
        label: 'Cash Check',
        error: _model.failure,
        loading: _model.cashing || _model.checking,
        onPressed: _model.canCash ? _cash : null,
      ),
      children: [
        ModernField(
          key: const ValueKey('cash_key'),
          controller: _model.wif,
          label: 'Private Key (WIF)',
          hint: 'Private key (WIF format)',
          detail: 'Paste the private key from the check you received. The funds will be swept to your wallet.',
          trailing: ModernFieldButton(
            icon: SailSVGAsset.clipboardPaste,
            tooltip: 'Paste',
            onTap: () => pasteInto(_model.wif),
          ),
        ),
        const SizedBox(height: 12),
        ModernSumRow('Amount', shown(preview?.amountSats)),
        ModernSumRow('Network Fee', shown(preview?.feeSats)),
        ModernSumRow('You Receive', shown(preview?.receiveSats)),
      ],
    );
  }
}
