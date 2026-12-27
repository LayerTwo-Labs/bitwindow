import 'dart:async';
import 'dart:math';

import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/pages/wallet/wallet_send.dart';
import 'package:bitwindow/pages/wallet/wallet_utxos.dart';
import 'package:bitwindow/pages/wallet/widgets/transaction_graph_card.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/signing/psbt_signer.dart';
import 'package:bitwindow/utils/coin_selection.dart';
import 'package:bitwindow/utils/fee_estimation.dart';
import 'package:bitwindow/widgets/draft_panel.dart';
import 'package:bitwindow/widgets/no_wallet_card.dart';
import 'package:bitwindow/widgets/send_panel_parts.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' show UnspentOutput;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/gen/walletpsbt/v1/walletpsbt.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// The Send panel of L1.
class SendPanel extends StatefulWidget {
  final Future<void> Function() close;

  const SendPanel({super.key, required this.close});

  /// True while a send form is on screen.
  static bool get isOpen => WalletPage.hasSendForm;

  @override
  State<SendPanel> createState() => _SendPanelState();
}

class _SendPanelState extends State<SendPanel> {
  @override
  void dispose() {
    WalletPage.dropPending();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WalletPanelGate(
    title: 'Send',
    close: widget.close,
    builder: (context) => ViewModelBuilder<SendPageViewModel>.reactive(
      viewModelBuilder: SendPageViewModel.new,
      onViewModelReady: WalletPage.attachSendForm,
      onDispose: WalletPage.detachSendForm,
      builder: (context, model, _) => ModernPanelStack(
        key: ValueKey((model.sent?.txid, model.openDraftId, model.formId)),
        onHome: model.openDraftId == null ? null : model.closeDraft,
        first: switch (model.openDraftId) {
          final id? => (context) => _draftPanel(model, id, widget.close),
          null => null,
        },
        home: (context) => switch (model.sent) {
          final sent? => _Sent(sent: sent, close: widget.close),
          null => _SendForm(model: model, close: widget.close),
        },
      ),
    ),
  );
}

Widget _draftPanel(SendPageViewModel model, String id, Future<void> Function() close) => DraftPanel(
  key: ValueKey('draft_$id'),
  walletId: model.activeWalletId ?? '',
  draftId: id,
  close: close,
);

class _Sent extends StatelessWidget {
  final SentPayment sent;
  final Future<void> Function() close;

  const _Sent({required this.sent, required this.close});

  @override
  Widget build(BuildContext context) {
    final sats = GetIt.I.get<FormatterProvider>().formatSats(sent.sats);
    final amount = sent.estimate ? 'about $sats' : sats;
    return ModernPanel(
      close: close,
      footer: ModernButton('Done', onPressed: close),
      children: [
        ModernDone(
          title: switch (sent.chain) {
            final chain? => 'Sent $amount to $chain',
            null when sent.address == null => 'Sent $amount to ${sent.recipients} recipients',
            null => 'Sent $amount to',
          },
          address: sent.address == null ? null : displayAddress(sent.address!),
          rows: [
            ModernValueRow('TXID', shortId(sent.txid), onTap: () => copyValue(context, 'TXID', sent.txid)),
          ],
        ),
      ],
    );
  }
}

class _SendForm extends StatelessWidget {
  final SendPageViewModel model;
  final Future<void> Function() close;

  const _SendForm({required this.model, required this.close});

  bool get _busy => model.creating || model.isBusy;

  /// The device that signs for the wallet, or null.
  bool get _onDevice => model.isHardwareWallet && !model.isMultisig;

  Future<void> _signOnDevice(BuildContext context) => model.signExternally(
    context,
    HwiPsbtSigner(
      wmpb.HardwareDeviceSelector(type: model.hardwareDeviceType, fingerprint: model.hardwareFingerprint),
    ),
  );

  Future<void> _create(BuildContext context) async {
    await model.createTransaction(context);
  }

