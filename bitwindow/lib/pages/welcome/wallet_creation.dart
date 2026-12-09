import 'package:bitwindow/pages/welcome/multisig_config_step.dart';
import 'package:bitwindow/pages/welcome/wallet_backup_page.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

/// A wallet that setup created. [multisig] holds the watch-only export of a multisig wallet.
typedef CreatedWallet = ({String name, wmpb.CreateMultisigWalletResponse? multisig});

/// Creates the wallet [result] describes.
Future<CreatedWallet> createWalletFromSetup(WalletSetupResult result) async {
  if (result.multisig case final spec?) {
    return createMultisigWallet(
      m: spec.m,
      n: spec.n,
      scriptType: spec.scriptType,
      cosigners: spec.cosigners,
      provider: spec.provider,
    );
  }

  final writer = GetIt.I.get<WalletWriterProvider>();
  final name = _nextName();
  final gradient = WalletGradient.fromWalletId(name);
  final single = result.single!;
  final mnemonic = single.mnemonic ?? '';
  if (mnemonic.isEmpty && single.provider == 'core' && (single.hardwareDeviceType ?? '').isEmpty) {
    await writer.createWatchOnlyWallet(
      name: name,
      gradient: gradient,
      xpubOrDescriptor: single.xpubOrDescriptor!,
    );
  } else if (mnemonic.isEmpty) {
    await writer.createElectrumWallet(
      name: name,
      gradient: gradient,
      xpubOrDescriptor: single.xpubOrDescriptor,
      scriptType: single.scriptType,
      hardwareDeviceType: single.hardwareDeviceType,
      hardwareFingerprint: single.hardwareFingerprint,
    );
  } else if (single.provider == 'core') {
    await writer.createBitcoinCoreWallet(
      name: name,
      gradient: gradient,
      customMnemonic: mnemonic,
      passphrase: single.passphrase ?? '',
      scriptType: single.scriptType,
      derivationPath: (single.derivationPath ?? '').isEmpty ? null : single.derivationPath,
    );
  } else {
    await writer.createElectrumWallet(
      name: name,
      gradient: gradient,
      customMnemonic: mnemonic,
      passphrase: single.passphrase ?? '',
      scriptType: single.scriptType,
      derivationPath: single.derivationPath ?? '',
    );
  }
  return (name: name, multisig: null);
}

/// Creates a multisig wallet over [cosigners].
Future<CreatedWallet> createMultisigWallet({
  required int m,
  required int n,
  required String scriptType,
  required List<CosignerKeystore> cosigners,
  required String provider,
}) async {
  final name = _nextName();
  final created = await GetIt.I.get<WalletWriterProvider>().createMultisigWallet(
    name: name,
    gradient: WalletGradient.fromWalletId(name),
    m: m,
    n: n,
    scriptType: scriptType,
    cosigners: cosignerInputs(cosigners),
    walletType: provider == 'core' && scriptType != 'tr'
        ? wmpb.WalletType.WALLET_TYPE_BITCOIN_CORE
        : wmpb.WalletType.WALLET_TYPE_ELECTRUM,
  );
  return (name: name, multisig: created);
}

/// Creates a single-sig wallet from [seed] at the standard path.
Future<String> createWalletFromSeed(SeedBackup seed) async {
  final created = await createWalletFromSetup(
    WalletSetupResult.single(
      SingleSigResult(
        scriptType: hotScriptType('wpkh'),
        provider: defaultWalletProvider(runsLocalBackends: NodeModeProvider.runsLocalBackends),
        mnemonic: seed.mnemonic,
        passphrase: seed.passphrase,
      ),
    ),
  );
  return created.name;
}

/// Creates a watch-only or multisig wallet from an output descriptor.
Future<String> importDescriptorWallet(String descriptor) async {
  final provider = defaultWalletProvider(runsLocalBackends: NodeModeProvider.runsLocalBackends);
  final policy = await GetIt.I.get<OrchestratorRPC>().wallet.validateDescriptor(descriptor);
  if (policy.multisig) {
    final created = await createMultisigWallet(
      m: policy.m,
      n: policy.n,
      scriptType: policy.scriptType,
      cosigners: keystoresFromPolicy(policy),
      provider: provider,
    );
    return created.name;
  }
  if (policy.keys.any((k) => k.xprv.isNotEmpty)) {
    final name = _nextName();
    final writer = GetIt.I.get<WalletWriterProvider>();
    final gradient = WalletGradient.fromWalletId(name);
    if (provider == 'core') {
      await writer.createBitcoinCoreWallet(name: name, gradient: gradient, privateDescriptor: policy.descriptor);
    } else {
      await writer.createElectrumWallet(name: name, gradient: gradient, privateDescriptor: policy.descriptor);
    }
    return name;
  }
  final created = await createWalletFromSetup(
    WalletSetupResult.single(
      SingleSigResult(
        scriptType: hotScriptType(policy.scriptType),
        provider: provider,
        xpubOrDescriptor: policy.descriptor,
      ),
    ),
  );
  return created.name;
}

/// Creates a multisig wallet from the content of a multisig config file.
Future<String> importMultisigConfigWallet(String content) async {
  final config = await GetIt.I.get<OrchestratorRPC>().wallet.parseMultisigConfig(content);
  final created = await createMultisigWallet(
    m: config.m,
    n: config.n,
    scriptType: config.scriptType.isEmpty ? 'wsh' : config.scriptType,
    cosigners: keystoresFromConfig(config),
    provider: defaultWalletProvider(runsLocalBackends: NodeModeProvider.runsLocalBackends),
  );
  return created.name;
}

String _nextName() => nextWalletName(GetIt.I.get<WalletReaderProvider>().availableWallets.map((w) => w.name));
