import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as path;
import 'package:sidechain_core/sidechain_core.dart';

abstract class Sidechain extends Binary {
  Sidechain({
    required super.name,
    required super.version,
    required super.description,
    required super.repoUrl,
    required super.directories,
    required super.metadata,
    required super.port,
    required super.chainLayer,
    required super.downloadInfo,
    required super.extraBootArgs,
  });

  int get slot;

  /// The Classic highlight of this chain's window, so its windows tell apart at a glance. Null keeps the L1 blue.
  Color? get windowColor => null;

  /// The key the orchestrator files this chain under. It differs from the
  /// display name: `Big Block Covenant` files under `bbc`.
  String get registryKey {
    switch (name) {
      case 'Big Block Covenant':
        return 'bbc';
      case 'BitNames II':
        return 'bitnames2';
      default:
        return name.toLowerCase();
    }
  }

  static Sidechain? fromString(String input) {
    switch (input.toLowerCase()) {
      case 'zside':
        return ZSide();

      case 'thunder':
        return Thunder();

      case 'bitnames':
        return BitNames();

      case 'bitnames2':
        return BitNamesII();

      case 'bitassets':
        return BitAssets();

      case 'truthcoin':
        return Truthcoin();

      case 'photon':
        return Photon();

      case 'coinshift':
        return CoinShift();

      case 'bbc':
        return Bbc();

      case 'sidepot':
        return Sidepot();
    }
    return null;
  }

  static List<Sidechain> get all => [...sidechainBinaries.cast<Sidechain>()];

  static Sidechain? fromSlot(int slot) {
    for (final sidechain in all) {
      if (sidechain.slot == slot) {
        return sidechain;
      }
    }
    return null;
  }

  static Sidechain fromBinary(Binary binary) {
    switch (binary.name) {
      case 'zSide':
        return ZSide(
          name: binary.name,
          version: binary.version,
          description: binary.description,
          repoUrl: binary.repoUrl,
          directories: binary.directories,
          metadata: binary.metadata,
          port: binary.port,
          chainLayer: binary.chainLayer,
        );

      case 'Thunder':
        return Thunder(
          name: binary.name,
          version: binary.version,
          description: binary.description,
          repoUrl: binary.repoUrl,
          directories: binary.directories,
          metadata: binary.metadata,
          port: binary.port,
          chainLayer: binary.chainLayer,
        );

      case 'Bitnames':
        return BitNames(
          name: binary.name,
          version: binary.version,
          description: binary.description,
          repoUrl: binary.repoUrl,
          directories: binary.directories,
          metadata: binary.metadata,
          port: binary.port,
          chainLayer: binary.chainLayer,
        );

      case 'BitAssets':
        return BitAssets(
          name: binary.name,
          version: binary.version,
          description: binary.description,
          repoUrl: binary.repoUrl,
          directories: binary.directories,
          metadata: binary.metadata,
          port: binary.port,
          chainLayer: binary.chainLayer,
        );

      case 'Truthcoin':
        return Truthcoin(
          name: binary.name,
          version: binary.version,
          description: binary.description,
          repoUrl: binary.repoUrl,
          directories: binary.directories,
          metadata: binary.metadata,
          port: binary.port,
          chainLayer: binary.chainLayer,
        );

      case 'Photon':
        return Photon(
          name: binary.name,
          version: binary.version,
          description: binary.description,
          repoUrl: binary.repoUrl,
          directories: binary.directories,
          metadata: binary.metadata,
          port: binary.port,
          chainLayer: binary.chainLayer,
        );

      case 'CoinShift':
        return CoinShift(
          name: binary.name,
          version: binary.version,
          description: binary.description,
          repoUrl: binary.repoUrl,
          directories: binary.directories,
          metadata: binary.metadata,
          port: binary.port,
          chainLayer: binary.chainLayer,
        );

      case 'Big Block Covenant':
        return Bbc(
          name: binary.name,
          version: binary.version,
          description: binary.description,
          repoUrl: binary.repoUrl,
          directories: binary.directories,
          metadata: binary.metadata,
          port: binary.port,
          chainLayer: binary.chainLayer,
        );

      case 'BitNames II':
        return BitNamesII(
          name: binary.name,
          version: binary.version,
          description: binary.description,
          repoUrl: binary.repoUrl,
          directories: binary.directories,
          metadata: binary.metadata,
          port: binary.port,
          chainLayer: binary.chainLayer,
        );

      case 'Sidepot':
        return Sidepot(
          name: binary.name,
          version: binary.version,
          description: binary.description,
          repoUrl: binary.repoUrl,
          directories: binary.directories,
          metadata: binary.metadata,
          port: binary.port,
          chainLayer: binary.chainLayer,
        );
      default:
        throw Exception('Unknown sidechain binary type: ${binary.runtimeType}');
    }
  }
}