  /// Sends at once with the key of this computer. Other wallets sign with a device, or save the transaction first.
  ({String label, Future<void> Function() run}) _main(BuildContext context) {
    if (model.deposits) {
      return (label: 'Deposit', run: model.depositNow);
    }
    if (model.sendsNow || model.holdsKey) {
      return (label: 'Send', run: () => model.sendNow(context));
    }
    if (_onDevice) {
      return (label: 'Sign with ${model.hardwareDeviceType}', run: () => _signOnDevice(context));
    }
    return (label: 'Create Transaction', run: () => _create(context));
  }

  List<SailMenuEntity> _menu(BuildContext context, ModernPanelStackState stack) => [
    if (!model.deposits && !model.sendsNow && (model.holdsKey || _onDevice))
      sendMenuItem(context, 'Create Transaction', _busy ? null : () => unawaited(_create(context))),
    if (!model.isMultisig && !model.deposits)
      sendMenuItem(
        context,
        'External Signer (Airgap)',
        _busy ? null : () => unawaited(model.signExternally(context, AirgapPsbtSigner())),
      ),
    if (!model.deposits)
      sendMenuItem(context, 'Show Graph', () => stack.push((context) => _GraphPanel(model: model, close: close))),
    const SailMenuItemDivider(),
    sendMenuItem(context, 'Clear All', _busy ? null : () => unawaited(model.clearAll())),
  ];

  @override
  Widget build(BuildContext context) {
    final stack = ModernPanelStack.of(context);
    final formatter = GetIt.I.get<FormatterProvider>();
    final single = model.recipients.length == 1;
    final deposit = model.deposit;
    int? known(int sats) => knownSummarySats(sats, hasSend: model.hasSend, feeFailed: model.feeFailed);
    final amounts = model.depositAmounts;
    final total = model.deposits ? amounts?.total : known(model.totalSats);
    final after = balanceAfterSats(model.balanceSats, total);
    final fee = model.deposits ? model.depositFeeSats : known(model.paidFeeSats);
    final notification = model.notificationCostSats;
    final error = model.deposits ? model.depositShownError : model.shownError;
    final main = _main(context);
    return ModernPanel(
      key: const ValueKey('send_panel'),
      title: 'Send',
      close: close,
      locked: _busy,
      menuItems: () => _menu(context, stack),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notification > 0) ModernSumRow('BIP47 Notification', formatter.formatSats(notification)),
          if (deposit != null)
            ModernSumRow(
              '${deposit.chainName} Gets',
              amounts == null ? '—' : formatter.formatSats(max(amounts.deposited, 0)),
            ),
          ModernSumRow('Balance After', after == null ? '—' : formatter.formatSats(after)),
          const SizedBox(height: 12),
          if (error != null) ModernFormError(error),
          ModernButton(main.label, key: const ValueKey('send_main'), loading: _busy, onPressed: main.run),
          if (model.creating) ...[
            const SizedBox(height: 8),
            ModernButton('Cancel', secondary: true, onPressed: () async => model.cancelCreate()),
          ],
        ],
      ),
      children: [
        if (single) _RecipientAmount(model: model, index: 0) else _TotalAmount(sats: model.recipientsSats),
        for (final (i, recipient) in model.recipients.indexed)
          _RecipientRow(
            key: ValueKey('send_recipient_$i'),
            model: model,
            recipient: recipient,
            close: close,
          ),
        if (!model.deposits)
          ModernRow(
            key: const ValueKey('send_pay_from'),
            icon: SailSVGAsset.coins,
            title: 'Pay From',
            subtitle: model.selectedUtxos.isEmpty
                ? 'Any UTXO'
                : [
                    payFromLabel(model.coinSelectionStrategy, model.selectedUtxos, model.currentUnit),
                    if (model.addsCoins) 'and more UTXOs',
                  ].join(' '),
            onTap: () async => stack.push((context) => _PayFromPanel(model: model, close: close)),
          ),
        ModernRow(
          key: const ValueKey('send_fee'),
          icon: SailSVGAsset.clock,
          title: 'Fee',
          subtitle: fee == null
              ? feeChoiceLabel(model.selectedConfTarget, model.estimatedSatPerVByte)
              : '${approximateFeePrefix(model.feeIsEstimate) ?? ''}${formatter.formatSats(fee)}',
          onTap: () async => stack.push((context) => _FeePanel(model: model, close: close)),
        ),
        if (!model.deposits)
          ModernRow(
            key: const ValueKey('send_add_recipient'),
            icon: SailSVGAsset.plus,
            title: 'Add Recipient',
            onTap: () async {
              model.addRecipient();
              final recipient = model.recipients.last;
              stack.push((context) => _RecipientPanel(model: model, recipient: recipient, close: close));
            },
          ),
        if (model.drafts.isNotEmpty)
          ModernRow(
            key: const ValueKey('send_drafts'),
            icon: SailSVGAsset.fileText,
            title: 'Saved Transactions',
            subtitle: '${model.drafts.length}',
            onTap: () async => stack.push((context) => _DraftsPanel(model: model, close: close)),
          )
        else if (model.draftProvider.modelError case final error?)
          ModernCardError(error),
      ],
    );
  }
}

