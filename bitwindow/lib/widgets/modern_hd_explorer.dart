import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/wallet_hd.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

const _dots = '••••••';

/// The HD Wallet Explorer: the addresses of a seed, with the seed and its keys at the right.
class ModernHDExplorer extends StatelessWidget {
  const ModernHDExplorer({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<HDWalletViewModel>.reactive(
    viewModelBuilder: HDWalletViewModel.new,
    builder: (context, model, _) => LayoutBuilder(
      builder: (context, constraints) {
        final phone = SailStyleValues.phoneLayout(context);
        final wide = !phone && constraints.maxWidth >= ModernColumns.twoColumnWidth;
        final seed = _SeedPanel(model: model);
        final entries = model.derivedEntries;
        return ListenableBuilder(
          listenable: GetIt.I.get<FormatterProvider>(),
          builder: (context, _) => ModernToolPage(
            title: 'HD Wallet Explorer',
            actions: (context) => [
              ModernRoundButton(
                key: const ValueKey('hd_private_keys'),
                icon: model.hidePrivateKeys ? SailSVGAsset.eye : SailSVGAsset.eyeOff,
                tooltip: model.hidePrivateKeys ? 'Show Private Keys' : 'Hide Private Keys',
                onTap: () async => model.togglePrivateKeyVisibility(),
              ),
            ],
            side: wide ? seed : null,
            children: (context) => [
              if (!wide) seed,
              ModernListSliver(
                title: 'Derived Addresses',
                trailing: phone ? null : _Pages(model: model),
                top: phone ? _Pages(model: model) : null,
                emptyText: 'Enter a mnemonic and derivation path to derive addresses',
                itemCount: entries.length,
                itemBuilder: (context, i) => _AddressRow(model: model, entry: entries[i]),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Prev, the page with its count of addresses, and Next.
class _Pages extends StatelessWidget {
  final HDWalletViewModel model;

  const _Pages({required this.model});

  @override
  Widget build(BuildContext context) {
    final count = model.derivedEntries.length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        ModernLink('Prev', onTap: model.canGoPrevious ? () => model.changePage(false) : null),
        ModernText(
          'Page ${model.currentPage + 1} · $count address${count == 1 ? '' : 'es'}',
          size: 14,
          color: SailTheme.of(context).colors.textSecondary,
        ),
        ModernLink('Next', onTap: model.canGoNext ? () => model.changePage(true) : null),
      ],
    );
  }
}

class _AddressRow extends StatelessWidget {
  final HDWalletViewModel model;
  final HDWalletEntry entry;

  const _AddressRow({required this.model, required this.entry});

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('hd_${entry.path}'),
    icon: SailSVGAsset.wallet,
    title: entry.path,
    subtitle: [
      shortId(displayAddress(entry.address), keep: 6),
      if (!model.hidePrivateKeys) entry.privateKey,
    ].join(' · '),
    trailing: model.walletTracksKeys
        ? ModernAmount(_balance(entry), entry.used == null ? '' : (entry.used! ? 'Used' : 'Not used'), chevron: true)
        : null,
    onTap: () => ModernColumns.show(
      context,
      id: entry.path,
      phonePage: true,
      (context, close) => _AddressPanel(model: model, path: entry.path, close: close),
    ),
  );
}

String _balance(HDWalletEntry entry) => switch (entry.balanceSats) {
  final sats? => GetIt.I.get<FormatterProvider>().formatSats(sats),
  null => '—',
};

/// The keys and the use of one derived address.
class _AddressPanel extends StatelessWidget {
  final HDWalletViewModel model;
  final String path;
  final Future<void> Function() close;

  const _AddressPanel({required this.model, required this.path, required this.close});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final entry = model.derivedEntries.firstWhereOrNull((entry) => entry.path == path);
      if (entry == null) {
        return ModernPanel(title: path, close: close, children: const [ModernEmpty('Not on this page')]);
      }
      final address = displayAddress(entry.address);
      return ModernPanel(
        key: const ValueKey('hd_address_panel'),
        title: path,
        close: close,
        menuItems: () => [
          SailMenuItem(
            onSelected: () => model.copyToClipboard(context, path, 'Path'),
            child: SailText.primary12('Copy Path'),
          ),
        ],
        children: [
          ModernValueRow('Address', address, onTap: () => model.copyToClipboard(context, address, 'Address')),
          if (model.walletTracksKeys) ...[
            ModernValueRow('Used', switch (entry.used) {
              true => 'Yes',
              false => 'No',
              null => '—',
            }),
            ModernValueRow('Balance', _balance(entry)),
          ],
          ModernValueRow(
            'Public Key',
            entry.publicKey,
            onTap: () => model.copyToClipboard(context, entry.publicKey, 'Public Key'),
          ),
          ModernValueRow(
            'Private Key (WIF)',
            model.hidePrivateKeys ? _dots : entry.privateKey,
            onTap: model.hidePrivateKeys
                ? null
                : () => model.copyToClipboard(context, entry.privateKey, 'Private Key (WIF)', secret: true),
          ),
          const ModernGroupTitle('Other Actions'),
          ModernRow(
            key: const ValueKey('hd_panel_private_keys'),
            icon: model.hidePrivateKeys ? SailSVGAsset.eye : SailSVGAsset.eyeOff,
            title: model.hidePrivateKeys ? 'Show Private Keys' : 'Hide Private Keys',
            onTap: () async => model.togglePrivateKeyVisibility(),
          ),
        ],
      );
    },
  );
}

/// The seed, the path, and the keys that they give.
class _SeedPanel extends StatelessWidget {
  final HDWalletViewModel model;

  const _SeedPanel({required this.model});

  @override
  Widget build(BuildContext context) {
    return ModernPanel(
      key: const ValueKey('hd_seed_panel'),
      title: 'Seed',
      close: null,
      menuItems: model.mnemonicController.text.isEmpty
          ? null
          : () => [
              SailMenuItem(onSelected: () => model.copyMnemonic(context), child: SailText.primary12('Copy')),
              SailMenuItem(onSelected: model.clearAll, child: SailText.primary12('Clear')),
            ],
      footer: ModernButton('Derive Addresses', onPressed: model.canDeriveAddresses ? model.deriveAddresses : null),
      children: [
        ModernFields(
          children: [
            ModernField(
              key: const ValueKey('hd_mnemonic'),
              label: 'Mnemonic Seed',
              controller: model.mnemonicController,
              hint: 'Enter mnemonic seed phrase',
              obscure: model.hideSecrets,
              trailing: ModernFieldButton(
                key: const ValueKey('hd_secrets'),
                icon: model.hideSecrets ? SailSVGAsset.eye : SailSVGAsset.eyeOff,
                tooltip: model.hideSecrets ? 'Show' : 'Hide',
                onTap: () async => model.toggleSecretVisibility(),
              ),
            ),
            ModernField(
              key: const ValueKey('hd_path'),
              label: 'Derivation Path',
              controller: model.derivationPathController,
              hint: model.defaultDerivationPath,
            ),
          ],
        ),
        if (model.errorMessage case final error?) ModernCardError(error),
        const SizedBox(height: 8),
        for (final (label, value, secret) in model.keyRows)
          ModernValueRow(
            label,
            value.isEmpty
                ? '—'
                : secret
                ? (model.hideSecrets ? _dots : value)
                : middleEllipsis(value, keep: 7),
            onTap: value.isEmpty ? null : () => model.copyToClipboard(context, value, label, secret: secret),
          ),
        const ModernGroupTitle('Other Actions'),
        ModernRow(icon: SailSVGAsset.wallet, title: 'Use Wallet', onTap: model.useWalletMnemonic),
        ModernRow(icon: SailSVGAsset.refreshCw, title: 'Random', onTap: model.generateRandomMnemonic),
      ],
    );
  }
}
