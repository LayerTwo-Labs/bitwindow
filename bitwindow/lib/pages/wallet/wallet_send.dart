import 'dart:async';
import 'dart:math';

import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:bitwindow/pages/wallet/coin_hold.dart';
import 'package:bitwindow/pages/wallet/widgets/transaction_graph_card.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/signing/psbt_signer.dart';
import 'package:bitwindow/signing/sign_and_broadcast.dart';
import 'package:bitwindow/utils/bitcoin_uri.dart';
import 'package:bitwindow/utils/coin_selection.dart';
import 'package:bitwindow/utils/deposit_address.dart';
import 'package:bitwindow/utils/deposit_fee.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/utils/fee_estimation.dart';
import 'package:bitwindow/widgets/draft_panel.dart';
import 'package:bitwindow/widgets/modern_copy_row.dart';
import 'package:bitwindow/widgets/replay_protection_dialog.dart';
import 'package:bitwindow/widgets/send_panel_parts.dart';
import 'package:bitwindow/widgets/tx_flow_diagram.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as pb;
import 'package:sidechain_core/gen/wallet/v1/wallet.pbserver.dart' hide CoinSelectionStrategy;
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/gen/walletpsbt/v1/walletpsbt.pb.dart';
import 'package:sidechain_core/utils/base58.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

class SendTab extends ViewModelWidget<SendPageViewModel> {
  const SendTab({super.key});

  @override
  Widget build(BuildContext context, SendPageViewModel viewModel) {
    final walletId = viewModel.activeWalletId;
    final tabs = [
      SingleTabItem(
        label: 'Create Transaction',
        child: _createForm(context, viewModel),
      ),
      for (final draft in viewModel.drafts)
        SingleTabItem(
          label: draft.label.isNotEmpty ? draft.label : 'Transaction ${draftReference(draft)}',
          leading: _StateDot(draft: draft, signed: viewModel.holdsKey),
          icon: SailSVGAsset.iconClose,
          onIconTap: () async {
            final deleted = await confirmDeleteDraft(context, draft, null);
            if (deleted) {
              viewModel.selectSendTab(0);
            }
          },
          onLabelChanged: (label) => viewModel.draftProvider.rename(draft.id, label),
          child: walletId == null
              ? const SizedBox.shrink()
              : DraftPanel(key: ValueKey('draft_panel_${draft.id}'), walletId: walletId, draftId: draft.id),
        ),
    ];

    return InlineTabBar(
      tabs: tabs,
      selectedIndex: viewModel.sendTabIndex.clamp(0, tabs.length - 1),
      onTabChanged: viewModel.selectSendTab,
    );
  }

  Widget _createForm(BuildContext context, SendPageViewModel viewModel) {
    return SingleChildScrollView(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final graph = viewModel.showTransactionGraph
              ? TransactionGraphCard(
                  spends: viewModel.graphSpends,
                  creates: viewModel.graphCreates,
                  walletName: viewModel.walletName,
                  hasSend: viewModel.hasSend,
                  coinsAtSend: viewModel.feeIsEstimate,
                  unit: viewModel.currentUnit,
                )
              : null;

          if (constraints.maxWidth < sendWideLayoutMinWidth) {
            return SailColumn(
              spacing: SailStyleValues.padding12,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PayToCard(),
                ?graph,
                const SummaryCard(),
                SailSpacing(SailStyleValues.padding64),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SailColumn(
                  spacing: SailStyleValues.padding12,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const PayToCard(),
                    ?graph,
                    SailSpacing(SailStyleValues.padding64),
                  ],
                ),
              ),
              const SizedBox(width: SailStyleValues.padding12),
              const SizedBox(width: sendSideColumnWidth, child: SummaryCard()),
            ],
          );
        },
      ),
    );
  }
}

const double sendWideLayoutMinWidth = 1000;
const double sendSideColumnWidth = SailSidePanel.width;

/// The Summary side panel of the send form: the total, the detail rows, one main button, and a "…" menu with the
/// other ways to sign and Clear All. While a transaction builds, the main button waits and Cancel stops the build.
class SendSummaryPanel extends StatelessWidget {
  final String total;
  final String totalOtherUnit;
  final Future<void> Function()? onSwapUnit;

  /// The rows of the grey detail group.
  final List<Widget> details;

  /// Shows under the detail group, as the field of a typed fee.
  final Widget? feeField;
  final String? error;

  final bool creating;

  /// A send to a BIP47 payment code broadcasts at once, with no saved transaction.
  final bool sendsNow;

  final Future<void> Function() onCreate;
  final VoidCallback onCancel;
  final Future<void> Function() onClear;

  /// Null hides the airgap item.
  final Future<void> Function()? onAirgap;

  /// The hardware device of the wallet. Null hides its sign item.
  final String? deviceType;
  final Future<void> Function() onDevice;

  final bool showGraph;
  final VoidCallback onToggleGraph;

  const SendSummaryPanel({
    super.key,
    required this.total,
    required this.totalOtherUnit,
    this.onSwapUnit,
    required this.details,
    this.feeField,
    this.error,
    required this.creating,
    required this.sendsNow,
    required this.onCreate,
    required this.onCancel,
    required this.onClear,
    required this.onAirgap,
    required this.deviceType,
    required this.onDevice,
    required this.showGraph,
    required this.onToggleGraph,
  });

  List<SailMenuEntity> _menu(BuildContext context) => [
    if (onAirgap != null)
      sendMenuItem(context, 'External Signer (Airgap)', creating ? null : () => unawaited(onAirgap!())),
    if (deviceType != null)
      sendMenuItem(context, 'Sign with $deviceType', creating ? null : () => unawaited(onDevice())),
    sendMenuItem(context, showGraph ? 'Hide Graph' : 'Show Graph', onToggleGraph),
    const SailMenuItemDivider(),
    if (creating)
      sendMenuItem(context, 'Cancel', onCancel)
    else
      sendMenuItem(context, 'Clear All', () => unawaited(onClear())),
  ];

  @override
  Widget build(BuildContext context) {
    return SailSidePanel(
      title: 'Summary',
      menuItems: () => _menu(context),
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SendAmountBlock(
            label: 'You Send',
            amount: total,
            otherUnit: totalOtherUnit,
            onSwapUnit: onSwapUnit,
          ),
          SailDetailGroup(fill: SailDetailFill.canvas, children: details),
          ?feeField,
          SailButton(
            label: sendsNow ? 'Send' : 'Create Transaction',
            loadingLabel: sendsNow ? 'Sending' : 'Creating…',
            loading: creating,
            disabled: creating,
            onPressed: onCreate,
          ),
          if (creating)
            SailButton(
              variant: ButtonVariant.outline,
              label: 'Cancel',
              onPressed: () async => onCancel(),
            ),
          if (error != null) SailInlineError(error!),
        ],
      ),
    );
  }
}

/// The steps of Create Transaction: build, sign when [sign] is set, and save.
/// A cancel stops the steps that remain, and a draft saved after a cancel is
/// discarded again. Null when it stopped.
Future<PsbtDraft?> buildSignAndSave({
  required Future<String?> Function() build,
  required Future<String> Function(String psbt)? sign,
  required Future<PsbtDraft> Function(String psbt) save,
  required Future<void> Function(String id) discard,
  required bool Function() canceled,
}) async {
  final unsigned = await build();
  if (unsigned == null || canceled()) {
    return null;
  }
  final psbt = sign == null ? unsigned : await sign(unsigned);
  if (canceled()) {
    return null;
  }
  final draft = await save(psbt);
  if (canceled()) {
    await discard(draft.id);
    return null;
  }
  return draft;
}

/// True for a BIP47 payment code: Base58Check with version 0x47 and an 80-byte payload.
bool isPaymentCode(String address) {
  final decoded = Base58Check.decode(address.trim());
  return decoded != null && decoded.checksumValid && decoded.versionByte == 0x47 && decoded.payload.length == 80;
}

/// A sum of the send summary, or a dash while the fee of the form is unknown.
String summarySats(int? sats, String Function(int sats) format) => sats == null ? '–' : format(sats);

/// The balance after a send of [totalSats], or null while the balance or the total is unknown.
int? balanceAfterSats(int? balanceSats, int? totalSats) =>
    balanceSats == null || totalSats == null ? null : balanceSats - totalSats;

/// A sum of the send summary, or null while the form has no send or its fee is unknown.
int? knownSummarySats(int sats, {required bool hasSend, required bool feeFailed}) =>
    hasSend && !feeFailed ? sats : null;

/// Why MAX fills no amount: saved transactions and frozen coins hold every coin of the wallet.
const everyCoinHeldError = 'Saved transactions and frozen coins hold every coin. No coin is free to send.';

/// Why MAX fills no amount: the wallet has no coins.
const noCoinsError = 'This wallet has no coins to send.';

/// Why MAX fills no amount: the coin list of the wallet is not read yet.
const coinsNotReadError = 'The coins of this wallet are not read yet. Try Max again when they show.';

/// Why MAX fills no amount: the only free coins are unconfirmed coins from other wallets.
const unconfirmedCoinsError = 'No coin is free to send until the incoming coins get 1 confirmation.';

/// Why MAX fills no amount: the other recipients take every free coin.
const othersTakeAllError = 'The other recipients take all the free coins. No amount is left for this recipient.';

/// The name of a fee target in blocks. Null is a fee the user typed.
String feeTargetLabel(int? confTarget) => switch (confTarget) {
  null => 'Custom',
  1 => 'Next Block',
  final blocks => '$blocks Blocks',
};

/// The fee target the send shows after an estimate for [confTarget] with
/// [estimate]. With no rate, [error] tells why: the backend has no estimate,
/// or the estimate failed.
Future<({int? confTarget, double? satPerVByte, String? error})> estimateFeeTarget(
  int confTarget,
  Future<double?> Function(int confTarget) estimate,
) async {
  try {
    final satPerVByte = await estimate(confTarget);
    if (satPerVByte == null) {
      return (
        confTarget: null,
        satPerVByte: null,
        error: 'No fee estimate for ${feeTargetLabel(confTarget).toLowerCase()} yet. Select Custom to type the fee.',
      );
    }
    return (confTarget: confTarget, satPerVByte: satPerVByte, error: null);
  } catch (error) {
    return (
      confTarget: null,
      satPerVByte: null,
      error: 'Could not estimate the fee for ${feeTargetLabel(confTarget).toLowerCase()}: ${errorReason(error)}',
    );
  }
}

/// The fee targets the fee menu offers, in blocks.
const List<int> sendFeeTargets = [1, 3, 6];

/// What "Pay from" shows: the coin selection strategy, or the coins the user
/// picked by hand.
String payFromLabel(CoinSelectionStrategy strategy, List<UnspentOutput> selected, BitcoinUnit unit) {
  if (selected.isEmpty) {
    return strategy.displayName;
  }
  final total = selected.fold<int>(0, (sum, u) => sum + u.valueSats.toInt());
  return '${selected.length} ${selected.length == 1 ? 'UTXO' : 'UTXOs'} · ${formatBitcoinWithUnit(satoshiToBTC(total), unit)}';
}

/// The outputs and the fee of a previewed send, as graph lines. The payments
/// take the order of [addresses].
List<GraphLine> sendGraphCreates(wmpb.PreviewSendResponse preview, {required List<String> addresses}) {
  final payments = preview.outputs.where((o) => !o.isChange).sortedBy<num>((o) => addresses.indexOf(o.address));
  final change = preview.outputs.where((o) => o.isChange);
  return [
    for (final o in payments) GraphLine(sats: o.amountSats.toInt(), address: o.address, kind: FlowKind.payment),
    for (final o in change) GraphLine(sats: o.amountSats.toInt(), address: '', kind: FlowKind.change),
    if (preview.feeSats > 0) GraphLine(sats: preview.feeSats.toInt(), address: '', kind: FlowKind.fee),
  ];
}