/// Bitcoin Core fork carrying the covenant opcodes, run as a drivechain
/// sidechain. It speaks Core-style JSON-RPC rather than the CUSF interface the
/// Rust sidechains use.
class Bbc extends Sidechain {
  Bbc({
    super.name = 'Big Block Covenant',
    super.version = '29.4.0',
    super.description = 'Covenant sidechain: CTV, CAT, CSFS, APO, CCV',
    super.repoUrl = 'https://github.com/sohibit/bitcoin',
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    super.port = 18743,
    super.chainLayer = 2,
    super.downloadInfo = const DownloadInfo(),
    super.extraBootArgs = const [],
  }) : super(
         directories: directories ?? DirectoryConfig(binary: allPlatforms('bbc'), flutterFrontend: const {}),
         metadata:
             metadata ??
             MetadataConfig(
               downloadConfig: DownloadConfig(
                 binary: 'bbc',
                 baseUrls: allNetworksUrl('https://api.github.com/repos/sohibit/bitcoin/releases/latest'),

                 // The release tag moves, so match the asset by its platform.
                 files: allNetworks({
                   OS.linux: r'L2-S1-BBC-.+-x86_64-unknown-linux-gnu\.zip',
                   OS.macos: r'L2-S1-BBC-.+-x86_64-apple-darwin\.zip',
                   OS.windows: r'L2-S1-BBC-.+-x86_64-w64-msvc\.zip',
                 }),
               ),
               remoteTimestamp: null,
               downloadedTimestamp: null,
               binaryPath: null,
               updateable: true,
             ),
       );

  @override
  int get slot => 1;

  @override
  BinaryType get type => BinaryType.BINARY_TYPE_BBC;

  @override
  Color get color => Colors.orange;

  @override
  bool get developedByLayerTwoLabs => false;

  @override
  Bbc copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    int? port,
    int? chainLayer,
    DownloadInfo? downloadInfo,
  }) => Bbc(
    name: name,
    version: version ?? this.version,
    description: description ?? this.description,
    repoUrl: repoUrl ?? this.repoUrl,
    directories: directories ?? this.directories,
    metadata: metadata ?? this.metadata,
    port: port ?? this.port,
    chainLayer: chainLayer ?? this.chainLayer,
    downloadInfo: downloadInfo ?? this.downloadInfo,
    extraBootArgs: extraBootArgs,
  );
}

/// A game sidechain on eCash mainnet. Its node is a Thunder fork.
class Sidepot extends Sidechain {
  Sidepot({
    super.name = 'Sidepot',
    super.version = '0.2.4',
    super.description = 'Sidepot game sidechain',
    super.repoUrl = 'https://github.com/Coinelius/sidepot-node',
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    super.port = 6088,
    super.chainLayer = 2,
    super.downloadInfo = const DownloadInfo(),
    super.extraBootArgs = const [],
  }) : super(
         directories: directories ?? DirectoryConfig(binary: allPlatforms('sidepot'), flutterFrontend: const {}),
         metadata:
             metadata ??
             MetadataConfig(
               downloadConfig: DownloadConfig(
                 binary: 'sidepot-node',
                 baseUrls: allNetworksUrl(
                   'https://github.com/Coinelius/sidepot-node/releases/download/sidepot-v0.2.4/',
                 ),
                 files: allNetworks({
                   OS.linux: 'sidepot-node-v0.2.4-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'sidepot-node-v0.2.3-x86_64-apple-darwin.zip',
                   OS.windows: 'sidepot-node-v0.2.4-x86_64-pc-windows-gnu.zip',
                 }),
               ),
               remoteTimestamp: null,
               downloadedTimestamp: null,
               binaryPath: null,
               updateable: false,
             ),
       );