class _TotalAmount extends StatelessWidget {
  final int sats;

  const _TotalAmount({required this.sats});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 20),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: ModernText(
        GetIt.I.get<FormatterProvider>().formatSats(sats),
        key: const ValueKey('send_total'),
        size: 40,
        bold: true,
      ),
    ),
  );
}

/// The amount field of one recipient.
class _RecipientAmount extends StatefulWidget {
  final SendPageViewModel model;
  final int index;

  _RecipientAmount({required this.model, required this.index})
    : super(key: ValueKey('send_amount_${model.recipients[index].id}'));

  @override
  State<_RecipientAmount> createState() => _RecipientAmountState();
}

class _RecipientAmountState extends State<_RecipientAmount> {
  late final LinkedAmount _amount = LinkedAmount(widget.model.recipients[widget.index].amountController);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ModernAmountField(controller: _amount, onMax: () => widget.model.onUseAvailableBalance(widget.index));
}

/// Who gets the coins: a field while it has no address, then the name and the address.
class _RecipientRow extends StatelessWidget {
  final SendPageViewModel model;
  final RecipientModel recipient;
  final Future<void> Function() close;

  const _RecipientRow({
    super.key,
    required this.model,
    required this.recipient,
    required this.close,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: recipient.addressFocus,
    builder: (context, _) {
      final stack = ModernPanelStack.of(context);
      Future<void> open() async =>
          stack.push((context) => _RecipientPanel(model: model, recipient: recipient, close: close));
      final error = _addressErrorOf(model, recipient);
      final address = recipient.address;
      final single = model.recipients.length == 1;
      if (single && (address.isEmpty || error != null || recipient.addressFocus.hasFocus)) {
        return _AddressField(model: model, recipient: recipient, focusNode: recipient.addressFocus, close: close);
      }
      final deposit = single ? model.deposit : null;
      final name = deposit == null ? _nameOf(model, address) : 'Deposit to ${deposit.chainName}';
      return ModernRow(
        icon: SailSVGAsset.arrowUp,
        title: name ?? 'To',
        titleColor: error == null ? null : SailTheme.of(context).colors.error,
        subtitle: address.isEmpty ? 'No address' : shortId(displayAddress(address), keep: single ? 10 : 5),
        trailing: single
            ? null
            : ModernAmount(
                GetIt.I.get<FormatterProvider>().formatSats(model.recipientSats(recipient)),
                '',
                chevron: true,
              ),
        onTap: open,
      );
    },
  );
}

String? _nameOf(SendPageViewModel model, String address) =>
    model.addressBookEntries.firstWhereOrNull((entry) => entry.address == address && entry.label.isNotEmpty)?.label;

String? _addressErrorOf(SendPageViewModel model, RecipientModel recipient) =>
    recipient.requestError ??
    (model.isDepositAddress(recipient) ? model.depositError : model.addressErrorOf(recipient));

/// The address field, with Paste and the address book.
class _AddressField extends StatelessWidget {
  final SendPageViewModel model;
  final RecipientModel recipient;
  final FocusNode? focusNode;
  final Future<void> Function() close;

