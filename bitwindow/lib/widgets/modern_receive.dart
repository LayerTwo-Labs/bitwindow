import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/pages/wallet/wallet_receive.dart';
import 'package:bitwindow/widgets/no_wallet_card.dart';
import 'package:bitwindow/widgets/regtest_wallet_warning.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

/// The name of an address type and its encoding.
({String name, String detail}) _typeText(wmpb.AddressType type, String address) => switch (type) {
  // The wallet names no type for a script address.
  wmpb.AddressType.ADDRESS_TYPE_UNSPECIFIED when address.startsWith(RegExp('[23]')) => (
    name: 'Pay to Script Hash',
    detail: '${address[0]}…',
  ),
  wmpb.AddressType.ADDRESS_TYPE_UNSPECIFIED when address.startsWith(RegExp('(bc|tb|bcrt)1p')) => (
    name: 'Taproot',
    detail: 'bech32m',
  ),
  wmpb.AddressType.ADDRESS_TYPE_TAPROOT => (name: 'Taproot', detail: 'bech32m'),
  wmpb.AddressType.ADDRESS_TYPE_LEGACY => (name: 'Legacy', detail: '1…'),
  _ => (name: 'Native SegWit', detail: 'bech32'),
};

/// The Receive panel of L1.
class ReceivePanel extends StatelessWidget {
  final Future<void> Function() close;

  const ReceivePanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => WalletPanelGate(
    title: 'Receive',
    close: close,
    builder: (context) => ViewModelBuilder<ReceivePageViewModel>.reactive(
      viewModelBuilder: ReceivePageViewModel.new,
      onViewModelReady: (model) => model.init(),
      builder: (context, model, _) => ModernPanelStack(
        home: (context) => _ReceiveHome(model: model, close: close),
      ),
    ),
  );
}

class _ReceiveHome extends StatelessWidget {
  final ReceivePageViewModel model;
  final Future<void> Function() close;

  const _ReceiveHome({required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final stack = ModernPanelStack.of(context);
    final empty = model.address.isEmpty;
    final request = model.paymentRequest;
    return ModernPanel(
      key: const ValueKey('receive_panel'),
      title: 'Receive',
      close: close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (!empty && model.addressError != null) ModernFormError(model.addressError!),
          if (model.labelError case final error?) ModernFormError(error),
          if (empty)
            ModernButton('Generate New Address', onPressed: model.generateNewAddress)
          else ...[
            ModernButton(
              'Copy',
              onPressed: () async {
                await copyValue(context, request == model.shownAddress ? 'Address' : 'Payment request', request);
                await model.saveRequestLabel();
              },
            ),
            ModernButton('New Address', secondary: true, onPressed: model.newAddress),
          ],
        ],
      ),
      children: [
        const RegtestWalletWarning(),
        ModernQr(data: empty ? null : request, address: model.shownAddress, error: model.addressError),
        ModernRow(
          key: const ValueKey('receive_type'),
          icon: SailSVGAsset.settings,
          title: 'Address Type',
          subtitle: _typeText(model.addressType, model.shownAddress).name,
          onTap: () async => stack.push((context) => _TypePanel(model: model, close: close)),
        ),
        ModernRow(
          key: const ValueKey('receive_request'),
          icon: SailSVGAsset.iconPen,
          title: 'Payment Request',
          subtitle: 'Amount, label and message',
          onTap: empty ? null : () async => stack.push((context) => _RequestPanel(model: model, close: close)),
        ),
        if (!model.hideBip47)
          ModernRow(
            key: const ValueKey('receive_bip47'),
            icon: SailSVGAsset.iconDeposit,
            title: 'Your BIP47 Payment Code',
            onTap: () async => stack.push((context) => _PaymentCodePanel(model: model, close: close)),
          ),
        ModernRow(
          key: const ValueKey('receive_addresses'),
          icon: SailSVGAsset.menu,
          title: 'Addresses',
          onTap: () async {
            await close();
            openWalletSubtab(WalletPage.addressesSubtabLabel);
          },
        ),
      ],
    );
  }
}