  @override
  int get slot => 88;

  @override
  BinaryType get type => BinaryType.BINARY_TYPE_SIDEPOT;

  @override
  Color get color => Colors.green;

  @override
  bool get developedByLayerTwoLabs => false;

  @override
  Sidepot copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    int? port,
    int? chainLayer,
    DownloadInfo? downloadInfo,
  }) => Sidepot(
    name: name,
    version: version ?? this.version,
    description: description ?? this.description,
    repoUrl: repoUrl ?? this.repoUrl,
    directories: directories ?? this.directories,
    metadata: metadata ?? this.metadata,
    port: port ?? this.port,
    chainLayer: chainLayer ?? this.chainLayer,
    downloadInfo: downloadInfo ?? this.downloadInfo,
    extraBootArgs: extraBootArgs,
  );
}

File? getWalletFile(Directory appDir) {
  final walletDir = File(path.join(appDir.path, 'wallet.json'));
  return walletDir.existsSync() ? walletDir : null;
}

class ZSide extends Sidechain {
  ZSide({
    super.name = 'zSide',
    super.version = '0.1.0',
    super.description = 'ZSide Sidechain',
    super.repoUrl = 'https://github.com/iwakura-rein/thunder-orchard',
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    super.port = 6098,
    super.chainLayer = 2,
    super.downloadInfo = const DownloadInfo(),
    super.extraBootArgs = const [],
  }) : super(
         directories:
             directories ??
             DirectoryConfig(
               binary: allNetworks({
                 OS.linux: 'thunder-orchard',
                 OS.macos: 'thunder-orchard',
                 OS.windows: 'thunder-orchard',
               }),
               flutterFrontend: {
                 OS.linux: 'com.layertwolabs.zside',
                 OS.macos: 'com.layertwolabs.zside',
                 OS.windows: 'com.layertwolabs.zside',
               },
             ),
         metadata:
             metadata ??
             MetadataConfig(
               downloadConfig: DownloadConfig(
                 binary: 'thunder-orchard',
                 baseUrls: allNetworksUrl(
                   'https://api.github.com/repos/iwakura-rein/thunder-orchard/releases/latest',
                 ),

                 files: allNetworks({
                   OS.linux: r'thunder-orchard-\d+\.\d+\.\d+-x86_64-unknown-linux-gnu',
                   OS.macos: r'thunder-orchard-\d+\.\d+\.\d+-x86_64-apple-darwin',
                   OS.windows: '', // thunder-orchard not available for windows
                 }),
               ),
               alternativeDownloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'zside',
                 files: allNetworks({
                   OS.linux: 'test-zside-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'test-zside-x86_64-apple-darwin.zip',
                   OS.windows: '', // zside not available for windows
                 }),
                 extractSubfolder: allNetworks({
                   OS.linux: 'zside',
                   OS.macos: '',
                   OS.windows: '',
                 }),
               ),
               remoteTimestamp: null,
               downloadedTimestamp: null,
               binaryPath: null,
               updateable: false,
             ),
       );

  @override
  final int slot = 98;

  @override
  BinaryType get type => BinaryType.BINARY_TYPE_ZSIDE;

  @override
  Color? get windowColor => const Color(0xff4F326A);

  @override
  Color color = SailColorScheme.blue;

  @override
  ZSide copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    String? binary,
    int? port,
    int? chainLayer,
    DownloadInfo? downloadInfo,
    List<String>? extraBootArgs,
  }) {
    return ZSide(
      name: name,
      version: version ?? this.version,
      description: description ?? this.description,
      repoUrl: repoUrl ?? this.repoUrl,
      directories: directories ?? this.directories,
      metadata: metadata ?? this.metadata,
      port: port ?? this.port,
      chainLayer: chainLayer ?? this.chainLayer,
      downloadInfo: downloadInfo ?? this.downloadInfo,
      extraBootArgs: extraBootArgs ?? this.extraBootArgs,
    );
  }
}

