import 'package:bitassets/pages/tabs/reserve_register_page.dart';
import 'package:bitassets/providers/asset_analytics_provider.dart';
import 'package:bitassets/providers/bitassets_provider.dart';
import 'package:bitassets/providers/favorites_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// One BitAsset in a list. A tap opens its panel.
class AssetRow extends StatelessWidget {
  final BitAssetEntry entry;

  /// The amount of the wallet. Null leaves it out.
  final int? amount;
  final SendBitAssetViewModel send;

  const AssetRow({super.key, required this.entry, this.amount, required this.send});

  @override
  Widget build(BuildContext context) {
    final favorite = GetIt.I.get<FavoritesProvider>().isFavorite(entry.hash);
    return ModernRow(
      icon: favorite ? SailSVGAsset.star : SailSVGAsset.gem,
      title: entry.plaintextName ?? '<unknown>',
      subtitle: favorite ? 'Favorite · ${shortId(entry.hash)}' : shortId(entry.hash),
      trailing: switch (amount) {
        final amount? => ModernAmount(formatWithThousandSpacers(amount), '', chevron: true),
        null => null,
      },
      onTap: () => ModernColumns.show(
        context,
        ofWallet: true,
        id: 'asset_${entry.hash}',
        phonePage: true,
        (context, close) => AssetPanel(entry: entry, send: send, close: close),
      ),
    );
  }
}

/// The label and the value of each field that [entry] has.
List<(String, String)> assetFields(BitAssetEntry entry) => [
  ('Hash', entry.hash),
  ('Sequence ID', '${entry.sequenceID}'),
  if (entry.details.commitment case final value?) ('Commitment', value),
  if (entry.details.socketAddrV4 case final value?) ('IPv4 Address', value),
  if (entry.details.socketAddrV6 case final value?) ('IPv6 Address', value),
  if (entry.details.encryptionPubkey case final value?) ('Encryption Pubkey', value),
  if (entry.details.signingPubkey case final value?) ('Signing Pubkey', value),
];

/// One BitAsset: what the wallet holds, its actions and its fields.
class AssetPanel extends StatelessWidget {
  final BitAssetEntry entry;
  final SendBitAssetViewModel send;
  final Future<void> Function() close;

  const AssetPanel({super.key, required this.entry, required this.send, required this.close});

  @override
  Widget build(BuildContext context) => ModernPanelStack(home: _home);

  Widget _home(BuildContext context) {
    final provider = GetIt.I.get<BitAssetsProvider>();
    final favorites = GetIt.I.get<FavoritesProvider>();
    final analytics = GetIt.I.get<AssetAnalyticsProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([provider, favorites, analytics]),
      builder: (context, _) {
        final amount = provider.ownedAmounts[entry.hash] ?? 0;
        final favorite = favorites.isFavorite(entry.hash);
        final share = analytics.holdings
            .where((holding) => holding.assetId == entry.hash)
            .firstOrNull
            ?.percentageOfPortfolio;
        final fields = assetFields(entry);
        return ModernPanel(
          title: entry.plaintextName ?? 'BitAsset Details',
          close: close,
          children: [
            ModernBigValue(formatWithThousandSpacers(amount), detail: 'In your wallet'),
            ModernActionRow(
              onCard: true,
              children: [
                ModernAction(
                  icon: SailSVGAsset.arrowUp,
                  label: 'Send',
                  onTap: amount == 0
                      ? null
                      : () async {
                          send.start(entry.hash);
                          ModernPanelStack.of(context).push((_) => SendAssetPanel(model: send, close: close));
                        },
                ),
                ModernAction(
                  icon: SailSVGAsset.arrowDown,
                  label: 'Receive',
                  onTap: () async => ModernPanelStack.of(context).push((_) => ReceiveAssetPanel(close: close)),
                ),
                ModernAction(
                  icon: SailSVGAsset.star,
                  label: favorite ? 'Remove Favorite' : 'Favorite',
                  onTap: () => tryOrToast(
                    context,
                    'Could not save the favorite',
                    () => favorites.toggleFavorite(entry.hash),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (share != null) ModernValueRow('Estimated Allocation', '${share.toStringAsFixed(1)}%'),
            for (final (label, value) in fields)
              ModernValueRow(label, value, onTap: () => copyValue(context, label, value)),
            if (fields.length == 2) const ModernNote('No additional metadata configured'),
          ],
        );
      },
    );
  }
}

/// The form that sends a BitAsset to an address.
class SendAssetPanel extends StatelessWidget {
  final SendBitAssetViewModel model;
  final Future<void> Function() close;

  const SendAssetPanel({super.key, required this.model, required this.close});

  @override
  Widget build(BuildContext context) {
    final provider = GetIt.I.get<BitAssetsProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([model, provider]),
      builder: (context, _) {
        final held = provider.ownedAmounts.entries.where((held) => held.value > 0);
        String nameOf(String hash) =>
            provider.entries.where((entry) => entry.hash == hash).firstOrNull?.plaintextName ?? shortId(hash);
        return ModernPanel(
          title: 'Send BitAsset',
          close: close,
          busy: model.sending,
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (model.sendError case final error?) ModernFormError(error),
              ModernButton('Send', loading: model.sending, onPressed: held.isEmpty ? null : model.send),
            ],
          ),
          children: [
            ModernFields(
              children: [
                ModernSelect<String>(
                  label: 'BitAsset',
                  options: {for (final MapEntry(:key) in held) key: nameOf(key)},
                  selected: model.assetId,
                  detail: held.isEmpty
                      ? 'Your wallet holds no BitAssets.'
                      : switch (provider.ownedAmounts[model.assetId]) {
                          final amount? => '${formatWithThousandSpacers(amount)} in your wallet',
                          null => null,
                        },
                  onChanged: model.select,
                ),
                ModernField(
                  controller: model.destination,
                  label: 'Destination Address',
                  hint: 'Enter recipient address',
                  trailing: ModernFieldButton(
                    icon: SailSVGAsset.clipboardPaste,
                    tooltip: 'Paste',
                    onTap: () => pasteInto(model.destination),
                  ),
                ),
                ModernField(
                  controller: model.amount,
                  label: 'Amount',
                  hint: '0',
                  keyboardType: TextInputType.number,
                ),
              ],
            ),
            const SizedBox(height: 4),
            ModernSumRow('Network Fee', formatSatoshis(SendBitAssetViewModel.feeSats)),
          ],
        );
      },
    );
  }
}

/// An address of the wallet that takes BitAssets.
class ReceiveAssetPanel extends StatefulWidget {
  final Future<void> Function() close;

  const ReceiveAssetPanel({super.key, required this.close});

  @override
  State<ReceiveAssetPanel> createState() => _ReceiveAssetPanelState();
}

class _ReceiveAssetPanelState extends State<ReceiveAssetPanel> {
  late final Future<String> _address = GetIt.I.get<BitAssetsRPC>().getSideAddress();

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _address,
    builder: (context, snapshot) {
      final address = snapshot.data;
      return ModernPanel(
        title: 'Receive BitAssets',
        close: widget.close,
        footer: ModernButton(
          'Copy',
          onPressed: address == null ? null : () => copyValue(context, 'Address', address),
        ),
        children: [
          ModernQr(data: address, address: address ?? '', error: snapshot.error?.toString()),
          const ModernNote(
            'This is your sidechain address. Send BitAsset tokens to this address to receive them.',
          ),
        ],
      );
    },
  );
}
