import 'package:bitwindow/pages/wallet/wallet_receive.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// The sort columns of [sortReceiveAddresses], with the label of each.
const _sortLabels = {
  'last_used_at': 'Last Used',
  'address': 'Address',
  'path': 'Path',
  'type': 'Type',
  'chain': 'Change',
  'label': 'Label',
  'current_balance_sat': 'Balance',
};

String _usedText(ReceiveAddress address, String Function(DateTime time) format) =>
    address.lastUsedAt.seconds == 0 ? 'Never used' : format(address.lastUsedAt.toDateTime().toLocal());

String _labelText(ReceiveAddress address) => address.label.isNotEmpty
    ? address.label
    : address.isChange
    ? 'Change'
    : 'No label';

/// The Addresses page of the L1 wallet.
class AddressesView extends StatefulWidget {
  const AddressesView({super.key});

  @override
  State<AddressesView> createState() => _AddressesViewState();
}

class _AddressesViewState extends State<AddressesView> {
  final TextEditingController _query = TextEditingController();
  ReceiveAddressKind _kind = ReceiveAddressKind.all;
  String _sort = 'last_used_at';
  bool _ascending = false;

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _sortBy(String column) => setState(() {
    _ascending = column != _sort || !_ascending;
    _sort = column;
  });

  List<SailMenuEntity> _menu(BuildContext context) => [
    for (final kind in ReceiveAddressKind.values)
      SailMenuItem(
        onSelected: () => setState(() => _kind = kind),
        child: SailText.primary12(kind.label, bold: kind == _kind),
      ),
    const SailMenuItemDivider(),
    ...sortMenuItems(_sortLabels, selected: _sort, ascending: _ascending, onSelected: _sortBy),
  ];

  Future<void> _open(BuildContext context, ReceivePageViewModel model, ReceiveAddress address) => ModernColumns.show(
    context,
    id: address.address,
    ofWallet: true,
    (context, close) => AddressPanel(model: model, address: address.address, close: close),
  );

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ReceivePageViewModel>.reactive(
    viewModelBuilder: ReceivePageViewModel.new,
    onViewModelReady: (model) => model.init(),
    builder: (context, model, _) => ModernColumns(
      child: ListenableBuilder(
        listenable: GetIt.I.get<FormatterProvider>(),
        builder: (context, _) {
          final all = model.receiveAddresses;
          final shown = sortReceiveAddresses(
            all,
            query: _query.text,
            kind: _kind,
            column: _sort,
            ascending: _ascending,
            unusedLast: true,
          );
          return ModernListCard(
            title: 'Addresses',
            query: _query,
            searchHint: 'Search address or label',
            menuItems: _menu,
            pills: [
              if (_kind != ReceiveAddressKind.all)
                ModernFilterPill(_kind.label, onClear: () => setState(() => _kind = ReceiveAddressKind.all)),
            ],
            loading: all.isEmpty && model.listError == null,
            loadingText: 'Waiting for enforcer to start and wallet to sync..',
            error: model.listError,
            emptyText: all.isEmpty ? 'No receive addresses yet' : 'No addresses match',
            itemCount: shown.length,
            itemBuilder: (context, i) {
              final address = shown[i];
              return ModernRow(
                key: ValueKey('address_${address.address}'),
                icon: address.isChange ? SailSVGAsset.arrowRightLeft : SailSVGAsset.arrowDown,
                title: _labelText(address),
                subtitle:
                    '${shortId(displayAddress(address.address), keep: SailStyleValues.phoneLayout(context) ? 5 : 10)} · ${_usedText(address, formatDay)}',
                trailing: ModernAmount(
                  walletAmountText(address.currentBalanceSat.toInt()),
                  walletUnitText(),
                  chevron: true,
                ),
                onTap: () => _open(context, model, address),
              );
            },
          );
        },
      ),
    ),
  );
}

/// One address of the wallet, with its label.
class AddressPanel extends StatelessWidget {
  final ReceivePageViewModel model;
  final String address;
  final Future<void> Function() close;

  const AddressPanel({super.key, required this.model, required this.address, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final address = model.receiveAddresses.where((address) => address.address == this.address).firstOrNull;
      if (address == null) {
        return ModernPanel(title: 'Address', close: close, children: const [ModernEmpty('Not in this wallet')]);
      }
      final shown = displayAddress(address.address);
      final type = receiveAddressType(address.address);
      return ModernPanel(
        key: const ValueKey('address_panel'),
        title: address.isChange ? 'Change Address' : 'Receive Address',
        close: close,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            ModernButton('Copy', onPressed: () => copyValue(context, 'Address', shown)),
            ModernButton(
              'View on mempool.space',
              secondary: true,
              onPressed: () => openUrl(
                Uri.parse(mempoolAddressUrl(address.address, GetIt.I.get<BitcoinConfProvider>().network)),
              ),
            ),
          ],
        ),
        children: [
          const SizedBox(height: 8),
          SelectionArea(child: ModernAddress(shown, size: 18)),
          const SizedBox(height: 12),
          ModernSavedRow(
            key: const ValueKey('address_label'),
            label: 'Label',
            hint: 'No label',
            value: address.label,
            onSave: (label) => model.storeLabel(address.address, label),
          ),
          ModernValueRow('Balance', GetIt.I.get<FormatterProvider>().formatSats(address.currentBalanceSat.toInt())),
          ModernValueRow('Last Used', _usedText(address, formatTime)),
          if (type.isNotEmpty) ModernValueRow('Type', type),
          if (address.derivationPath.isNotEmpty)
            ModernValueRow(
              'Path',
              address.derivationPath,
              onTap: () => copyValue(context, 'Path', address.derivationPath),
            ),
        ],
      );
    },
  );
}