class Thunder extends Sidechain {
  Thunder({
    super.name = 'Thunder',
    super.version = 'latest',
    super.description = 'Large & growing blocksize, plus fraud proofs',
    super.repoUrl = 'https://github.com/LayerTwo-Labs/thunder-rust',
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    super.port = 6009,
    super.chainLayer = 2,
    super.downloadInfo = const DownloadInfo(),
    super.extraBootArgs = const [],
  }) : super(
         directories:
             directories ??
             DirectoryConfig(
               binary: allNetworks({
                 OS.linux: 'thunder',
                 OS.macos: 'Thunder',
                 OS.windows: 'thunder',
               }),
               flutterFrontend: {
                 OS.linux: 'com.layertwolabs.thunder',
                 OS.macos: 'com.layertwolabs.thunder',
                 OS.windows: 'com.layertwolabs.thunder',
               },
             ),
         metadata:
             metadata ??
             MetadataConfig(
               downloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'thunder',
                 files: allNetworks({
                   OS.linux: 'L2-S9-Thunder-latest-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'L2-S9-Thunder-latest-x86_64-apple-darwin.zip',
                   OS.windows: 'L2-S9-Thunder-latest-x86_64-pc-windows-gnu.zip',
                 }),
               ),
               alternativeDownloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'thunder',
                 files: allNetworks({
                   OS.linux: 'test-thunder-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'test-thunder-x86_64-apple-darwin.zip',
                   OS.windows: 'test-thunder-x86_64-windows.exe', // thunder not available for windows
                 }),
                 extractSubfolder: allNetworks({
                   OS.linux: 'thunder',
                   OS.macos: '',
                   OS.windows: '',
                 }),
               ),
               remoteTimestamp: null,
               downloadedTimestamp: null,
               binaryPath: null,
               updateable: false,
             ),
       );

  @override
  final int slot = 9;

  @override
  BinaryType get type => BinaryType.BINARY_TYPE_THUNDER;

  @override
  Color? get windowColor => const Color(0xff3C3B3B); // dark grey

  @override
  Color color = SailColorScheme.purple;

  @override
  Thunder copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    String? binary,
    int? port,
    int? chainLayer,
    DownloadInfo? downloadInfo,
    List<String>? extraBootArgs,
  }) {
    return Thunder(
      name: name,
      version: version ?? this.version,
      description: description ?? this.description,
      repoUrl: repoUrl ?? this.repoUrl,
      directories: directories ?? this.directories,
      metadata: metadata ?? this.metadata,
      port: port ?? this.port,
      chainLayer: chainLayer ?? this.chainLayer,
      downloadInfo: downloadInfo ?? this.downloadInfo,
      extraBootArgs: extraBootArgs ?? this.extraBootArgs,
    );
  }
}