  const _AddressField({required this.model, required this.recipient, this.focusNode, required this.close});

  @override
  Widget build(BuildContext context) => ModernFieldRow(
    key: const ValueKey('send_address'),
    icon: SailSVGAsset.arrowUp,
    label: 'To',
    hint: 'Address or payment request',
    controller: recipient.addressController,
    focusNode: focusNode,
    onSubmitted: (_) => recipient.completeRequest(),
    error: _addressErrorOf(model, recipient),
    trailing: recipient.addressController.text.isEmpty
        ? Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 14,
            children: [
              ModernLink(
                'Paste',
                onTap: () => pasteInto(recipient.addressController),
              ),
              SailTooltip(
                message: 'Address Book',
                child: SailTappable(
                  key: const ValueKey('send_book'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () async => ModernPanelStack.of(
                    context,
                  ).push((context) => _BookPanel(model: model, recipient: recipient, close: close)),
                  child: SailSVG.fromAsset(
                    SailSVGAsset.bookOpen,
                    width: 18,
                    height: 18,
                    color: SailTheme.of(context).colors.text,
                  ),
                ),
              ),
            ],
          )
        : null,
  );
}

/// The address and the amount of one recipient.
class _RecipientPanel extends StatelessWidget {
  final SendPageViewModel model;
  final RecipientModel recipient;
  final Future<void> Function() close;

  const _RecipientPanel({required this.model, required this.recipient, required this.close});

  @override
  Widget build(BuildContext context) {
    final stack = ModernPanelStack.of(context);
    final index = model.recipients.indexOf(recipient);
    final address = recipient.address;
    final canSave = address.isNotEmpty && model.addressBookEntries.none((entry) => entry.address == address);
    return ModernPanel(
      title: 'Recipient',
      close: close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.sendError ?? model.maxError case final error?) ModernFormError(error),
          ModernButton('Done', onPressed: stack.pop),
        ],
      ),
      children: [
        if (model.recipients.length > 1 && index >= 0) _RecipientAmount(model: model, index: index),
        // The form under this panel holds the focus node of the recipient.
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) {
            if (!focused) {
              recipient.completeRequest();
            }
          },
          child: _AddressField(model: model, recipient: recipient, close: close),
        ),
        ModernRow(
          key: const ValueKey('recipient_book'),
          icon: SailSVGAsset.bookOpen,
          title: 'Pick from Address Book',
          onTap: () async => stack.push((context) => _BookPanel(model: model, recipient: recipient, close: close)),
        ),
        if (canSave)
          ModernRow(
            key: const ValueKey('recipient_save'),
            icon: SailSVGAsset.atSign,
            title: 'Save to Address Book',
            onTap: () => model.saveToAddressBook(context, address),
          ),
        if (model.recipients.length > 1)
          ModernRow(
            key: const ValueKey('recipient_remove'),
            icon: SailSVGAsset.x,
            title: 'Remove Recipient',
            onTap: () async {
              model.removeRecipient(index);
              await stack.pop();
            },
          ),
      ],
    );
  }
}

class _BookPanel extends StatelessWidget {
  final SendPageViewModel model;
  final RecipientModel recipient;
  final Future<void> Function() close;

  const _BookPanel({required this.model, required this.recipient, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Address Book',
    close: close,
    children: [
      if (model.addressBookProvider.error case final error?)
        ModernCardError(error)
      else if (model.addressBookEntries.isEmpty)
        const ModernEmpty('No addresses saved'),
      for (final entry in model.addressBookEntries)
        ModernRow(
          key: ValueKey('book_${entry.address}'),
          icon: SailSVGAsset.atSign,
          title: entry.label.isEmpty ? 'No label' : entry.label,
          subtitle: shortId(displayAddress(entry.address), keep: 10),
          onTap: () async {
            model.onAddressSelected(model.recipients.indexOf(recipient), entry);
            await ModernPanelStack.of(context).pop();
          },
        ),
    ],
  );
}

class _FeePanel extends StatelessWidget {
  final SendPageViewModel model;
  final Future<void> Function() close;

