import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/cusf2/covenant_tab.dart';
import 'package:bitwindow/pages/cusf2/quantum_tab.dart';
import 'package:bitwindow/pages/cusf2/vault_tab.dart';
import 'package:bitwindow/providers/bip360p_provider.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The BIP360+ enforcer page: quantum-resistant outputs, the vault, and the
/// covenant opcodes.
@RoutePage()
class Cusf2Page extends StatelessWidget {
  const Cusf2Page({super.key});

  Bip360pProvider get _provider => GetIt.I.get<Bip360pProvider>();
  Bip360pEnforcerRPC get _rpc => GetIt.I.get<Bip360pEnforcerRPC>();
  BinaryProvider get _binaryProvider => GetIt.I.get<BinaryProvider>();
  BitcoinConfProvider get _confProvider => GetIt.I.get<BitcoinConfProvider>();
  DownloadProvider? get _downloadProvider =>
      GetIt.I.isRegistered<DownloadProvider>() ? GetIt.I.get<DownloadProvider>() : null;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_provider, _rpc, _binaryProvider, _confProvider, ?_downloadProvider]),
      builder: (context, _) {
        final network = _confProvider.network;
        final activated =
            network == BitcoinNetwork.BITCOIN_NETWORK_SIGNET || network == BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
        return SailColumn(
          spacing: SailStyleValues.padding08,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!activated) _NetworkNote(network: network),
            if (_provider.recovering) _RecoveryNote(found: _provider.recoveredOutputs),
            _EnforcerGate(
              rpc: _rpc,
              provider: _provider,
              binaryProvider: _binaryProvider,
              downloadProvider: _downloadProvider,
            ),
            Expanded(
              child: InlineTabBar(
                tabs: const [
                  SingleTabItem(label: 'Quantum', child: QuantumTab()),
                  SingleTabItem(label: 'Vault', child: VaultTab()),
                  SingleTabItem(
                    label: 'Op CTV',
                    child: CovenantTab(opcode: CovenantOpcode.ctv),
                  ),
                  SingleTabItem(
                    label: 'Op CAT',
                    child: CovenantTab(opcode: CovenantOpcode.cat),
                  ),
                ],
                initialIndex: 0,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NetworkNote extends StatelessWidget {
  final BitcoinNetwork network;

  const _NetworkNote({required this.network});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailCard(
      padding: true,
      bottomPadding: true,
      child: SailRow(
        spacing: SailStyleValues.padding08,
        children: [
          SailSVG.fromAsset(SailSVGAsset.iconWarning, color: theme.colors.orange, height: 16),
          Expanded(
            child: SailText.primary13(
              "Note: This CUSF hasn't activated on ${network.toDisplayName()} yet -- only L2L-Signet.",
              overflow: TextOverflow.visible,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown while the enforcer scans the derived keys for coins.
class _RecoveryNote extends StatelessWidget {
  final int found;

  const _RecoveryNote({required this.found});

  @override
  Widget build(BuildContext context) {
    return SailCard(
      padding: true,
      bottomPadding: true,
      child: SailRow(
        spacing: SailStyleValues.padding08,
        children: [
          const SizedBox(width: 16, height: 16, child: LoadingIndicator()),
          Expanded(
            child: SailText.primary13(
              'Recovering quantum addresses… found $found',
              overflow: TextOverflow.visible,
            ),
          ),
        ],
      ),
    );
  }
}

/// One row with the enforcer's state. drivechaind runs it with the L1 stack
/// when the setting is on.
class _EnforcerGate extends StatelessWidget {
  final Bip360pEnforcerRPC rpc;
  final Bip360pProvider provider;
  final BinaryProvider binaryProvider;
  final DownloadProvider? downloadProvider;

  const _EnforcerGate({
    required this.rpc,
    required this.provider,
    required this.binaryProvider,
    required this.downloadProvider,
  });

  Binary get binary => rpc.binary;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final progress = downloadProvider?.statusFor(binary.type);
    final running = rpc.connected;
    final initializing = binaryProvider.isInitializing(binary);
    final stopping = binaryProvider.isStopping(binary);
    final error = rpc.connectionError ?? rpc.startupError;

    final String status;
    final Color statusColor;
    if (!provider.available) {
      status = 'Needs a local node';
      statusColor = theme.colors.textSecondary;
    } else if (!provider.enabled) {
      status = 'Off';
      statusColor = theme.colors.textSecondary;
    } else if (progress != null) {
      status = progress.mbTotal > 0
          ? 'Downloading ${formatDataSizeFromMB(progress.mbDownloaded.toDouble())} of ${formatDataSizeFromMB(progress.mbTotal.toDouble())}'
          : 'Downloading ${formatDataSizeFromMB(progress.mbDownloaded.toDouble())}';
      statusColor = theme.colors.orange;
    } else if (running && provider.headerSync) {
      status = 'Syncing headers';
      statusColor = theme.colors.orange;
    } else if (running && !provider.synced) {
      status = 'Syncing';
      statusColor = theme.colors.orange;
    } else if (running) {
      status = 'Running';
      statusColor = theme.colors.success;
    } else if (stopping) {
      status = 'Stopping';
      statusColor = theme.colors.orange;
    } else if (initializing) {
      status = 'Launching';
      statusColor = theme.colors.orange;
    } else {
      status = 'Starting with the Bitcoin node';
      statusColor = theme.colors.orange;
    }

    return SailCard(
      title: binary.name,
      subtitle: provider.enabled ? null : 'Turn it on under Settings → Network to use this page.',
      error: error,
      widgetHeaderEnd: SailRow(
        spacing: SailStyleValues.padding12,
        children: [
          SailText.secondary13(status, color: statusColor),
          if (provider.available)
            SailToggle(
              value: provider.enabled,
              onChanged: (v) => provider.settingBusy ? null : provider.setEnabled(v),
            ),
        ],
      ),
      child: _body(running),
    );
  }

  /// Progress against bitcoind's height while the enforcer catches up.
  Widget _body(bool running) {
    if (!running) {
      return SailText.secondary13(binary.description);
    }
    final syncInfo = provider.syncInfo;
    if (provider.headerSync) {
      return SailText.secondary13('Syncing block headers from bitcoind before validating blocks.');
    }
    if (syncInfo == null || syncInfo.isSynced) {
      return const SizedBox.shrink();
    }
    return ChainLoader(name: binary.name, syncInfo: syncInfo, expanded: false);
  }
}