class BitNames extends Sidechain {
  BitNames({
    super.name = 'Bitnames',
    super.version = 'latest',
    super.description = 'Variant of BitDNS that aims to replace ICANN',
    super.repoUrl = 'https://github.com/LayerTwo-Labs/plain-bitnames',
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    super.port = 6002,
    super.chainLayer = 2,
    super.downloadInfo = const DownloadInfo(),
    super.extraBootArgs = const [],
  }) : super(
         directories:
             directories ??
             DirectoryConfig(
               binary: allNetworks({
                 OS.linux: 'plain_bitnames',
                 OS.macos: 'plain_bitnames',
                 OS.windows: 'plain_bitnames',
               }),
               flutterFrontend: {
                 OS.linux: 'com.layertwolabs.bitnames',
                 OS.macos: 'com.layertwolabs.bitnames',
                 OS.windows: 'com.layertwolabs.bitnames',
               },
             ),
         metadata:
             metadata ??
             MetadataConfig(
               downloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'bitnames',
                 files: allNetworks({
                   OS.linux: 'L2-S2-BitNames-latest-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'L2-S2-BitNames-latest-x86_64-apple-darwin.zip',
                   OS.windows: 'L2-S2-BitNames-latest-x86_64-pc-windows-gnu.zip',
                 }),
               ),
               alternativeDownloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'bitnames',
                 files: allNetworks({
                   OS.linux: 'test-bitnames-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'test-bitnames-x86_64-apple-darwin.zip',
                   OS.windows: 'test-bitnames-x86_64-windows.exe',
                 }),
                 extractSubfolder: allNetworks({
                   OS.linux: 'bitnames',
                   OS.macos: '',
                   OS.windows: '',
                 }),
               ),
               remoteTimestamp: null,
               downloadedTimestamp: null,
               binaryPath: null,
               updateable: false,
             ),
       );

  @override
  final int slot = 2;

  @override
  BinaryType get type => BinaryType.BINARY_TYPE_BITNAMES;

  @override
  Color? get windowColor => const Color(0xffE3E0C0); // sage cream

  @override
  Color color = SailColorScheme.green;

  @override
  BitNames copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    String? binary,
    int? port,
    int? chainLayer,
    DownloadInfo? downloadInfo,
    List<String>? extraBootArgs,
  }) {
    return BitNames(
      name: name,
      version: version ?? this.version,
      description: description ?? this.description,
      repoUrl: repoUrl ?? this.repoUrl,
      directories: directories ?? this.directories,
      metadata: metadata ?? this.metadata,
      port: port ?? this.port,
      chainLayer: chainLayer ?? this.chainLayer,
      downloadInfo: downloadInfo ?? this.downloadInfo,
      extraBootArgs: extraBootArgs ?? this.extraBootArgs,
    );
  }
}

/// The redesigned BitNames on its own slot, run from a local build.
class BitNamesII extends Sidechain {
  BitNamesII({
    super.name = 'BitNames II',
    super.version = 'local',
    super.description = 'The redesigned BitNames: names as rows, vaults, friends, multisig and name coins',
    super.repoUrl = 'https://github.com/LayerTwo-Labs/plain-bitnames',
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    super.port = 6003,
    super.chainLayer = 2,
    super.downloadInfo = const DownloadInfo(),
    super.extraBootArgs = const [],
  }) : super(
         directories: directories ?? DirectoryConfig(binary: allPlatforms('bitnames_ii'), flutterFrontend: const {}),
         metadata:
             metadata ??
             MetadataConfig(
               downloadConfig: const DownloadConfig(binary: 'bitnames2', files: {}),
               remoteTimestamp: null,
               downloadedTimestamp: null,
               binaryPath: null,
               updateable: false,
             ),
       );

  @override
  final int slot = 3;

  @override
  BinaryType get type => BinaryType.BINARY_TYPE_BITNAMES2;

  @override
  Color? get windowColor => const Color(0xffE3E0C0); // sage cream, as BitNames

  @override
  Color color = SailColorScheme.green;

  @override
  BitNamesII copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    String? binary,
    int? port,
    int? chainLayer,
    DownloadInfo? downloadInfo,
    List<String>? extraBootArgs,
  }) {
    return BitNamesII(
      name: name,
      version: version ?? this.version,
      description: description ?? this.description,
      repoUrl: repoUrl ?? this.repoUrl,
      directories: directories ?? this.directories,
      metadata: metadata ?? this.metadata,
      port: port ?? this.port,
      chainLayer: chainLayer ?? this.chainLayer,
      downloadInfo: downloadInfo ?? this.downloadInfo,
      extraBootArgs: extraBootArgs ?? this.extraBootArgs,
    );
  }
}