class _TypePanel extends StatelessWidget {
  final ReceivePageViewModel model;
  final Future<void> Function() close;

  const _TypePanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final path = model.addressDerivationPath;
    // A failed wallet read leaves the last list, which can miss a payment.
    final entry = model.listError != null
        ? null
        : model.receiveAddresses.firstWhereOrNull((address) => address.address == model.address);
    return ModernPanel(
      title: 'Address Type',
      close: close,
      footer: ModernButton('Done', onPressed: ModernPanelStack.of(context).pop),
      children: [
        for (final type in model.addressTypes)
          ModernChoiceRow(
            key: ValueKey('type_${type.name}'),
            icon: SailSVGAsset.arrowDown,
            title: _typeText(type, model.shownAddress).name,
            subtitle: _typeText(type, model.shownAddress).detail,
            selected: type == model.addressType,
            onTap: () => model.setAddressType(type),
          ),
        const SizedBox(height: 8),
        if (path.isNotEmpty) ModernValueRow('Path', path, onTap: () => copyValue(context, 'Path', path)),
        if (entry != null && entry.lastUsedAt.seconds == 0) const ModernValueRow('Last Used', 'Never used'),
        if (model.addressError case final error?) ModernCardError(error),
      ],
    );
  }
}

class _RequestPanel extends StatelessWidget {
  final ReceivePageViewModel model;
  final Future<void> Function() close;

  const _RequestPanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final request = model.paymentRequest;
    final btc = model.unit == BitcoinUnit.btc;
    return ModernPanel(
      title: 'Payment Request',
      close: close,
      footer: ModernButton(
        'Copy',
        onPressed: request == model.shownAddress
            ? null
            : () async {
                await copyValue(context, 'Payment request', request);
                await model.saveRequestLabel();
              },
      ),
      children: [
        const RegtestWalletWarning(),
        ModernFieldRow(
          key: const ValueKey('request_amount'),
          icon: SailSVGAsset.coins,
          label: 'Amount, ${model.unit.symbol}',
          hint: 'Optional',
          controller: model.amountController,
          keyboardType: TextInputType.numberWithOptions(decimal: btc),
          inputFormatters: [AmountInputFormatter(model.unit)],
          error: model.amountError,
        ),
        ModernFieldRow(
          key: const ValueKey('request_label'),
          icon: SailSVGAsset.iconPen,
          label: 'Label',
          hint: 'Optional',
          controller: model.labelController,
          focusNode: model.labelFocus,
          onSubmitted: (_) => model.saveRequestLabel(),
          error: model.labelError,
        ),
        ModernFieldRow(
          key: const ValueKey('request_message'),
          icon: SailSVGAsset.messageCircle,
          label: 'Message',
          hint: 'Optional',
          controller: model.messageController,
          error: model.requestError,
        ),
        if (request != model.shownAddress) ...[
          ModernQr(data: request, address: model.shownAddress),
          SelectionArea(
            child: ModernText(
              request,
              size: 14,
              maxLines: 12,
              align: TextAlign.center,
              color: SailTheme.of(context).colors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}

class _PaymentCodePanel extends StatelessWidget {
  final ReceivePageViewModel model;
  final Future<void> Function() close;

  const _PaymentCodePanel({required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final code = model.bip47PaymentCode;
    return ModernPanel(
      title: 'BIP47 Payment Code',
      close: close,
      footer: ModernButton(
        'Copy',
        onPressed: code.isEmpty ? null : () => copyValue(context, 'BIP47 payment code', code),
      ),
      children: [
        const RegtestWalletWarning(),
        if (code.isEmpty)
          const ModernEmpty('This wallet has no payment code')
        else
          ModernQr(data: code, address: code, label: 'Payment Code'),
      ],
    );
  }
}