class PayToCard extends ViewModelWidget<SendPageViewModel> {
  const PayToCard({super.key});

  @override
  Widget build(BuildContext context, SendPageViewModel viewModel) {
    final canRemove = viewModel.recipients.length > 1;
    final phone = SailStyleValues.phoneLayout(context);

    return SailCard(
      title: 'Pay To',
      widgetHeaderEnd: SailButton(
        label: 'Add Recipient',
        variant: ButtonVariant.ghost,
        onPressed: () async => viewModel.addRecipient(),
      ),
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!phone) RecipientColumnLabels(currentUnit: viewModel.currentUnit, canRemove: canRemove),
          for (int i = 0; i < viewModel.recipients.length; i++)
            _RecipientDivider(
              show: phone && i > 0,
              child: RecipientRow(
                key: ValueKey('recipient_row_${viewModel.recipients[i].id}'),
                index: i,
                recipient: viewModel.recipients[i],
                addressBookEntries: viewModel.addressBookEntries,
                onAddressSelected: (entry) => viewModel.onAddressSelected(i, entry),
                onUseAvailableBalance: viewModel.onUseAvailableBalance,
                currentUnit: viewModel.currentUnit,
                onSaveToAddressBook: viewModel.saveToAddressBook,
                onRemove: canRemove ? () => viewModel.removeRecipient(i) : null,
                addressError: viewModel.addressErrorOf(viewModel.recipients[i]),
              ),
            ),
          // With more recipients, only MAX picks the recipient that pays the fee.
          if (viewModel.recipients.length == 1)
            AddFeeOnTopCheckbox(
              subtractFee: viewModel.recipients.first.subtractFee,
              onSubtractFeeChanged: viewModel.setSubtractFee,
            ),
        ],
      ),
    );
  }
}

class _RecipientDivider extends StatelessWidget {
  final bool show;
  final Widget child;

  const _RecipientDivider({required this.show, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!show) {
      return child;
    }
    return Container(
      padding: const EdgeInsets.only(top: SailStyleValues.padding12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.sailTheme.colors.divider)),
      ),
      child: child,
    );
  }
}

const double _amountWidth = 220;
const double _removeWidth = 40;

class RecipientColumnLabels extends StatelessWidget {
  final BitcoinUnit currentUnit;
  final bool canRemove;

  const RecipientColumnLabels({super.key, required this.currentUnit, required this.canRemove});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: SailText.primary13('Address', bold: true)),
        const SizedBox(width: SailStyleValues.padding08),
        SizedBox(width: _amountWidth, child: SailText.primary13('Amount (${currentUnit.symbol})', bold: true)),
        if (canRemove) const SizedBox(width: SailStyleValues.padding08 + _removeWidth),
      ],
    );
  }
}

/// One recipient: the address with its address book menu, the amount, and a remove button when [onRemove] is not
/// null.
class RecipientRow extends StatelessWidget {
  final RecipientModel recipient;
  final List<AddressBookEntry> addressBookEntries;
  final ValueChanged<AddressBookEntry?> onAddressSelected;
  final Future<void> Function(int index) onUseAvailableBalance;
  final int index;
  final BitcoinUnit currentUnit;
  final Future<void> Function(BuildContext context, String address) onSaveToAddressBook;
  final VoidCallback? onRemove;

  /// Shows under the address when its request has no error.
  final String? addressError;

  const RecipientRow({
    super.key,
    required this.index,
    required this.recipient,
    required this.addressBookEntries,
    required this.onAddressSelected,
    required this.onUseAvailableBalance,
    required this.currentUnit,
    required this.onSaveToAddressBook,
    this.onRemove,
    this.addressError,
  });

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    final book = AddressBookButton(
      key: Key('recipient_book_$index'),
      entries: addressBookEntries,
      address: recipient.addressController.text.trim(),
      onPick: onAddressSelected,
      onSave: (address) => onSaveToAddressBook(context, address),
    );
    final addressField = SailTextField(
      key: Key('recipient_address_$index'),
      controller: recipient.addressController,
      focusNode: recipient.addressFocus,
      hintText: 'Enter a single L1 ${activeTicker.name} address (e.g. 1NS17iag...)',
      size: TextFieldSize.small,
      minLines: 1,
      maxLines: null,
      suffixWidget: phone ? null : book,
      errorText: recipient.requestError ?? addressError,
      bottomWidget: phone
          ? SailRow(
              children: [
                PasteButton(onPaste: (text) => recipient.addressController.text = text),
                book,
              ],
            )
          : null,
    );
    final maxButton = SailButton(
      label: 'Max',
      variant: ButtonVariant.link,
      onPressed: () async => onUseAvailableBalance(index),
      padding: EdgeInsets.zero,
    );
    final amountField = NumericField(
      key: Key('recipient_amount_$index'),
      controller: recipient.amountController,
      hintText: '0.00',
      textFieldType: currentUnit == BitcoinUnit.btc ? TextFieldType.bitcoin : TextFieldType.number,
      suffixWidget: phone
          ? SailRow(
              spacing: SailStyleValues.padding08,
              children: [SailText.secondary13(currentUnit.symbol), maxButton],
            )
          : maxButton,
    );
    final removeButton = onRemove == null
        ? null
        : SailIconBoxButton(
            key: Key('recipient_remove_$index'),
            icon: SailSVGAsset.x,
            tooltip: 'Remove recipient',
            size: _removeWidth,
            onPressed: () async => onRemove!(),
          );

    if (phone) {
      return SailColumn(
        spacing: SailStyleValues.padding08,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          addressField,
          Row(
            children: [
              Expanded(child: amountField),
              if (removeButton != null) ...[const SizedBox(width: SailStyleValues.padding08), removeButton],
            ],
          ),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: addressField),
        const SizedBox(width: SailStyleValues.padding08),
        SizedBox(width: _amountWidth, child: amountField),
        if (removeButton != null) ...[const SizedBox(width: SailStyleValues.padding08), removeButton],
      ],
    );
  }
}

/// The book icon in an address field. It opens a menu to pick an address from the address book, or to save
/// [address] in it.
class AddressBookButton extends StatelessWidget {
  final List<AddressBookEntry> entries;
  final String address;
  final ValueChanged<AddressBookEntry> onPick;
  final Future<void> Function(String address) onSave;

  const AddressBookButton({
    super.key,
    required this.entries,
    required this.address,
    required this.onPick,
    required this.onSave,
  });

  bool get _canSave => address.isNotEmpty && !entries.any((e) => e.address == nodeAddressOfNode(address));

  Future<void> _open(BuildContext context, SailMenu menu) async {
    final box = context.findRenderObject()! as RenderBox;
    final overlay = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final anchor = box.localToGlobal(box.size.bottomRight(const Offset(0, 4)), ancestor: overlay);
    await showSailMenu(context: context, preferredAnchorPoint: anchor, alignment: Alignment.topRight, menu: menu);
  }

  Future<void> _openBook(BuildContext context) async {
    final theme = SailTheme.of(context);
    await _open(
      context,
      SailMenu(
        title: 'Address Book',
        width: 380,
        items: entries.isEmpty
            ? [sendMenuItem(context, 'No Addresses Saved', null)]
            : [
                for (final entry in entries)
                  SailMenuItem(
                    key: Key('address_book_entry_${entry.address}'),
                    height: 44,
                    width: 380,
                    onSelected: () => onPick(entry),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SailText.primary13(entry.label, bold: true),
                        SailText.primary12(
                          displayAddress(entry.address),
                          color: theme.colors.textSecondary,
                          monospace: true,
                        ),
                      ],
                    ),
                  ),
              ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailTooltip(
      message: 'Address book',
      child: SailTappable(
        borderRadius: theme.chrome.radius,
        onTap: () => _open(
          context,
          SailMenu(
            items: [
              sendMenuItem(context, 'Pick from Address Book', () => unawaited(_openBook(context))),
              sendMenuItem(context, 'Save to Address Book', _canSave ? () => unawaited(onSave(address)) : null),
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(SailStyleValues.padding08),
          child: SailSVG.fromAsset(SailSVGAsset.bookOpen, width: 16, height: 16, color: theme.colors.text),
        ),
      ),
    );
  }
}

class AddFeeOnTopCheckbox extends StatelessWidget {
  final bool subtractFee;
  final ValueChanged<bool> onSubtractFeeChanged;

  const AddFeeOnTopCheckbox({super.key, required this.subtractFee, required this.onSubtractFeeChanged});

  @override
  Widget build(BuildContext context) {
    return SailCheckbox(
      key: const Key('recipient_add_fee_on_top'),
      value: !subtractFee,
      label: 'Add Fee on Top of Amount',
      onChanged: (addFeeOnTop) => onSubtractFeeChanged(!addFeeOnTop),
    );
  }
}

/// A fee rate in the unit of the chain, with one decimal only when the rate has one.
String feeRateLabel(double satPerVByte) {
  final rate = satPerVByte == satPerVByte.roundToDouble()
      ? satPerVByte.toStringAsFixed(0)
      : satPerVByte.toStringAsFixed(1);
  return '$rate ${activeTicker.feeRate}';
}

/// What the Fee row shows: the fee target and its rate, or Custom for a fee the user types.
String feeChoiceLabel(int? confTarget, double? satPerVByte) {
  if (confTarget == null) {
    return feeTargetLabel(null);
  }
  if (satPerVByte == null) {
    return feeTargetLabel(confTarget);
  }
  return '${feeTargetLabel(confTarget)} · ${feeRateLabel(satPerVByte)}';
}

class SummaryCard extends ViewModelWidget<SendPageViewModel> {
  const SummaryCard({super.key});

  @override
  Widget build(BuildContext context, SendPageViewModel viewModel) {
    final unit = viewModel.currentUnit;
    final otherUnit = unit == BitcoinUnit.btc ? BitcoinUnit.sats : BitcoinUnit.btc;
    String fmt(int sats) => formatBitcoinWithUnit(satoshiToBTC(sats), unit);
    final estimate = approximateFeePrefix(viewModel.feeIsEstimate) ?? '';
    int? known(int sats) => knownSummarySats(sats, hasSend: viewModel.hasSend, feeFailed: viewModel.feeFailed);
    final total = known(viewModel.totalSats);
    final notification = viewModel.notificationCostSats;
    final oneKey = !viewModel.isMultisig;

    return SendSummaryPanel(
      total: summarySats(total, fmt),
      totalOtherUnit: summarySats(total, (sats) => formatBitcoinWithUnit(satoshiToBTC(sats), otherUnit)),
      onSwapUnit: viewModel.swapUnit,
      details: [
        SailDetailLine(label: 'Recipients', value: '${viewModel.recipients.length}'),
        SailDetailLine(label: 'Amount', value: fmt(viewModel.amountSats), monospace: true),
        SailDetailLine.child(
          label: 'Pay From',
          child: SailPopover(
            side: SailPopoverSide.bottom,
            alignment: SailPopoverAlignment.end,
            popover: const PayFromPanel(),
            child: _SummaryChoice(
              payFromLabel(viewModel.coinSelectionStrategy, viewModel.selectedUtxos, viewModel.currentUnit),
            ),
          ),
        ),
        SailDetailLine.child(
          label: 'Fee',
          child: _FeeMenu(
            onTarget: viewModel.selectFeeTarget,
            onCustom: viewModel.selectCustomFee,
            child: _SummaryChoice(feeChoiceLabel(viewModel.selectedConfTarget, viewModel.estimatedSatPerVByte)),
          ),
        ),
        SailDetailLine(
          label: 'Fee Amount',
          value: summarySats(known(viewModel.paidFeeSats), (sats) => '$estimate${fmt(sats)}'),
          monospace: true,
        ),
        if (notification > 0) SailDetailLine(label: 'BIP47 Notification', value: fmt(notification), monospace: true),
        SailDetailLine(
          label: 'Balance After',
          value: summarySats(balanceAfterSats(viewModel.balanceSats, total), fmt),
          monospace: true,
        ),
      ],
      feeField: viewModel.customFee
          ? SailTextField(
              key: const Key('send_custom_fee'),
              label: 'Fee',
              controller: viewModel.feeController,
              hintText: 'Fee',
              size: TextFieldSize.small,
              textFieldType: unit == BitcoinUnit.btc ? TextFieldType.bitcoin : TextFieldType.number,
              suffixWidget: SailText.secondary13(unit.symbol),
            )
          : null,
      error: viewModel.shownError,
      creating: viewModel.creating,
      sendsNow: viewModel.sendsNow,
      onCreate: viewModel.sendsNow
          ? () => viewModel.sendNow(context)
          : () async => unawaited(viewModel.createTransaction(context)),
      onCancel: viewModel.cancelCreate,
      onClear: viewModel.clearAll,
      onAirgap: oneKey ? () => viewModel.signExternally(context, AirgapPsbtSigner()) : null,
      deviceType: oneKey && viewModel.isHardwareWallet ? viewModel.hardwareDeviceType : null,
      onDevice: () => viewModel.signExternally(
        context,
        HwiPsbtSigner(
          wmpb.HardwareDeviceSelector(
            type: viewModel.hardwareDeviceType,
            fingerprint: viewModel.hardwareFingerprint,
          ),
        ),
      ),
      showGraph: viewModel.showTransactionGraph,
      onToggleGraph: viewModel.toggleTransactionGraph,
    );
  }
}

/// A summary value that opens a menu: its label and a down chevron.
class _SummaryChoice extends StatelessWidget {
  final String label;

  const _SummaryChoice(this.label);

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: SailText.primary13(label, bold: true)),
          const SizedBox(width: 4),
          SailSVG.fromAsset(SailSVGAsset.chevronDown, width: 12, height: 12, color: theme.colors.text),
        ],
      ),
    );
  }
}