class BitAssets extends Sidechain {
  BitAssets({
    super.name = 'BitAssets',
    super.version = 'latest',
    super.description = 'Variant of BitDNS that aims to replace ICANN',
    super.repoUrl = 'https://github.com/LayerTwo-Labs/plain-bitassets',
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    super.port = 6004,
    super.chainLayer = 2,
    super.downloadInfo = const DownloadInfo(),
    super.extraBootArgs = const [],
  }) : super(
         directories:
             directories ??
             DirectoryConfig(
               binary: allNetworks({
                 OS.linux: 'plain_bitassets',
                 OS.macos: 'plain_bitassets',
                 OS.windows: 'plain_bitassets',
               }),
               flutterFrontend: {
                 OS.linux: 'com.layertwolabs.bitassets',
                 OS.macos: 'com.layertwolabs.bitassets',
                 OS.windows: 'com.layertwolabs.bitassets',
               },
             ),
         metadata:
             metadata ??
             MetadataConfig(
               downloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'bitassets',
                 files: allNetworks({
                   OS.linux: 'L2-S4-BitAssets-latest-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'L2-S4-BitAssets-latest-x86_64-apple-darwin.zip',
                   OS.windows: 'L2-S4-BitAssets-latest-x86_64-pc-windows-gnu.zip',
                 }),
               ),
               alternativeDownloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'bitassets',
                 files: allNetworks({
                   OS.linux: 'test-bitassets-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'test-bitassets-x86_64-apple-darwin.zip',
                   OS.windows: 'test-bitassets-x86_64-windows.exe',
                 }),
                 extractSubfolder: allNetworks({
                   OS.linux: 'bitassets',
                   OS.macos: '',
                   OS.windows: '',
                 }),
               ),
               remoteTimestamp: null,
               downloadedTimestamp: null,
               binaryPath: null,
               updateable: false,
             ),
       );

  @override
  final int slot = 4;

  @override
  BinaryType get type => BinaryType.BINARY_TYPE_BITASSETS;

  @override
  Color color = SailColorScheme.blue;

  @override
  BitAssets copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    String? binary,
    int? port,
    int? chainLayer,
    DownloadInfo? downloadInfo,
    List<String>? extraBootArgs,
  }) {
    return BitAssets(
      name: name,
      version: version ?? this.version,
      description: description ?? this.description,
      repoUrl: repoUrl ?? this.repoUrl,
      directories: directories ?? this.directories,
      metadata: metadata ?? this.metadata,
      port: port ?? this.port,
      chainLayer: chainLayer ?? this.chainLayer,
      downloadInfo: downloadInfo ?? this.downloadInfo,
      extraBootArgs: extraBootArgs ?? this.extraBootArgs,
    );
  }
}

class Truthcoin extends Sidechain {
  Truthcoin({
    super.name = 'Truthcoin',
    super.version = 'latest',
    super.description = 'Bitcoin Hivemind prediction market sidechain',
    super.repoUrl = 'https://github.com/LayerTwo-Labs/truthcoin-dc',
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    super.port = 6013,
    super.chainLayer = 2,
    super.downloadInfo = const DownloadInfo(),
    super.extraBootArgs = const [],
  }) : super(
         directories:
             directories ??
             DirectoryConfig(
               binary: allNetworks({
                 OS.linux: 'truthcoin_dc',
                 OS.macos: 'truthcoin_dc',
                 OS.windows: 'truthcoin_dc',
               }),
               flutterFrontend: {
                 OS.linux: 'com.layertwolabs.truthcoin',
                 OS.macos: 'com.layertwolabs.truthcoin',
                 OS.windows: 'com.layertwolabs.truthcoin',
               },
             ),
         metadata:
             metadata ??
             MetadataConfig(
               downloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'truthcoin',
                 files: allNetworks({
                   OS.linux: 'L2-S13-Truthcoin-latest-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'L2-S13-Truthcoin-latest-x86_64-apple-darwin.zip',
                   OS.windows: 'L2-S13-Truthcoin-latest-x86_64-pc-windows-gnu.zip',
                 }),
               ),
               alternativeDownloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'truthcoin',
                 files: allNetworks({
                   OS.linux: 'test-truthcoin-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'test-truthcoin-x86_64-apple-darwin.zip',
                   OS.windows: 'test-truthcoin-x86_64-windows.exe',
                 }),
                 extractSubfolder: allNetworks({
                   OS.linux: 'truthcoin',
                   OS.macos: '',
                   OS.windows: '',
                 }),
               ),
               remoteTimestamp: null,
               downloadedTimestamp: null,
               binaryPath: null,
               updateable: false,
             ),
       );

  @override
  final int slot = 13;

  @override
  BinaryType get type => BinaryType.BINARY_TYPE_TRUTHCOIN;

  @override
  Color? get windowColor => const Color(0xff00A651);

  @override
  Color color = SailColorScheme.orange;

  @override
  Truthcoin copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    String? binary,
    int? port,
    int? chainLayer,
    DownloadInfo? downloadInfo,
    List<String>? extraBootArgs,
  }) {
    return Truthcoin(
      name: name,
      version: version ?? this.version,
      description: description ?? this.description,
      repoUrl: repoUrl ?? this.repoUrl,
      directories: directories ?? this.directories,
      metadata: metadata ?? this.metadata,
      port: port ?? this.port,
      chainLayer: chainLayer ?? this.chainLayer,
      downloadInfo: downloadInfo ?? this.downloadInfo,
      extraBootArgs: extraBootArgs ?? this.extraBootArgs,
    );
  }
}