  const _FeePanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final rate = model.estimatedSatPerVByte;
    final recipient = model.recipients.first;
    return ModernPanel(
      title: 'Fee',
      close: close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.feeTargetError case final error?) ModernFormError(error),
          ModernButton('Done', onPressed: ModernPanelStack.of(context).pop),
        ],
      ),
      children: [
        for (final target in sendFeeTargets)
          ModernChoiceRow(
            key: ValueKey('fee_$target'),
            icon: SailSVGAsset.clock,
            title: feeTargetLabel(target),
            subtitle: target == model.selectedConfTarget && rate != null ? feeRateLabel(rate) : null,
            selected: target == model.selectedConfTarget,
            onTap: () => model.selectFeeTarget(target),
          ),
        ModernChoiceRow(
          key: const ValueKey('fee_custom'),
          icon: SailSVGAsset.iconPen,
          title: feeTargetLabel(null),
          selected: model.customFee,
          onTap: () async => model.selectCustomFee(),
        ),
        if (model.customFee) _CustomFee(controller: model.feeController),
        // With more recipients, only Max selects the recipient that pays the fee.
        if (model.recipients.length == 1) ...[
          const ModernGroupTitle('Who Pays the Fee'),
          ModernChoiceRow(
            key: const ValueKey('fee_on_top'),
            icon: SailSVGAsset.plus,
            title: 'You',
            subtitle: 'Add fee on top of amount',
            selected: !recipient.subtractFee,
            onTap: () async => model.setSubtractFee(false),
          ),
          ModernChoiceRow(
            key: const ValueKey('fee_from_amount'),
            icon: SailSVGAsset.minus,
            title: 'The Recipient',
            subtitle: 'Take the fee from the amount',
            selected: recipient.subtractFee,
            onTap: () async => model.setSubtractFee(true),
          ),
        ],
      ],
    );
  }
}

class _CustomFee extends StatefulWidget {
  final TextEditingController controller;

  const _CustomFee({required this.controller});

  @override
  State<_CustomFee> createState() => _CustomFeeState();
}

class _CustomFeeState extends State<_CustomFee> {
  late final LinkedAmount _fee = LinkedAmount(widget.controller);

  @override
  void dispose() {
    _fee.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ModernAmountField(controller: _fee);
}

/// The coins that pay, and how the wallet selects them.
class _PayFromPanel extends StatefulWidget {
  final SendPageViewModel model;
  final Future<void> Function() close;

  const _PayFromPanel({required this.model, required this.close});

  @override
  State<_PayFromPanel> createState() => _PayFromPanelState();
}

class _PayFromPanelState extends State<_PayFromPanel> {
  static const int _page = 50;