/// The fee targets and Custom, in a menu that opens below [child].
class _FeeMenu extends StatefulWidget {
  final Widget child;
  final Future<void> Function(int confTarget) onTarget;
  final VoidCallback onCustom;

  const _FeeMenu({required this.child, required this.onTarget, required this.onCustom});

  @override
  State<_FeeMenu> createState() => _FeeMenuState();
}

class _FeeMenuState extends State<_FeeMenu> {
  final _controller = SailPopoverController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SailPopover(
      controller: _controller,
      alignment: SailPopoverAlignment.end,
      popover: SizedBox(
        width: 180,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final target in sendFeeTargets)
                _FeeMenuItem(label: feeTargetLabel(target), menu: _controller, onTap: () => widget.onTarget(target)),
              _FeeMenuItem(label: feeTargetLabel(null), menu: _controller, onTap: () async => widget.onCustom()),
            ],
          ),
        ),
      ),
      child: GestureDetector(onTap: _controller.toggle, child: widget.child),
    );
  }
}

class _FeeMenuItem extends StatelessWidget {
  final String label;
  final SailPopoverController menu;
  final Future<void> Function() onTap;

  const _FeeMenuItem({required this.label, required this.menu, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: Key('fee_menu_$label'),
      behavior: HitTestBehavior.opaque,
      onTap: () async {
        menu.hide();
        await onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: SailText.primary13(label),
      ),
    );
  }
}

/// The UTXO selector and the coin selection strategy.
class PayFromPanel extends ViewModelWidget<SendPageViewModel> {
  const PayFromPanel({super.key});