class Photon extends Sidechain {
  Photon({
    super.name = 'Photon',
    super.version = 'latest',
    super.description = 'Photon sidechain',
    super.repoUrl = 'https://github.com/LayerTwo-Labs/photon',
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    super.port = 6099,
    super.chainLayer = 2,
    super.downloadInfo = const DownloadInfo(),
    super.extraBootArgs = const [],
  }) : super(
         directories:
             directories ??
             DirectoryConfig(
               binary: allNetworks({
                 OS.linux: 'photon',
                 OS.macos: 'photon',
                 OS.windows: 'photon',
               }),
               flutterFrontend: {
                 OS.linux: 'com.layertwolabs.photon',
                 OS.macos: 'com.layertwolabs.photon',
                 OS.windows: 'com.layertwolabs.photon',
               },
             ),
         metadata:
             metadata ??
             MetadataConfig(
               downloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'photon',
                 files: allNetworks({
                   OS.linux: 'L2-S99-Photon-latest-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'L2-S99-Photon-latest-x86_64-apple-darwin.zip',
                   OS.windows: 'L2-S99-Photon-latest-x86_64-pc-windows-gnu.zip',
                 }),
               ),
               alternativeDownloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'photon',
                 files: allNetworks({
                   OS.linux: 'test-photon-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'test-photon-x86_64-apple-darwin.zip',
                   OS.windows: 'test-photon-x86_64-windows.exe',
                 }),
                 extractSubfolder: allNetworks({
                   OS.linux: 'photon',
                   OS.macos: '',
                   OS.windows: '',
                 }),
               ),
               remoteTimestamp: null,
               downloadedTimestamp: null,
               binaryPath: null,
               updateable: false,
             ),
       );

  @override
  final int slot = 99;

  @override
  BinaryType get type => BinaryType.BINARY_TYPE_PHOTON;

  @override
  Color color = SailColorScheme.purple;

  @override
  Photon copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    String? binary,
    int? port,
    int? chainLayer,
    DownloadInfo? downloadInfo,
    List<String>? extraBootArgs,
  }) {
    return Photon(
      name: name,
      version: version ?? this.version,
      description: description ?? this.description,
      repoUrl: repoUrl ?? this.repoUrl,
      directories: directories ?? this.directories,
      metadata: metadata ?? this.metadata,
      port: port ?? this.port,
      chainLayer: chainLayer ?? this.chainLayer,
      downloadInfo: downloadInfo ?? this.downloadInfo,
      extraBootArgs: extraBootArgs ?? this.extraBootArgs,
    );
  }
}