  final TextEditingController _query = TextEditingController();
  int _shown = _page;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() => _shown = _page));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _matches(UnspentOutput coin, String query) =>
      query.isEmpty ||
      utxoMatchesSearch(coin, query) ||
      _amount(coin).toLowerCase().contains(query) ||
      (coin.hasReceivedAt() && formatTime(coin.receivedAt.toDateTime().toLocal()).toLowerCase().contains(query));

  static String _amount(UnspentOutput coin) => GetIt.I.get<FormatterProvider>().formatSats(coin.valueSats.toInt());

  static String _day(UnspentOutput coin) =>
      coin.hasReceivedAt() ? formatDay(coin.receivedAt.toDateTime().toLocal()) : '';

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final selected = {for (final coin in model.selectedUtxos) coin.output};
    final coins = model.availableUtxos;
    final query = _query.text.trim().toLowerCase();
    final found = coins.where((coin) => _matches(coin, query)).toList();
    return ModernPanel(
      title: 'Pay From',
      close: widget.close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.sendError case final error?) ModernFormError(error),
          ModernButton('Done', onPressed: ModernPanelStack.of(context).pop),
        ],
      ),
      children: [
        ModernChoiceRow(
          key: const ValueKey('coins_any'),
          icon: SailSVGAsset.coins,
          title: 'Any UTXO',
          subtitle: model.coinSelectionStrategy.subtitleName,
          selected: selected.isEmpty,
          onTap: () async => model.onSelectionChanged(const []),
        ),
        const ModernGroupTitle('Coin Selection'),
        for (final strategy in CoinSelectionStrategy.values)
          ModernChoiceRow(
            key: ValueKey('strategy_${strategy.name}'),
            icon: switch (strategy) {
              CoinSelectionStrategy.largestFirst => SailSVGAsset.arrowDown,
              CoinSelectionStrategy.smallestFirst => SailSVGAsset.arrowUp,
              CoinSelectionStrategy.random => SailSVGAsset.shuffle,
              CoinSelectionStrategy.branchAndBound => SailSVGAsset.split,
            },
            title: strategy.displayName,
            subtitle: strategy.description,
            selected: strategy == model.coinSelectionStrategy,
            onTap: () => model.setCoinSelectionStrategy(strategy),
          ),
        const ModernGroupTitle('UTXOs'),
        if (model.coinsError case final error?)
          ModernCardError(error)
        else if (coins.isEmpty)
          const ModernEmpty('No free UTXOs'),
        if (coins.isNotEmpty)
          ModernFieldRow(
            key: const ValueKey('coins_search'),
            icon: SailSVGAsset.search,
            label: 'Search UTXOs',
            hint: 'Amount, address or label',
            controller: _query,
          ),
        if (coins.isNotEmpty && found.isEmpty) const ModernEmpty('No UTXO matches'),
        for (final coin in found.take(_shown))
          ModernChoiceRow(
            key: ValueKey('coin_${coin.output}'),
            icon: SailSVGAsset.coins,
            title: _amount(coin),
            subtitle: [coinLabel(coin), shortOutput(coin.output), _day(coin)].where((s) => s.isNotEmpty).join(' · '),
            selected: selected.contains(coin.output),
            onTap: () async => model.onSelectionChanged([
              for (final other in model.selectedUtxos)
                if (other.output != coin.output) other,
              if (!selected.contains(coin.output)) coin,
            ]),
          ),
        if (found.length > _shown)
          Center(
            child: ModernLink(
              'Show More',
              onTap: () async => setState(() => _shown += _page),
            ),
          ),
      ],
    );
  }
}

class _GraphPanel extends StatelessWidget {
  final SendPageViewModel model;
  final Future<void> Function() close;

  const _GraphPanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Transaction Graph',
    close: close,
    children: [
      TransactionGraph(
        spends: model.graphSpends,
        creates: model.graphCreates,
        walletName: model.walletName,
        hasSend: model.hasSend,
        coinsAtSend: model.feeIsEstimate,
        unit: model.currentUnit,
        narrow: true,
      ),
    ],
  );
}

/// The saved transactions of the wallet.
class _DraftsPanel extends StatelessWidget {
  final SendPageViewModel model;
  final Future<void> Function() close;

  const _DraftsPanel({required this.model, required this.close});

  String _state(PsbtDraft draft) {
    if (draft.txid.isNotEmpty) {
      return 'Broadcast';
    }
    final status = GetIt.I.get<PsbtDraftProvider>().statusFor(draft.id);
    if (model.holdsKey || (status?.finalizable ?? false)) {
      return 'Signed, not broadcast';
    }
    return status == null ? 'Not broadcast' : '${status.signatures} of ${status.threshold} signatures';
  }

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'Saved Transactions',
    close: close,
    children: [
      if (model.draftProvider.modelError case final error?) ModernCardError(error),
      if (model.drafts.isEmpty) const ModernEmpty('No saved transactions'),
      for (final draft in model.drafts)
        ModernRow(
          key: ValueKey('saved_${draft.id}'),
          icon: draft.txid.isEmpty ? SailSVGAsset.fileText : SailSVGAsset.check,
          title: draftName(draft),
          subtitle: _state(draft),
          onTap: () async => ModernPanelStack.of(context).push((context) => _draftPanel(model, draft.id, close)),
        ),
    ],
  );
}