  @override
  Widget build(BuildContext context, SendPageViewModel viewModel) {
    return SizedBox(
      width: 700,
      child: Padding(
        padding: const EdgeInsets.all(SailStyleValues.padding16),
        child: SailColumn(
          spacing: SailStyleValues.padding16,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            UTXOSelector(
              allUtxos: viewModel.availableUtxos,
              selectedUtxos: viewModel.selectedUtxos,
              onSelectionChanged: viewModel.onSelectionChanged,
              unit: viewModel.currentUnit,
            ),
            SailRow(
              spacing: SailStyleValues.padding12,
              children: [
                SailText.secondary13('Coin Selection'),
                SailDropdownButton<CoinSelectionStrategy>(
                  value: viewModel.coinSelectionStrategy,
                  items: [
                    for (final s in CoinSelectionStrategy.values)
                      SailDropdownItem<CoinSelectionStrategy>(value: s, label: s.displayName),
                  ],
                  onChanged: (value) async {
                    if (value != null) {
                      await viewModel.setCoinSelectionStrategy(value);
                    }
                  },
                ),
                Flexible(child: SailText.secondary12(viewModel.coinSelectionStrategy.description)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class RecipientModel extends ChangeNotifier {
  final String id = UniqueKey().toString();

  final TextEditingController addressController;
  final TextEditingController amountController;
  bool subtractFee;

  final FocusNode addressFocus = FocusNode();

  /// Why the payment request in the address field does not open, or null.
  String? requestError;

  /// True when the request in the address field is whole: pasted, submitted, or left.
  bool _requestDone;
  String _lastAddressText;

  /// The address to pay. Empty while the field holds a payment request.
  String get address {
    final text = addressController.text.trim();
    if (BitcoinURI.hasScheme(text)) {
      return '';
    }
    return nodeAddressOfNode(text);
  }

  RecipientModel({
    String address = '',
    String amount = '',
    this.subtractFee = false,
  }) : addressController = TextEditingController(text: address),
       amountController = TextEditingController(text: amount),
       _lastAddressText = address,
       _requestDone = address.isNotEmpty {
    addressController.addListener(_onAddressChanged);
    amountController.addListener(notifyListeners);
    addressFocus.addListener(() {
      if (!addressFocus.hasFocus) {
        completeRequest();
      }
    });
  }

  void _onAddressChanged() {
    final text = addressController.text;
    // A paste puts in many characters at once; a typed edit waits for focus loss.
    _requestDone = insertedLength(_lastAddressText, text) > 1;
    _lastAddressText = text;
    notifyListeners();
  }

  /// Marks a request typed in the address field as whole, so it opens.
  void completeRequest() {
    if (_requestDone || !BitcoinURI.hasScheme(addressController.text)) {
      return;
    }
    _requestDone = true;
    notifyListeners();
  }

  /// Puts the address and the amount of [uri] in the fields.
  void fill(BitcoinURI uri, BitcoinUnit unit) {
    requestError = null;
    addressController.value = TextEditingValue(
      text: uri.address,
      selection: TextSelection.collapsed(offset: uri.address.length),
    );
    if (uri.amountSats case final sats?) {
      amountController.text = amountTextInUnit(sats, unit);
    }
  }

  /// Splits a payment request in the address field into the address and the
  /// amount, and returns it. A bad request stays, with [requestError] set.
  BitcoinURI? openRequest(BitcoinNetwork network, BitcoinUnit unit) {
    final text = addressController.text;
    if (!BitcoinURI.hasScheme(text) || !_requestDone) {
      requestError = null;
      return null;
    }
    try {
      final uri = BitcoinURI.parseFor(text, network);
      fill(uri, unit);
      return uri;
    } on FormatException catch (e) {
      requestError = e.message;
      return null;
    }
  }
}

/// The colored state dot on a transaction tab: gray until a signature
/// lands, orange while partial, green once finalizable or broadcast.
class _StateDot extends StatelessWidget {
  final PsbtDraft draft;

  /// True when the draft got its only signature at its creation.
  final bool signed;

  const _StateDot({required this.draft, required this.signed});

  @override
  Widget build(BuildContext context) {
    final theme = context.sailTheme;
    final status = GetIt.I.get<PsbtDraftProvider>().statusFor(draft.id);

    Color color = theme.colors.textTertiary;
    if (draft.txid.isNotEmpty || signed || (status?.finalizable ?? false)) {
      color = theme.colors.success;
    } else if ((status?.signatures ?? 0) > 0) {
      color = theme.colors.orange;
    }

    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// The number of characters an edit from [before] to [after] puts in.
int insertedLength(String before, String after) {
  var prefix = 0;
  while (prefix < before.length && prefix < after.length && before[prefix] == after[prefix]) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < before.length - prefix &&
      suffix < after.length - prefix &&
      before[before.length - 1 - suffix] == after[after.length - 1 - suffix]) {
    suffix++;
  }
  return after.length - prefix - suffix;
}

String amountTextInUnit(int sats, BitcoinUnit unit) =>
    unit == BitcoinUnit.sats ? sats.toString() : satoshiToBTC(sats).toStringAsFixed(8);

/// A payment that went out. [address] is null for more than one recipient, and [chain] names the chain of a deposit.
///
/// [estimate] is true when the backend changes the amount by the exact fee.
typedef SentPayment = ({int sats, bool estimate, String? address, int recipients, String txid, String? chain});

/// The wallet and the payments of the form when the user pressed its button.
typedef _ShownForm = ({String? walletId, Map<String, int>? destinations, String coins, String? feePayer});

/// Orchestrator migration status:
/// - Balance/UTXOs/transactions: routed via providers (already on orchestrator)
/// - createTransaction, sendNow: routed via orchestrator shared wallet RPC
/// - setCoinSelectionStrategy: STAYS on bitwindowd — BW-only coin selection prefs
/// - estimateSmartFee: STAYS on bitwindowd — bitcoind API, not wallet primitive
class SendPageViewModel extends BaseViewModel {
  Logger get log => GetIt.I<Logger>();

  BalanceProvider get balanceProvider => GetIt.I<BalanceProvider>();
  BlockchainProvider get blockchainProvider => GetIt.I<BlockchainProvider>();
  TransactionProvider get transactionsProvider => GetIt.I<TransactionProvider>();
  AddressBookProvider get addressBookProvider => GetIt.I<AddressBookProvider>();
  CoinSelectionProvider get coinSelectionProvider => GetIt.I<CoinSelectionProvider>();
  BitwindowRPC get bitwindowd => GetIt.I<BitwindowRPC>();
  OrchestratorRPC get _orchestrator => GetIt.I<OrchestratorRPC>();
  OrchestratorWalletRPC get _orchestratorWallet => _orchestrator.wallet;
  SettingsProvider get settingsProvider => GetIt.I<SettingsProvider>();
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();
  PsbtDraftProvider get draftProvider => GetIt.I<PsbtDraftProvider>();

  bool get isHardwareWallet => _walletReader.activeWallet?.isHardware ?? false;
  String get hardwareDeviceType => _walletReader.activeWallet?.hardwareDeviceType ?? '';
  String get hardwareFingerprint => _walletReader.activeWallet?.hardwareFingerprint ?? '';
  bool get isMultisig => _walletReader.activeWallet?.isMultisig ?? false;
  String? get activeWalletId => _walletReader.activeWalletId;

  /// True for a one-key wallet whose key is on this computer. It signs a draft at its creation.
  bool get holdsKey {
    final wallet = _walletReader.activeWallet;
    return wallet != null && !wallet.isMultisig && !wallet.isHardware && !wallet.isWatchOnly;
  }

  bool get sendsNow => recipients.any((r) => isPaymentCode(r.addressController.text));

  /// True when a recipient is a sidechain deposit address. Only the modern look deposits from Send.
  bool get deposits => recipients.any(isDepositAddress);

  /// True when [recipient] holds a sidechain deposit address that this look deposits to.
  bool isDepositAddress(RecipientModel recipient) => SendDeposit.matches(recipient.address) && _modernLook;

  bool get _modernLook =>
      sailBundleForId(settingsProvider.bitwindowSettings.themeStyle).style == SailThemeStyle.bitwindowV2;

  /// The deposit of the form. Null for an L1 send or a bad deposit address.
  SendDeposit? get deposit => _readDeposit().deposit;

  /// Why the deposit address of the form takes no deposit, or null.
  String? get depositError => _readDeposit().error;

  ({SendDeposit? deposit, String? error}) _readDeposit() {
    final address = recipients.map((r) => r.address).firstWhereOrNull(SendDeposit.matches);
    if (address == null || !_modernLook) {
      return (deposit: null, error: null);
    }
    if (recipients.length > 1) {
      return (deposit: null, error: 'A deposit pays one sidechain. Remove the other recipients.');
    }
    try {
      return (deposit: SendDeposit.parse(address), error: null);
    } on FormatException catch (e) {
      return (deposit: null, error: e.message);
    }
  }

  /// The L1 fee of a deposit: the typed fee, or the rate of the fee target on the size of a deposit.
  int? get depositFeeSats {
    if (customFee) {
      return feeSats > 0 ? feeSats : null;
    }
    final rate = _estimatedSatPerVByte;
    return rate == null ? null : feeSatsForRate(satPerVByte: rate, txVBytes: depositTxVBytes);
  }

  /// The sats of the deposit. Null while the amount or the fee is unknown.
  ({int deposited, int total})? get depositAmounts {
    final fee = depositFeeSats;
    if (fee == null || amountSats <= 0) {
      return null;
    }
    return depositSats(amountSats: amountSats, feeSats: fee, subtractFee: _subtractFeeFromAmount);
  }

  List<PsbtDraft> get drafts => draftProvider.drafts;

  /// 0 is Create Transaction; a draft sits at its list index + 1.
  int sendTabIndex = 0;

  /// The send tab a draft sits on: 0 is Create Transaction, a draft is at its
  /// list index plus one. An unknown id falls back to the create form.
  static int draftTabIndex(List<PsbtDraft> drafts, String id) {
    final index = drafts.indexWhere((d) => d.id == id);
    return index >= 0 ? index + 1 : 0;
  }

  /// Opens the draft's own panel.
  void selectDraftById(String id) {
    openDraftId = id;
    selectSendTab(draftTabIndex(drafts, id));
  }

  void selectSendTab(int index) {
    sendTabIndex = index;
    notifyListeners();
  }

  /// The saved transaction that the Send panel shows in place of the form, or null.
  String? openDraftId;

  void closeDraft() {
    openDraftId = null;
    notifyListeners();
  }

  /// Takes the fee from the amount of the sole recipient, or adds it on top.
  void setSubtractFee(bool subtractFee) {
    _maxPayer = null;
    recipients.first.subtractFee = subtractFee;
    notifyListeners();
  }

  BitcoinUnit get currentUnit => settingsProvider.bitcoinUnit;

  List<AddressBookEntry> get addressBookEntries => addressBookProvider.sendEntries;
  TextEditingController selectedUTXOs = TextEditingController();
  late TextEditingController feeController;

  /// All UTXOs from wallet (including frozen)
  List<UnspentOutput> get allUtxos => transactionsProvider.utxos.sorted(
    (a, b) {
      final dateCompare = b.receivedAt.toDateTime().compareTo(a.receivedAt.toDateTime());
      if (dateCompare != 0) {
        return dateCompare;
      }
      return a.output.compareTo(b.output);
    },
  );

  /// The UTXOs automatic selection may take: not frozen, and not locked by a saved transaction.
  List<UnspentOutput> get availableUtxos => spendableAmong(allUtxos, heldOutpoints);

  /// The coins no new transaction may take: the frozen coins, and the coins of saved transactions.
  Set<String> get heldOutpoints =>
      CoinHolds(frozen: coinSelectionProvider.frozenOutpoints, locked: draftProvider.lockedOutpoints).all;

  static List<UnspentOutput> spendableAmong(List<UnspentOutput> utxos, Set<String> held) =>
      utxos.where((u) => !held.contains(u.output)).toList();

  /// The sats a send can spend without a pick: the safe coins that no hold keeps.
  static int freeSats(List<UnspentOutput> utxos, Set<String> held) =>
      utxos.where((u) => u.safe && !held.contains(u.output)).fold(0, (sum, u) => sum + u.valueSats.toInt());

  List<UnspentOutput> selectedUtxos = [];

  /// Coin selection strategy (from provider)
  CoinSelectionStrategy get coinSelectionStrategy => coinSelectionProvider.strategy;

  List<RecipientModel> recipients = [];

  /// The recipient MAX filled, and the total of the form then. That recipient
  /// pays the fee until the form changes. A sole recipient is here only in Modern.
  ({RecipientModel recipient, int totalSats})? _maxPayer;
  BitcoinUnit? _previousUnit;

  /// The fee target in blocks. Null when the user types the fee.
  int? selectedConfTarget = 1;
  bool get customFee => selectedConfTarget == null;
  double? _estimatedSatPerVByte;
  bool _feePreviewRunning = false;
  String? _feePreviewKey;
  DateTime _feePreviewKeyAt = DateTime.now();
  Timer? _feePreviewErrorTimer;
  String? _pricedKey;
  String? _failedKey;
  String? _failedError;
  List<UnspentOutput> _pricedInputs = const [];
  UnspentOutput? _pricedNotificationInput;
  wmpb.PreviewSendResponse? _priced;

  /// True when the summary shows an estimate: a first BIP47 payment that can
  /// spend the notification change, which no preview can build.
  bool get feeIsEstimate => _formPreview?.feeIsEstimate ?? false;

  /// The preview of the form as it is. Null while no preview priced it.
  wmpb.PreviewSendResponse? get _formPreview {
    final key = _currentFeePreviewKey();
    return key != null && key == _pricedKey ? _priced : null;
  }

  /// True when the estimate of the fee target or the preview of this form failed, so no fee of this send is known.
  bool get feeFailed => feeTargetError != null || (_failedKey != null && _currentFeePreviewKey() == _failedKey);

  /// True when each recipient has an address and an amount.
  bool get hasSend => _destinationsWith() != null;

  bool showTransactionGraph = false;

  void toggleTransactionGraph() {
    showTransactionGraph = !showTransactionGraph;
    notifyListeners();
  }

  String get walletName => _walletReader.activeWallet?.name ?? 'this wallet';

  int get amountSats => recipients.fold(
    0,
    (sum, r) =>
        sum + (r.amountController.text.isEmpty ? 0 : parseAmountToSatoshis(r.amountController.text, currentUnit)),
  );

  int get feeSats => feeController.text.isEmpty ? 0 : parseAmountToSatoshis(feeController.text, currentUnit);

  /// What [recipient] gets: the amount in its field, less the fee when it pays one that is known.
  int recipientSats(RecipientModel recipient) {
    final text = recipient.amountController.text;
    final sats = parseAmountToSatoshis(text.isEmpty ? '0' : text, currentUnit);
    return recipient == _feePayer && hasSend && !feeFailed ? max(sats - paidFeeSats, 0) : sats;
  }

  /// What all recipients get.
  int get recipientsSats => recipients.map(recipientSats).sum;

  /// Why the coins of the wallet are not known, or null.
  String? get coinsError => transactionsProvider.coinsError;

  /// What the payment pays as a fee. The fee of the BIP47 notification is not in it.
  int get paidFeeSats => _formPreview?.feeSats.toInt() ?? feeSats;

  int get totalSats => switch (_formPreview) {
    final preview? => previewTotalSats(preview, amountSats: amountSats, subtractFee: _subtractFeeFromAmount),
    null => _subtractFeeFromAmount ? amountSats : amountSats + feeSats,
  };

  /// What a first BIP47 payment pays for its notification: the fee and the dust output. 0 when the send has none.
  int get notificationCostSats => switch (_formPreview) {
    final preview? => previewNotificationCostSats(preview),
    null => 0,
  };

  /// The confirmed balance of the wallet. Null while its last read failed, so no old balance shows as current.
  int? get balanceSats => balanceProvider.error == null ? btcToSatoshi(balanceProvider.balance) : null;

  /// Why the last read of the coins or the balance failed, or null. The old values are not current then.
  String? get _walletReadError => transactionsProvider.coinsError ?? balanceProvider.error;

  /// The rate of the fee target. Null for a fee the user types or a target with no estimate.
  double? get estimatedSatPerVByte => customFee ? null : _estimatedSatPerVByte;

  /// Shows the send in the other unit: sats for BTC, BTC for sats.
  Future<void> swapUnit() async {
    try {
      await settingsProvider.updateBitcoinUnit(currentUnit == BitcoinUnit.btc ? BitcoinUnit.sats : BitcoinUnit.btc);
    } catch (error) {
      setSendError('Could not change the unit: ${errorReason(error)}');
    }
  }

  /// The coins the send spends. The address comes from the wallet coin list.
  List<GraphLine> get graphSpends {
    final addresses = {for (final u in allUtxos) u.output: u.address};
    return [
      for (final u in graphInputs(
        selected: selectedUtxos,
        currentKey: _currentFeePreviewKey(),
        pricedKey: _pricedKey,
        pricedInputs: _pricedInputs,
      ))
        GraphLine(sats: u.valueSats.toInt(), address: addresses[u.output] ?? u.address, kind: FlowKind.input),
    ];
  }

  List<GraphLine> get graphCreates {
    final preview = _formPreview;
    if (preview == null || preview.outputs.isEmpty) {
      return const [];
    }
    return sendGraphCreates(preview, addresses: recipients.map((r) => r.address).toList());
  }

  String? sendError;

  /// The payment that went out last, or null.
  SentPayment? sent;

  void leaveReceipt() {
    if (sent != null) {
      sent = null;
      notifyListeners();
    }
  }

  /// What the recipients of the form get, without a fee that comes out of an amount.
  int get _paidSats => switch (_formPreview) {
    final preview? when preview.outputs.isNotEmpty =>
      preview.outputs.where((o) => !o.isChange && o.address.isNotEmpty).map((o) => o.amountSats.toInt()).sum,
    _ => amountSats - (_subtractFeeFromAmount ? paidFeeSats : 0),
  };

  /// Keeps what the form pays, for the receipt of the transaction that sends [sats] of it.
  SentPayment Function(String txid) _payment(int sats, {String? chain}) {
    final addresses = {for (final r in recipients) r.address};
    final address = addresses.length == 1 ? addresses.first : null;
    final count = addresses.length;
    final estimate = feeIsEstimate && _subtractFeeFromAmount;
    return (txid) => (sats: sats, estimate: estimate, address: address, recipients: count, txid: txid, chain: chain);
  }

  /// Why the estimate of the selected fee target failed. A form edit keeps it.
  String? feeTargetError;

  /// The error under the send buttons.
  String? get shownError => sendError ?? maxError ?? _previewError ?? feeTargetError;

  /// The error under the deposit button. A deposit has no preview.
  String? get depositShownError => sendError ?? maxError ?? feeTargetError;

  /// Why MAX filled no amount, and the form and coins it saw then.
  ({String form, String message})? _maxFailure;

  /// Why MAX filled no amount. Null once the form or the coins change.
  String? get maxError => _maxFailure?.form == _maxFormKey() ? _maxFailure?.message : null;

  String get _selectedOutputs => (selectedUtxos.map((u) => u.output).toList()..sort()).join(',');

  String _maxFormKey() => [
    recipients.map((r) => '${r.addressController.text}=${r.amountController.text}').join(','),
    transactionsProvider.coinsRead,
    _walletReadError,
    (allUtxos.map((u) => '${u.output}:${u.safe}').toList()..sort()).join(','),
    (heldOutpoints.toList()..sort()).join(','),
    _selectedOutputs,
  ].join('|');

  void _failMax(String message) {
    _maxFailure = (form: _maxFormKey(), message: message);
    notifyListeners();
  }

  /// Why the preview of the form as it is failed. Null once the form, its wallet or its coins change.
  String? get _previewError => _failedKey != null && _currentFeePreviewKey() == _failedKey ? _failedError : null;

  void setSendError(String? error) {
    sendError = error;
    notifyListeners();
  }

  void _onFormChanged() {
    _openPastedRequests();
    if (_maxPayer case final payment? when amountSats != payment.totalSats) {
      _dropMaxPayer();
    }
    sendError = null;
    notifyListeners();
  }

  /// Puts the fee back on top.
  void _dropMaxPayer() {
    _maxPayer?.recipient.subtractFee = false;
    _maxPayer = null;
  }

  /// Other coins void the amount that MAX filled. A sole recipient keeps it, and its fee, until the amount changes.
  void _dropSharedMaxPayer() {
    if (recipients.length > 1) {
      _dropMaxPayer();
    }
  }

  void _onUnitChanged() {
    final newUnit = currentUnit;
    if (_previousUnit != null && _previousUnit != newUnit) {
      // The fields change one by one, so a half-converted form must not drop MAX.
      final maxPayer = _maxPayer;
      _maxPayer = null;
      _convertAllAmountsToNewUnit(_previousUnit!, newUnit);
      _maxPayer = maxPayer;
    }
    _previousUnit = newUnit;
    notifyListeners();
  }

  void _convertAllAmountsToNewUnit(BitcoinUnit fromUnit, BitcoinUnit toUnit) {
    // Convert fee
    if (feeController.text.isNotEmpty) {
      final feeSats = parseAmountToSatoshis(feeController.text, fromUnit);
      if (toUnit == BitcoinUnit.btc) {
        feeController.text = satoshiToBTC(feeSats).toStringAsFixed(8);
      } else {
        feeController.text = feeSats.toString();
      }
    }

    // Convert all recipient amounts
    for (final recipient in recipients) {
      if (recipient.amountController.text.isNotEmpty) {
        final amountSats = parseAmountToSatoshis(recipient.amountController.text, fromUnit);
        if (toUnit == BitcoinUnit.btc) {
          recipient.amountController.text = satoshiToBTC(amountSats).toStringAsFixed(8);
        } else {
          recipient.amountController.text = amountSats.toString();
        }
      }
    }
  }

  SendPageViewModel() {
    _previousUnit = currentUnit;
    if (currentUnit == BitcoinUnit.btc) {
      feeController = TextEditingController(text: '0.00010000');
    } else {
      feeController = TextEditingController(text: '10000');
    }
    feeController.addListener(_onFormChanged);
    addressBookProvider.addListener(notifyListeners);
    balanceProvider.addListener(notifyListeners);
    transactionsProvider.addListener(_refreshSelectedUtxos);
    coinSelectionProvider.addListener(notifyListeners);
    settingsProvider.addListener(_onUnitChanged);
    draftProvider.addListener(notifyListeners);
    _estimatedWalletId = _walletReader.activeWalletId;
    _walletReader.addListener(_onWalletChanged);
    _tipHash = blockchainProvider.blocks.firstOrNull?.hash;
    blockchainProvider.addListener(_onBlockchainChanged);
    init();
    final initialRecipient = RecipientModel();
    initialRecipient.addListener(_onFormChanged);
    recipients = [initialRecipient];
    unawaited(warmCoinSelection(_orchestratorWallet, _walletReader.activeWalletId, availableUtxos));
  }

  /// Core's first coin selection after a boot is slow. This preview, which the
  /// page drops, makes the first preview of the user fast. It signs nothing,
  /// keeps no coin lock and takes no receive address.
  static Future<void> warmCoinSelection(
    OrchestratorWalletRPC wallet,
    String? walletId,
    List<UnspentOutput> coins,
  ) async {
    final coin = coins.firstOrNull;
    if (walletId == null || coin == null) {
      return;
    }
    try {
      await wallet.previewSend(walletId: walletId, destinations: {coin.address: dustSats}, feeRateSatPerVbyte: 1);
    } catch (_) {
      // The preview of the user shows its own error.
    }
  }

  /// Saves the strategy. A failure shows under the send buttons.
  Future<void> setCoinSelectionStrategy(CoinSelectionStrategy strategy) async {
    try {
      await bitwindowd.wallet.setCoinSelectionStrategy(_toProto(strategy));
      await coinSelectionProvider.refresh();
    } catch (error) {
      setSendError(errorReason(error));
      return;
    }
    notifyListeners();
  }

  pb.CoinSelectionStrategy _toProto(CoinSelectionStrategy strategy) {
    switch (strategy) {
      case CoinSelectionStrategy.largestFirst:
        return pb.CoinSelectionStrategy.COIN_SELECTION_STRATEGY_LARGEST_FIRST;
      case CoinSelectionStrategy.smallestFirst:
        return pb.CoinSelectionStrategy.COIN_SELECTION_STRATEGY_SMALLEST_FIRST;
      case CoinSelectionStrategy.random:
        return pb.CoinSelectionStrategy.COIN_SELECTION_STRATEGY_RANDOM;
      case CoinSelectionStrategy.branchAndBound:
        return pb.CoinSelectionStrategy.COIN_SELECTION_STRATEGY_BRANCH_AND_BOUND;
    }
  }

  /// Keeps each picked coin that the wallet still holds.
  void _refreshSelectedUtxos() {
    selectedUtxos = coinsAt(allUtxos, selectedUtxos.map((u) => u.output));
    notifyListeners();
  }

  Future<void> init() async {
    final estimate = selectFeeTarget(1);
    // Refresh on open — the provider's startup fetch can race bitwindowd's
    // connection, leaving the dropdown empty until some later refetch.
    await addressBookProvider.fetch();
    await estimate;
  }

  @override
  void dispose() {
    for (final recipient in recipients) {
      recipient.removeListener(_onFormChanged);
    }
    addressBookProvider.removeListener(notifyListeners);
    balanceProvider.removeListener(notifyListeners);
    transactionsProvider.removeListener(_refreshSelectedUtxos);
    coinSelectionProvider.removeListener(notifyListeners);
    settingsProvider.removeListener(_onUnitChanged);
    draftProvider.removeListener(notifyListeners);
    _walletReader.removeListener(_onWalletChanged);
    blockchainProvider.removeListener(_onBlockchainChanged);
    feeController.removeListener(_onFormChanged);
    _feePreviewErrorTimer?.cancel();
    super.dispose();
  }

  @override
  void notifyListeners() {
    _scheduleFeePreview();
    super.notifyListeners();
  }

  /// The address and the amount of each recipient.
  List<(String, int)> get _typedPayments => [
    for (final r in recipients) (r.address, parseAmountToSatoshis(r.amountController.text, currentUnit)),
  ];

  Future<void> onUseAvailableBalance(int index) async {
    _maxFailure = null;
    if (_walletReadError case final error?) {
      _failMax(error);
      return;
    }
    try {
      final selectedSats = selectedUtxos.fold<int>(0, (sum, utxo) => sum + utxo.valueSats.toInt());
      final availableSats = selectedSats > 0 && !deposits ? selectedSats : freeSats(allUtxos, heldOutpoints);
      if (availableSats == 0) {
        _failMax(switch (allUtxos) {
          [] when !transactionsProvider.coinsRead => coinsNotReadError,
          [] => noCoinsError,
          _ when availableUtxos.isEmpty => everyCoinHeldError,
          _ => unconfirmedCoinsError,
        });
        return;
      }
      var otherSats = 0;
      for (var i = 0; i < recipients.length; i++) {
        if (i != index) {
          otherSats += parseAmountToSatoshis(recipients[i].amountController.text, currentUnit);
        }
      }

      final walletId = _walletReader.activeWalletId;
      final recipientCount = recipients.length;
      final recipient = recipients[index];
      final payments = _typedPayments;
      final selection = selectedUtxos.map((u) => u.output).toList();
      final keepBackSats = deposits ? 0 : await _notificationKeepBack(index, availableSats, otherSats);
      final formChanged =
          disposed ||
          _walletReader.activeWalletId != walletId ||
          recipients.length != recipientCount ||
          recipients[index] != recipient ||
          (_modernLook && !const ListEquality<(String, int)>().equals(_typedPayments, payments)) ||
          !const ListEquality<String>().equals(selectedUtxos.map((u) => u.output).toList(), selection);
      if (keepBackSats == null || formChanged) {
        return;
      }
      final amount = maxSendAmountSats(
        availableSats: availableSats,
        otherRecipientsSats: otherSats,
        notificationKeepBackSats: keepBackSats,
      );
      if (amount == 0) {
        _failMax(othersTakeAllError);
        return;
      }
      final maxSetsPayer = recipientCount > 1 || (_modernLook && (_maxPayer != null || !recipient.subtractFee));
      _dropMaxPayer();
      for (final r in recipients) {
        r.subtractFee = r == recipient;
      }
      recipient.amountController.text = amountTextInUnit(amount, currentUnit);
      if (maxSetsPayer) {
        _maxPayer = (recipient: recipient, totalSats: amountSats);
      }
      notifyListeners();
    } catch (error) {
      setSendError(errorReason(error));
    }
  }

  void clearAddress() {
    notifyListeners();
  }

  /// Coins this send may spend that also exist unspent on the other chain, so
  /// spending them here replays the same transaction there.
  /// The backend funds from every coin the wallet holds. A frozen coin is
  /// bitwindow's own mark, so the backend can still spend it.
  List<UnspentOutput> get splittableInputs => splittableAmong(
    selectedUtxos,
    allUtxos,
    requiredSats: _sendTotalSats,
    preForkOutpoints: GetIt.I<ForkProvider>().claimOutpoints,
    preForkKnown: GetIt.I<ForkProvider>().claimsLoaded,
    replayedTxids: GetIt.I<ForkProvider>().replayedTxids,
  );

  /// The sats the send pays out, plus the fee the wallet adds on top.
  int get _sendTotalSats {
    final amounts = recipients.fold<int>(
      0,
      (sum, r) =>
          sum + parseAmountToSatoshis(r.amountController.text.isEmpty ? '0' : r.amountController.text, currentUnit),
    );
    if (_subtractFeeFromAmount) {
      return amounts;
    }
    return amounts + parseAmountToSatoshis(feeController.text.isEmpty ? '0' : feeController.text, currentUnit);
  }

  /// The coins of a send that exist on both chains. A selection that cannot pay
  /// the send is not the whole input set: the backend adds more coins from the
  /// wallet, so every available coin counts. A pre-fork coin the split engine
  /// did not check yet counts too, because it can still exist on both chains.
  static List<UnspentOutput> splittableAmong(
    List<UnspentOutput> selected,
    List<UnspentOutput> available, {
    int requiredSats = 0,
    Set<String> preForkOutpoints = const {},
    bool preForkKnown = true,
    Set<String> replayedTxids = const {},
  }) {
    final selectedSats = selected.fold<int>(0, (sum, u) => sum + u.valueSats.toInt());
    final source = selected.isNotEmpty && selectedSats >= requiredSats ? selected : available;
    return source.where((u) {
      // An unprotected send replays, so its own outputs land on both chains.
      if (replayedTxids.contains(u.output.split(':').first)) {
        return true;
      }
      if (u.hasSplittable()) {
        return u.splittable;
      }
      // The pre-fork set is unread, so an unchecked coin can still be on both.
      return !preForkKnown || preForkOutpoints.contains(u.output);
    }).toList();
  }

  /// Asks about replay protection when the send spends a coin that exists on
  /// both chains. Returns null when the user cancels. `risky` stays false for a
  /// send whose coins live on one chain, so its own outputs raise no warning.
  Future<({bool allowReplay, bool risky})?> askReplayProtect(BuildContext context) async {
    const safe = (allowReplay: false, risky: false);
    // A chain whose nodes reject the magic locktime has no protection to offer.
    if (!GetIt.I<ForkProvider>().replayProtectionAvailable) {
      return safe;
    }
    final splittable = splittableInputs;
    // Before the coins read, the backend still funds from its own pool, so the send stays a risk.
    final coinsKnown = transactionsProvider.coinsRead;
    if (splittable.isEmpty && coinsKnown) {
      return safe;
    }
    final choice = await askReplayProtection(context, coins: splittable, coinsKnown: coinsKnown);
    switch (choice) {
      case ReplayChoice.cancel:
        return null;
      case ReplayChoice.sendPlain:
        return (allowReplay: true, risky: true);
      case ReplayChoice.sendProtected:
        return (allowReplay: false, risky: true);
    }
  }

  /// Sends to a BIP47 payment code at once. Its notification broadcasts in
  /// the same call, so it cannot wait in a saved transaction.
  Future<void> sendNow(BuildContext context) async {
    setSendError(null);
    final form = _shownForm;
    final cost = _shownCost;
    final plan = await askReplayProtect(context);
    if (plan == null || !context.mounted) {
      return;
    }
    final allowReplay = plan.allowReplay;

    if (_formError case final error?) {
      setSendError(error);
      return;
    }
    final feeSats = parseAmountToSatoshis(feeController.text, currentUnit);

    setBusy(true);
    if (!await _confirmFeeIsPriced(form, cost)) {
      setBusy(false);
      return;
    }

    final destinations = <String, int>{};
    for (final r in recipients) {
      final address = r.address;
      destinations[address] =
          (destinations[address] ?? 0) + parseAmountToSatoshis(r.amountController.text, currentUnit);
    }
    final payment = _payment(_paidSats);

    try {
      final walletId = _walletReader.activeWalletId;
      if (walletId == null) {
        throw Exception('No active wallet');
      }

      final fee = sendFee(estimatedSatPerVByte: _estimatedSatPerVByte, typedFeeSats: feeSats);
      final txid = (await _orchestratorWallet.sendTransaction(
        walletId: walletId,
        destinations: destinations,
        feeRateSatPerVbyte: fee.feeRateSatPerVbyte,
        fixedFeeSats: fee.fixedFeeSats,
        subtractFeeFromAmount: _subtractFeeFromAmount,
        subtractFeeFromAddress: _feePayerAddress,
        requiredInputs: _sendInputs,
        notificationInput: _sendNotificationInput,
        allowReplay: allowReplay,
      )).txid;
      if (plan.risky && allowReplay) {
        GetIt.I<ForkProvider>().rememberUnprotectedSend(txid);
      }
      sent = payment(txid);
      await clearAll();
      log.d('Sent transaction: txid=$txid');
      final network = GetIt.I.get<BitcoinConfProvider>().network;
      GetIt.I.get<NotificationProvider>().add(
        title: 'Transaction Sent',
        content: txid,
        dialogType: DialogType.info,
        links: [NotificationLink(text: 'View Transaction', url: mempoolTxUrl(txid, network))],
      );
    } catch (error) {
      log.e('Error sending transaction: $error');
      _showFailure('Could not send transaction', error);
    } finally {
      setBusy(false);
      notifyListeners();
      await _readWallet();
    }
  }

  /// Shows why a payment failed: on the page, or as a notification once the user closed it.
  void _showFailure(String title, Object error) {
    sendError = '$title: ${errorReason(error)}';
    if (disposed) {
      GetIt.I.get<NotificationProvider>().add(
        title: title,
        content: errorReason(error),
        dialogType: DialogType.error,
      );
    }
  }

  /// Sends the amount to the sidechain of the deposit address at once. A second press while it runs does nothing.
  Future<void> depositNow() async {
    if (isBusy) {
      return;
    }
    setBusy(true);
    try {
      await _deposit();
    } finally {
      setBusy(false);
    }
  }

  Future<void> _deposit() async {
    setSendError(null);
    final walletId = activeWalletId;
    final form = _shownForm;
    await _newestFeeEstimate();
    if (!_paysStill(form)) {
      return;
    }
    if (!customFee && _estimatedSatPerVByte == null) {
      return;
    }
    if (depositError case final error?) {
      setSendError(error);
      return;
    }
    final target = deposit;
    final recipient = recipients.firstOrNull;
    if (target == null || recipient == null) {
      return;
    }
    if (walletId == null) {
      setSendError('No active wallet');
      return;
    }
    final fee = depositFeeSats;
    if (fee == null) {
      setSendError('No fee estimate yet. Pick a fee target again, or type a fee.');
      return;
    }
    final amounts = depositSats(amountSats: amountSats, feeSats: fee, subtractFee: _subtractFeeFromAmount);
    final error = depositFieldsError(
      address: recipient.address,
      amount: satoshiToBTC(amounts.deposited).toStringAsFixed(8),
      fee: satoshiToBTC(fee).toStringAsFixed(8),
      slot: target.slot,
      name: target.chainName,
    );
    if (error != null) {
      setSendError(error);
      return;
    }
    final balance = balanceSats;
    if (balance == null) {
      setSendError(_walletReadError);
      return;
    }
    if (amounts.total > balance) {
      setSendError('The amount and the fee are more than the available balance');
      return;
    }

    final payment = _payment(amounts.deposited, chain: target.chainName);
    try {
      final txid = await bitwindowd.wallet.createSidechainDeposit(
        walletId,
        target.slot,
        recipient.address,
        satoshiToBTC(amounts.deposited),
        satoshiToBTC(fee),
      );
      sent = payment(txid);
      await clearAll();
      log.d('Deposited to slot ${target.slot}: txid=$txid');
      final network = GetIt.I.get<BitcoinConfProvider>().network;
      GetIt.I.get<NotificationProvider>().add(
        title: 'Deposit Sent to ${target.chainName}',
        content: txid,
        dialogType: DialogType.info,
        links: [NotificationLink(text: 'View Transaction', url: mempoolTxUrl(txid, network))],
      );
    } catch (error) {
      log.e('Error creating deposit: $error');
      _showFailure('Could not create deposit', error);
    } finally {
      notifyListeners();
      await _readWallet();
      await GetIt.I<SidechainProvider>().fetch();
    }
  }

  /// Reads the coins, the address book and the balance again after a send.
  Future<void> _readWallet() async {
    await transactionsProvider.fetch();
    await addressBookProvider.fetch();
    await balanceProvider.fetch();
  }

  /// True while [createTransaction] builds, signs, and saves.
  bool creating = false;
  int _createRun = 0;

  /// Builds the transaction, signs it when this computer holds the key, and
  /// saves it in its own tab. Nothing goes to the network.
  Future<void> createTransaction(BuildContext context) async {
    setSendError(null);
    final form = _shownForm;
    final cost = _shownCost;
    final walletId = form.walletId;
    if (walletId == null) {
      return;
    }
    final plan = await askReplayProtect(context);
    if (plan == null || !context.mounted) {
      return;
    }
    final run = ++_createRun;
    creating = true;
    notifyListeners();
    try {
      await _createDraft(walletId, run, allowReplay: plan.allowReplay, form: form, cost: cost);
    } finally {
      if (run == _createRun && !disposed) {
        creating = false;
        notifyListeners();
      }
    }
  }

  /// Stops the build. A result that arrives later saves nothing.
  void cancelCreate() {
    _createRun++;
    creating = false;
    notifyListeners();
  }

  Future<void> _createDraft(
    String walletId,
    int run, {
    required bool allowReplay,
    required _ShownForm form,
    required ({int fee, int total}) cost,
  }) async {
    final generation = draftProvider.generation;
    // The PSBT belongs to the wallet and the network that built it.
    bool moved() => activeWalletId != walletId || draftProvider.generation != generation;
    bool canceled() => run != _createRun || disposed || moved();
    try {
      final draft = await buildSignAndSave(
        build: () async => (await _buildPsbt(allowReplay: allowReplay, form: form, cost: cost))?.psbt,
        sign: holdsKey ? (psbt) => _orchestratorWallet.signPsbt(walletId: walletId, psbtBase64: psbt) : null,
        save: (psbt) => draftProvider.create(psbt, walletId: walletId),
        discard: draftProvider.delete,
        canceled: canceled,
      );
      if (draft == null) {
        if (run == _createRun && !disposed && moved()) {
          setSendError('The active wallet or network changed. Create the transaction again.');
        }
        return;
      }
      sendTabIndex = draftTabIndex(drafts, draft.id);
      openDraftId = draft.id;
      await clearAll();
    } catch (error) {
      log.e('Error creating transaction: $error');
      setSendError('Could not create the transaction: ${errorReason(error)}');
    }
  }

  /// [form] and [cost] are the payment the user saw before a question; a changed wallet or payment stops the build.
  Future<({String psbt, SentPayment Function(String txid) payment})?> _buildPsbt({
    required bool allowReplay,
    required _ShownForm form,
    required ({int fee, int total}) cost,
  }) async {
    if (_formError case final error?) {
      setSendError(error);
      return null;
    }
    final feeSats = parseAmountToSatoshis(feeController.text, currentUnit);
    if (!await _confirmFeeIsPriced(form, cost)) {
      return null;
    }

    setBusy(true);
    try {
      final walletId = _walletReader.activeWalletId;
      if (walletId == null) {
        throw Exception('No active wallet');
      }

      final destinations = <String, int>{};
      for (final r in recipients) {
        final satoshis = parseAmountToSatoshis(r.amountController.text, currentUnit);
        final address = r.address;
        destinations[address] = (destinations[address] ?? 0) + satoshis;
      }

      final payment = _payment(_paidSats);
      final fee = sendFee(estimatedSatPerVByte: _estimatedSatPerVByte, typedFeeSats: feeSats);
      final psbt = await _orchestratorWallet.createPsbt(
        walletId: walletId,
        destinations: destinations,
        feeRateSatPerVbyte: fee.feeRateSatPerVbyte,
        fixedFeeSats: fee.fixedFeeSats,
        subtractFeeFromAmount: _subtractFeeFromAmount,
        subtractFeeFromAddress: _feePayerAddress,
        requiredInputs: _sendInputs,
        allowReplay: allowReplay,
        coinOrder: coinSelectionStrategy.coinOrder,
      );
      return (psbt: psbt, payment: payment);
    } catch (error) {
      log.e('Error building unsigned PSBT: $error');
      sendError = 'Could not build PSBT: ${errorReason(error)}';
      return null;
    } finally {
      setBusy(false);
      notifyListeners();
    }
  }

  /// Builds the send, lets [signer] sign it, and broadcasts it. A broadcast clears the form, as a send does.
  Future<void> signExternally(BuildContext context, PsbtSigner signer) async {
    final walletId = activeWalletId;
    if (walletId == null) {
      return;
    }
    setSendError(null);
    final form = _shownForm;
    final cost = _shownCost;
    final plan = await askReplayProtect(context);
    if (plan == null || !context.mounted) {
      return;
    }
    final built = await _buildPsbt(allowReplay: plan.allowReplay, form: form, cost: cost);
    if (built == null || !context.mounted) {
      return;
    }
    final String? txid;
    try {
      txid = await signAndBroadcast(context, walletId: walletId, unsignedPsbtBase64: built.psbt, signer: signer);
    } catch (e) {
      _showFailure('Failed to broadcast', e);
      notifyListeners();
      return;
    }
    if (txid == null) {
      return;
    }
    if (plan.risky && plan.allowReplay) {
      GetIt.I<ForkProvider>().rememberUnprotectedSend(txid);
    }
    if (context.mounted) {
      showSailToast(context, 'Transaction broadcast', variant: SailToastVariant.success);
    }
    sent = built.payment(txid);
    await clearAll();
    await _readWallet();
  }

  /// The number of the form. It changes when the form starts again or takes coins from another page.
  int formId = 0;

  Future<void> clearAll() async {
    formId++;
    _maxPayer = null;
    // Remove listeners from all recipients
    for (final recipient in recipients) {
      recipient.removeListener(_onFormChanged);
    }
    recipients.clear();

    // Optionally, add a new empty recipient and attach listener
    final initialRecipient = RecipientModel();
    initialRecipient.addListener(_onFormChanged);
    recipients.add(initialRecipient);
    if (currentUnit == BitcoinUnit.btc) {
      feeController.text = '0.00010000';
    } else {
      feeController.text = '10000';
    }
    _estimatedSatPerVByte = null;
    selectedUtxos = [];
    _openedUri = null;
    notifyListeners();

    unawaited(selectFeeTarget(1));
  }

  void onAddressSelected(int index, AddressBookEntry? entry) {
    if (entry != null) {
      recipients[index].addressController.text = displayAddress(entry.address);
      notifyListeners();
    }
  }

  Future<void> saveToAddressBook(BuildContext context, String address) async {
    if (address.isEmpty) {
      return;
    }
    if (!context.mounted) {
      return;
    }

    SaveToAddressBookDialog form({Future<void> Function()? close}) => SaveToAddressBookDialog(
      address: address,
      initialLabel: uriLabelFor(_openedUri, address),
      addressBookProvider: addressBookProvider,
      log: log,
      close: close,
    );
    if (context.sailTheme.isClassic) {
      await showThemedDialog(context: context, builder: (context) => form());
    } else {
      await ModernColumns.ask(context, (context, close) => form(close: close));
    }
  }

  BitcoinURI? _openedUri;

  void handleBitcoinURI(BitcoinURI uri) async {
    await clearAll();
    if (recipients.isNotEmpty) {
      sent = null;
      openDraftId = null;
      _openedUri = uri;
      recipients.first.fill(uri, currentUnit);
    }
    notifyListeners();
  }

  /// Splits a whole payment request in an address field into its address and amount.
  void _openPastedRequests() {
    if (recipients.none((r) => r.requestError != null || BitcoinURI.hasScheme(r.addressController.text))) {
      return;
    }
    final network = GetIt.I.get<BitcoinConfProvider>().network;
    for (final recipient in recipients) {
      if (recipient.openRequest(network, currentUnit) case final uri?) {
        _openedUri = uri;
        if (_modernLook && uri.amount != null && _maxPayer?.recipient == recipient) {
          _dropMaxPayer();
        }
      }
    }
  }

  /// Selects the spendable coins of [outpoints] and returns how many it took.
  int selectOutpoints(Iterable<String> outpoints) {
    _dropSharedMaxPayer();
    formId++;
    openDraftId = null;
    selectedUtxos = coinsAt(availableUtxos, outpoints);
    notifyListeners();
    return selectedUtxos.length;
  }

  static List<UnspentOutput> coinsAt(List<UnspentOutput> utxos, Iterable<String> outpoints) {
    final wanted = outpoints.toSet();
    return utxos.where((u) => wanted.contains(u.output)).toList();
  }

  void onSelectionChanged(List<UnspentOutput> selected) {
    _dropSharedMaxPayer();
    selectedUtxos = coinsAt(allUtxos, selected.map((u) => u.output));
    notifyListeners();
  }

  /// The recipient that pays the fee out of its amount: the sole recipient
  /// with the box clear, or the recipient MAX filled. Null adds the fee on top.
  RecipientModel? get _feePayer =>
      recipients.length == 1 ? (recipients.first.subtractFee ? recipients.first : null) : _maxPayer?.recipient;

  bool get _subtractFeeFromAmount => _feePayer != null;

  /// True when the wallet adds coins to the selected ones, to pay the whole send or its BIP47 notification.
  bool get addsCoins {
    final notification = _sendNotificationInput;
    final cost = knownSummarySats(totalSats, hasSend: hasSend, feeFailed: feeFailed) ?? amountSats;
    return selectedUtxos.isNotEmpty &&
        (selectedUtxos.map((u) => u.valueSats.toInt()).sum < cost ||
            (notification != null && selectedUtxos.none((u) => u.output == notification.output)));
  }

  /// The address that pays the fee of a send to more recipients. A sole
  /// recipient needs no name.
  String get _feePayerAddress => recipients.length > 1 ? _feePayer?.address ?? '' : '';

  void addRecipient() {
    _maxPayer = null;
    // A new recipient voids MAX, so the fee goes back on top.
    for (final r in recipients) {
      r.subtractFee = false;
    }
    final recipient = RecipientModel();
    recipient.addListener(_onFormChanged);
    recipients.add(recipient);
    notifyListeners();
  }

  void removeRecipient(int index) {
    if (recipients.length <= 1) {
      return;
    }
    _dropMaxPayer();
    recipients[index].removeListener(_onFormChanged);
    recipients.removeAt(index);
    notifyListeners();
  }

  int get _estimatedTxVBytes {
    final numInputs = selectedUtxos.isEmpty ? 2 : selectedUtxos.length;
    final numOutputs = recipients.length + 1; // recipients + change
    return estimateTxVBytes(numInputs: numInputs, numOutputs: numOutputs);
  }

  double? get _feeRateSatPerVbyte => _estimatedSatPerVByte;

  Map<String, int>? _destinationsWith({int? index, int? sats}) => recipients.any((r) => addressErrorOf(r) != null)
      ? null
      : sendDestinations([
          for (var i = 0; i < recipients.length; i++)
            (
              address: recipients[i].address,
              sats: i == index ? sats! : parseAmountToSatoshis(recipients[i].amountController.text, currentUnit),
            ),
        ]);

  /// Why the address of [recipient] is no address of the node network, or null.
  /// A payment code and a deposit address have their own checks.
  String? addressErrorOf(RecipientModel recipient) {
    final address = recipient.address;
    if (address.isEmpty || isPaymentCode(address) || isDepositAddress(recipient)) {
      return null;
    }
    return addressError(address, GetIt.I.get<BitcoinConfProvider>().network);
  }

  /// Why the recipients or the fee of the form cannot make a send, or null.
  String? get _formError {
    if (recipients.any((r) => r.address.isEmpty)) {
      return 'Please enter an address for all recipients.';
    }
    if (recipients.map(addressErrorOf).nonNulls.firstOrNull case final error?) {
      return error;
    }
    if (recipients.any((r) => r.amountController.text.trim().isEmpty)) {
      return 'Please enter an amount for all recipients.';
    }
    if (recipients.any((r) => parseAmountToSatoshis(r.amountController.text, currentUnit) <= 0)) {
      return 'Please enter a valid amount for all recipients.';
    }
    if (parseAmountToSatoshis(feeController.text, currentUnit) <= 0) {
      return 'Please enter a valid fee.';
    }
    return null;
  }

  /// The sats MAX keeps back for a BIP47 notification when the recipient at
  /// [index] takes every coin. Null after an error the page shows.
  Future<int?> _notificationKeepBack(int index, int availableSats, int otherSats) async {
    final rate = _feeRateSatPerVbyte;
    final notificationOnly = rate == null && recipients.length == 1 && sendsNow;
    if (rate == null && !notificationOnly) {
      return 0;
    }
    final walletId = _walletReader.activeWalletId;
    final destinations = _destinationsWith(index: index, sats: availableSats - otherSats);
    if (walletId == null || destinations == null) {
      setSendError('Enter an address and an amount for each recipient before you use Max.');
      return null;
    }
    try {
      // A first BIP47 payment cannot spend the coin of its notification, so
      // a small payment finds that coin before MAX fills the amount.
      final probe = await _orchestratorWallet.previewSend(
        walletId: walletId,
        destinations: _destinationsWith(index: index, sats: dustSats)!,
        feeRateSatPerVbyte: rate ?? 0.0,
        requiredInputs: selectedUtxos,
        notificationOnly: notificationOnly,
      );
      final notificationFeeSats = probe.notificationFeeSats.toInt();
      final keepBackSats = notificationOnly
          ? (selectedUtxos.isEmpty && notificationFeeSats > 0 ? notificationFeeSats + dustSats : 0)
          : notificationKeepBack(probe, coinsSelected: selectedUtxos.isNotEmpty);
      if (keepBackSats > 0 && availableSats - otherSats - keepBackSats < dustSats) {
        setSendError('The wallet has no coins left for the payment after the BIP47 notification.');
        return null;
      }
      return keepBackSats;
    } catch (error) {
      setSendError('Could not calculate the fee: ${errorReason(error)}');
      return null;
    }
  }

  /// The fee fields of a preview. Null while the form has no fee to price.
  ({double? feeRateSatPerVbyte, int? fixedFeeSats})? get _previewFeeFields {
    if (customFee ? feeSats <= 0 : _estimatedSatPerVByte == null) {
      return null;
    }
    return sendFee(estimatedSatPerVByte: estimatedSatPerVByte, typedFeeSats: feeSats);
  }

  String? _currentFeePreviewKey() {
    if (deposits) {
      return null;
    }
    final walletId = _walletReader.activeWalletId;
    final fee = _previewFeeFields;
    final destinations = _destinationsWith();
    if (walletId == null || fee == null || destinations == null) {
      return null;
    }
    return feePreviewKey(
      walletId: walletId,
      destinations: destinations,
      feeRateSatPerVbyte: fee.feeRateSatPerVbyte,
      fixedFeeSats: fee.fixedFeeSats,
      subtractFeeFromAmount: _subtractFeeFromAmount,
      subtractFeeFrom: _feePayerAddress,
      requiredOutpoints: selectedUtxos.map((u) => u.output),
      frozenOutpoints: heldOutpoints,
      walletCoins: allUtxos.map((u) => '${u.output}:${u.safe}'),
      walletRead: _walletReadError == null,
      coinOrder: coinSelectionStrategy.coinOrder,
    );
  }

  /// The coin the BIP47 notification of the priced send spends.
  UnspentOutput? get _sendNotificationInput => _formPreview == null ? null : _pricedNotificationInput;

  List<UnspentOutput> get _sendInputs => sendInputs(
    selected: selectedUtxos,
    currentKey: _currentFeePreviewKey(),
    pricedKey: _pricedKey,
    pricedInputs: _pricedInputs,
  );

  void _scheduleFeePreview() {
    if (disposed) {
      return;
    }
    final key = _currentFeePreviewKey();
    if (key == _feePreviewKey) {
      return;
    }
    _feePreviewKey = key;
    _feePreviewKeyAt = DateTime.now();
    _feePreviewErrorTimer?.cancel();
    if (key == null) {
      return;
    }
    if (_feePreviewRunning) {
      return;
    }
    _feePreviewRunning = true;
    unawaited(
      runNewest(() => disposed ? null : _feePreviewKey, _previewFee).whenComplete(() => _feePreviewRunning = false),
    );
  }

  /// Prices the form, which [key] identifies. The fee of a fee target goes in the fee field.
  /// A failure shows when the form stayed the same for [feePreviewErrorDelay],
  /// or at once when [errorNow] is set.
  Future<void> _previewFee(String key, {bool errorNow = false}) async {
    final fee = _previewFeeFields!;
    try {
      final preview = await _orchestratorWallet.previewSend(
        walletId: _walletReader.activeWalletId!,
        destinations: _destinationsWith()!,
        feeRateSatPerVbyte: fee.feeRateSatPerVbyte,
        fixedFeeSats: fee.fixedFeeSats,
        subtractFeeFromAmount: _subtractFeeFromAmount,
        subtractFeeFromAddress: _feePayerAddress,
        requiredInputs: selectedUtxos,
        coinOrder: coinSelectionStrategy.coinOrder,
      );
      if (disposed || key != _feePreviewKey) {
        return;
      }
      _feePreviewErrorTimer?.cancel();
      _failedKey = null;
      _failedError = null;
      UnspentOutput coin(wmpb.UnspentOutput i) => UnspentOutput(output: '${i.txid}:${i.vout}', valueSats: i.amountSats);
      _pricedKey = key;
      _pricedInputs = preview.inputs.map(coin).toList();
      _pricedNotificationInput = preview.hasNotificationInput() ? coin(preview.notificationInput) : null;
      _priced = preview;
      if (!customFee) {
        _setFeeFromSats(preview.feeSats.toInt());
      }
      notifyListeners();
    } catch (error) {
      if (disposed || key != _feePreviewKey) {
        return;
      }
      final message = 'Could not calculate the fee: ${errorReason(error)}';
      final wait = feePreviewErrorWait(_feePreviewKeyAt);
      if (errorNow || wait <= Duration.zero) {
        _failPreview(key, message);
        return;
      }
      _feePreviewErrorTimer?.cancel();
      _feePreviewErrorTimer = Timer(wait, () {
        if (!disposed && key == _feePreviewKey) {
          _failPreview(key, message);
        }
      });
    }
  }

  void _failPreview(String key, String message) {
    _failedKey = key;
    _failedError = message;
    notifyListeners();
  }

  /// Prices the form now when no preview priced it. False when the fee target
  /// has no rate, the send no longer costs [cost], the form is no longer [form] or the preview failed. The page
  /// shows why.
  Future<bool> _confirmFeeIsPriced(_ShownForm form, ({int fee, int total}) cost) async {
    await _newestFeeEstimate();
    if (!_paysStill(form) || (!customFee && _estimatedSatPerVByte == null)) {
      return false;
    }
    final key = _currentFeePreviewKey();
    if (key == null) {
      return true;
    }
    if (key != _pricedKey) {
      _feePreviewKey = key;
      _feePreviewKeyAt = DateTime.now();
      await _previewFee(key, errorNow: true);
      if (!_paysStill(form) || _pricedKey != key) {
        return false;
      }
    }
    if (_shownCost != cost) {
      setSendError('The fee changed. Check the new fee and send again.');
      return false;
    }
    return true;
  }

  ({int fee, int total}) get _shownCost => (fee: paidFeeSats, total: totalSats);

  _ShownForm get _shownForm => (
    walletId: activeWalletId,
    destinations: _destinationsWith(),
    coins: _selectedOutputs,
    feePayer: _subtractFeeFromAmount ? _feePayerAddress : null,
  );

  /// False, with an error, when the user closed the page, or when the wallet, a payment, its coins or its fee payer is not the one of [form].
  bool _paysStill(_ShownForm form) {
    if (disposed) {
      _showFailure('Payment Not Sent', 'You closed the payment before its fee was ready.');
      return false;
    }
    if (form.walletId != activeWalletId) {
      setSendError('You selected another wallet. Check the payment and send again.');
      return false;
    }
    final now = _shownForm;
    if (!const MapEquality<String, int>().equals(form.destinations, now.destinations) ||
        form.coins != now.coins ||
        form.feePayer != now.feePayer) {
      setSendError('The payment changed. Check it and send again.');
      return false;
    }
    return true;
  }

  /// Fills in a fee that the wallet calculated. The error of the last send stays.
  void _setFeeFromSats(int feeSats) {
    final error = sendError;
    if (currentUnit == BitcoinUnit.btc) {
      feeController.text = satoshiToBTC(feeSats).toStringAsFixed(8);
    } else {
      feeController.text = feeSats.toString();
    }
    sendError = error;
  }

  /// Prices the fee for a confirmation in [confTarget] blocks. A failed or
  /// missing estimate keeps the target with no rate, so no send goes out until an estimate succeeds.
  Future<void> selectFeeTarget(int confTarget) {
    sendError = null;
    return _followFeeTarget(confTarget);
  }

  Future<void> _followFeeTarget(int confTarget) => _feeTargetEstimate = _estimateFeeTarget(confTarget);

  Future<void> _estimateFeeTarget(int confTarget) async {
    final request = ++_feeTargetRequest;
    _requestedTarget = confTarget;
    final walletId = activeWalletId;
    final estimate = await estimateFeeTarget(confTarget, (target) => feeRateForTarget(target, walletId: walletId));
    if (request != _feeTargetRequest || disposed) {
      return;
    }
    _requestedTarget = null;
    if (estimate case (confTarget: final target?, satPerVByte: final satPerVByte?, error: _)) {
      selectedConfTarget = target;
      feeTargetError = null;
      _setEstimatedFee(satPerVByte);
      notifyListeners();
      return;
    }
    selectedConfTarget = confTarget;
    feeTargetError = estimate.error;
    clearFeeEstimate();
    notifyListeners();
  }

  /// Waits until no fee estimate runs. A new block or another wallet starts one during the wait.
  Future<void> _newestFeeEstimate() async {
    for (Future<void>? waited; waited != _feeTargetEstimate;) {
      waited = _feeTargetEstimate;
      await waited;
    }
  }

  int _feeTargetRequest = 0;
  Future<void>? _feeTargetEstimate;
  int? _requestedTarget;
  String? _tipHash;

  String? _estimatedWalletId;

  /// Estimates the fee target again for another wallet, since each wallet asks its own backend.
  /// An error of the last wallet does not apply to the new one.
  void _onWalletChanged() {
    final walletId = _walletReader.activeWalletId;
    final target = _requestedTarget ?? selectedConfTarget;
    if (walletId != _estimatedWalletId) {
      _estimatedWalletId = walletId;
      sendError = null;
      if (target != null) {
        unawaited(_followFeeTarget(target));
      }
    }
    notifyListeners();
  }

  /// Estimates the fee target again on each new block.
  void _onBlockchainChanged() {
    final tip = blockchainProvider.blocks.firstOrNull?.hash;
    if (tip == null || tip == _tipHash) {
      return;
    }
    final seen = _tipHash != null;
    _tipHash = tip;
    final target = _requestedTarget ?? selectedConfTarget;
    if (target != null && (seen || feeTargetError != null)) {
      unawaited(_followFeeTarget(target));
    }
  }

  /// Stops the fee estimate, so the user types the fee.
  void selectCustomFee() {
    _feeTargetRequest++;
    _feeTargetEstimate = null;
    _requestedTarget = null;
    selectedConfTarget = null;
    feeTargetError = null;
    clearFeeEstimate();
    notifyListeners();
  }

  /// Shows the fee of [satPerVByte]: the priced fee when a preview already
  /// priced this form at that rate, else a size guess until the preview ends.
  void _setEstimatedFee(double satPerVByte) {
    _estimatedSatPerVByte = satPerVByte;
    final key = _currentFeePreviewKey();
    _setFeeFromSats(
      key != null && key == _pricedKey
          ? _priced!.feeSats.toInt()
          : feeSatsForRate(satPerVByte: satPerVByte, txVBytes: _estimatedTxVBytes),
    );
  }

  void clearFeeEstimate() {
    _estimatedSatPerVByte = null;
    _feePreviewKey = null;
  }
}

class UTXOSelector extends StatefulWidget {
  final List<UnspentOutput> allUtxos;
  final List<UnspentOutput> selectedUtxos;
  final ValueChanged<List<UnspentOutput>> onSelectionChanged;
  final BitcoinUnit unit;

  const UTXOSelector({
    super.key,
    required this.allUtxos,
    required this.selectedUtxos,
    required this.onSelectionChanged,
    required this.unit,
  });

  @override
  State<UTXOSelector> createState() => _UTXOSelectorState();
}

class _UTXOSelectorState extends State<UTXOSelector> {
  @override
  void initState() {
    super.initState();
  }

  String formatUnspentOutput(UnspentOutput u, {bool long = true}) {
    final amount = formatBitcoinWithUnit(satoshiToBTC(u.valueSats.toInt()), widget.unit);
    final receivedSuffix = long && u.hasReceivedAt() ? ' received ${formatTime(u.receivedAt.toDateTime())}' : '';
    return '${u.output.substring(0, 6)}..:${u.output.split(':').last} ($amount)$receivedSuffix';
  }

  @override
  Widget build(BuildContext context) {
    final utxoItems = widget.allUtxos
        .map(
          (u) => SailDropdownItem(
            value: u.output,
            label: formatUnspentOutput(u, long: true),
            monospace: true,
          ),
        )
        .toList();

    final selectedValues = widget.selectedUtxos.map((u) => u.output).toList();

    return SailColumn(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailRow(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SailTextField(
                controller: TextEditingController(
                  text: widget.selectedUtxos.map((u) => formatUnspentOutput(u, long: false)).join('\n'),
                ),
                readOnly: true,
                maxLines: null,
                hintText: 'Any UTXO',
                suffixWidget: SailMultiSelectDropdown(
                  items: utxoItems,
                  selectedValues: selectedValues,
                  onSelected: (String output) {
                    setState(() {
                      if (selectedValues.contains(output)) {
                        widget.selectedUtxos.removeWhere((u) => u.output == output);
                      } else {
                        final utxo = widget.allUtxos.firstWhere((u) => u.output == output);
                        widget.selectedUtxos.add(utxo);
                      }
                    });
                    widget.onSelectionChanged(widget.selectedUtxos);
                  },
                  buttonVariant: ButtonVariant.ghost,
                  searchPlaceholder: 'Search UTXOs',
                  selectedCountText: 'Select UTXO(s)',
                  showDropdownArrow: false,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The label that [uri] gives to [address], or '' when it gives none.
String uriLabelFor(BitcoinURI? uri, String address) =>
    uri != null && displayAddress(uri.address) == displayAddress(address) ? uri.label ?? '' : '';

class SaveToAddressBookDialog extends StatefulWidget {
  final String address;

  /// The label the field starts with.
  final String initialLabel;
  final AddressBookProvider addressBookProvider;
  final Logger log;

  /// Closes the Modern panel. Null in the Classic dialog.
  final Future<void> Function()? close;

  const SaveToAddressBookDialog({
    super.key,
    required this.address,
    this.initialLabel = '',
    required this.addressBookProvider,
    required this.log,
    this.close,
  });

  @override
  State<SaveToAddressBookDialog> createState() => _SaveToAddressBookDialogState();
}

class _SaveToAddressBookDialogState extends State<SaveToAddressBookDialog> {
  late final TextEditingController labelController = TextEditingController(text: widget.initialLabel);
  String? _error;

  @override
  void initState() {
    super.initState();
    labelController.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    labelController.removeListener(_onTextChanged);
    labelController.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    setState(() => _error = null);
  }

  Future<void> _save() async {
    if (labelController.text.isEmpty) {
      return;
    }
    setState(() => _error = null);
    try {
      await widget.addressBookProvider.createEntry(
        labelController.text,
        widget.address,
        Direction.DIRECTION_SEND,
      );
      if (mounted) {
        showSailToast(context, 'Address saved to address book');
        if (widget.close case final close?) {
          await close();
        } else {
          Navigator.pop(context);
        }
      }
    } catch (e) {
      widget.log.e('Error saving to address book: $e');
      if (mounted) {
        setState(() => _error = 'Failed to save address: ${errorReason(e)}');
      }
    }
  }

  Widget _panel(BuildContext context, Future<void> Function() close) => ModernPanel(
    key: const ValueKey('save_address_panel'),
    title: 'Save to Address Book',
    close: close,
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error case final error?) ModernFormError(error),
        ModernButton('Save', onPressed: labelController.text.isEmpty ? null : _save),
      ],
    ),
    children: [
      ModernCopyRow('Address', displayAddress(widget.address), maxLines: 4),
      const SizedBox(height: 8),
      ModernField(
        key: const ValueKey('save_address_label'),
        controller: labelController,
        label: 'Label',
        hint: 'Enter a label for this address',
        autofocus: true,
        onSubmitted: (_) => _save(),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (widget.close case final close?) {
      return _panel(context, close);
    }
    return SignDialog(
      title: 'Save to Address Book',
      maxWidth: 440,
      button: SailButton(
        label: 'Save',
        onPressed: _save,
        disabled: labelController.text.isEmpty,
      ),
      child: SailColumn(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SailStyleValues.padding16,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailTextField(
            label: 'Address',
            controller: TextEditingController(text: widget.address),
            hintText: widget.address,
            readOnly: true,
            size: TextFieldSize.small,
            suffixWidget: CopyButton(
              text: widget.address,
            ),
          ),
          SailTextField(
            label: 'Label',
            controller: labelController,
            hintText: 'Enter a label for this address',
            size: TextFieldSize.small,
          ),
          if (_error != null) SailInlineError(_error!),
        ],
      ),
    );
  }
}