class CoinShift extends Sidechain {
  CoinShift({
    super.name = 'CoinShift',
    super.version = 'latest',
    super.description = 'CoinShift sidechain',
    super.repoUrl = 'https://github.com/LayerTwo-Labs/coinshift-rs',
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    super.port = 6015,
    super.chainLayer = 2,
    super.downloadInfo = const DownloadInfo(),
    super.extraBootArgs = const [],
  }) : super(
         directories:
             directories ??
             DirectoryConfig(
               binary: allNetworks({
                 OS.linux: 'coinshift',
                 OS.macos: 'coinshift',
                 OS.windows: 'coinshift',
               }),
               flutterFrontend: {
                 OS.linux: 'com.layertwolabs.coinshift',
                 OS.macos: 'com.layertwolabs.coinshift',
                 OS.windows: 'com.layertwolabs.coinshift',
               },
             ),
         metadata:
             metadata ??
             MetadataConfig(
               downloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'coinshift',
                 files: allNetworks({
                   OS.linux: 'L2-S255-Coinshift-latest-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'L2-S255-Coinshift-latest-x86_64-apple-darwin.zip',
                   OS.windows: 'L2-S255-Coinshift-latest-x86_64-pc-windows-gnu.zip',
                 }),
               ),
               alternativeDownloadConfig: DownloadConfig(
                 baseUrls: allNetworksUrl('https://releases.drivechain.info/'),

                 binary: 'coinshift',
                 files: allNetworks({
                   OS.linux: 'test-coinshift-x86_64-unknown-linux-gnu.zip',
                   OS.macos: 'test-coinshift-x86_64-apple-darwin.zip',
                   OS.windows: 'test-coinshift-x86_64-windows.exe',
                 }),
                 extractSubfolder: allNetworks({
                   OS.linux: 'coinshift',
                   OS.macos: '',
                   OS.windows: '',
                 }),
               ),
               remoteTimestamp: null,
               downloadedTimestamp: null,
               binaryPath: null,
               updateable: false,
             ),
       );

  @override
  final int slot = 15;

  @override
  BinaryType get type => BinaryType.BINARY_TYPE_COINSHIFT;

  @override
  Color? get windowColor => const Color(0xffB0432F);

  @override
  Color color = SailColorScheme.orange;

  @override
  CoinShift copyWith({
    String? version,
    String? description,
    String? repoUrl,
    DirectoryConfig? directories,
    MetadataConfig? metadata,
    String? binary,
    int? port,
    int? chainLayer,
    DownloadInfo? downloadInfo,
    List<String>? extraBootArgs,
  }) {
    return CoinShift(
      name: name,
      version: version ?? this.version,
      description: description ?? this.description,
      repoUrl: repoUrl ?? this.repoUrl,
      directories: directories ?? this.directories,
      metadata: metadata ?? this.metadata,
      port: port ?? this.port,
      chainLayer: chainLayer ?? this.chainLayer,
      downloadInfo: downloadInfo ?? this.downloadInfo,
      extraBootArgs: extraBootArgs ?? this.extraBootArgs,
    );
  }
}

List<Binary> get coreBinaries => [
  resolveFromConfig(BinaryType.BINARY_TYPE_BITCOIND, () => BitcoinCore()),
  resolveFromConfig(BinaryType.BINARY_TYPE_ENFORCER, () => Enforcer()),
  resolveFromConfig(BinaryType.BINARY_TYPE_BITWINDOWD, () => BitWindow()),
  resolveFromConfig(BinaryType.BINARY_TYPE_DRIVECHAIND, () => Drivechaind()),
];

List<Binary> get sidechainBinaries => [
  resolveFromConfig(BinaryType.BINARY_TYPE_THUNDER, () => Thunder()),
  resolveFromConfig(BinaryType.BINARY_TYPE_TRUTHCOIN, () => Truthcoin()),
  resolveFromConfig(BinaryType.BINARY_TYPE_PHOTON, () => Photon()),
  resolveFromConfig(BinaryType.BINARY_TYPE_BITNAMES, () => BitNames()),
  resolveFromConfig(BinaryType.BINARY_TYPE_BITNAMES2, () => BitNamesII()),
  resolveFromConfig(BinaryType.BINARY_TYPE_BITASSETS, () => BitAssets()),
  resolveFromConfig(BinaryType.BINARY_TYPE_COINSHIFT, () => CoinShift()),
  resolveFromConfig(BinaryType.BINARY_TYPE_ZSIDE, () => ZSide()),
  resolveFromConfig(BinaryType.BINARY_TYPE_BBC, () => Bbc()),
  resolveFromConfig(BinaryType.BINARY_TYPE_SIDEPOT, () => Sidepot()),
];

Binary resolveFromConfig(BinaryType type, Binary Function() fallback) {
  if (GetIt.I.isRegistered<ChainsConfigProvider>()) {
    final configProvider = GetIt.I.get<ChainsConfigProvider>();
    final binary = configProvider.buildBinaryByType(type);
    if (binary != null) {
      return binary;
    }
  }
  return fallback();
}
