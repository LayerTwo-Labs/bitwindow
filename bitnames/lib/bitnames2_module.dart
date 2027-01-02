import 'dart:io';

import 'package:bitnames/bitnames_module.dart';
import 'package:bitnames/providers/address_book.dart';
import 'package:bitnames/providers/bitnames_chain.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:bitnames/widgets/key_tool.dart';
import 'package:bitnames/widgets/restore_wallet.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

/// BitNames II: the BitNames app on slot 3, run on the redesigned node.
class Bitnames2Module extends BitnamesModule {
  @override
  Sidechain get chain => BitNamesII();

  @override
  String get appName => 'BitNames II';

  // The one BitNames II client, under its own type, so no BitNames lookup outside its pages reaches it.
  @override
  SidechainRPC registerRPC(GetIt getIt) {
    if (!getIt.isRegistered<Bitnames2Live>()) {
      getIt.registerSingleton<Bitnames2Live>(Bitnames2Live());
    }
    return getIt.get<Bitnames2Live>();
  }

  // The BitNames types read the client as BitnamesRPC: only while BitNames II shows, so a session never shadows BitNames.
  @override
  Future<void> registerChainProviders(GetIt getIt, Directory applicationDir, Logger log) async {}

  @override
  void registerView(GetIt getIt) {
    getIt.registerSingleton<BitnamesRPC>(getIt.get<Bitnames2Live>());
    getIt.registerLazySingleton<BitnamesProvider>(() => BitnamesProvider(), dispose: (p) => p.dispose());
    getIt.registerLazySingleton<AddressBook>(AddressBook.new, dispose: (book) => book.dispose());
    getIt.registerLazySingleton<BitNamesChain>(BitNamesChain.new, dispose: (chain) => chain.dispose());
  }

  @override
  List<ChainTool> get tools => [
    ChainTool(
      label: 'Key Tool',
      icon: SailSVGAsset.key,
      page: KeyTool(slot: chain.slot),
    ),
    ChainTool(
      label: 'Restore Wallet',
      icon: SailSVGAsset.wallet,
      page: RestoreWallet(slot: chain.slot),
    ),
  ];

  @override
  Map<String, String> confPorts(String network) => switch (network) {
    'regtest' => {
      'rpc-addr': '127.0.0.1:16003',
      'net-addr': '0.0.0.0:14003',
      'zmq-addr': '127.0.0.1:38003',
      'mainchain-grpc-url': 'http://localhost:50051',
    },
    'mainnet' => {
      'rpc-addr': '127.0.0.1:26003',
      'net-addr': '0.0.0.0:24003',
      'zmq-addr': '127.0.0.1:48003',
      'mainchain-grpc-url': 'http://localhost:50051',
    },
    _ => {
      'rpc-addr': '127.0.0.1:6003',
      'net-addr': '0.0.0.0:4003',
      'zmq-addr': '127.0.0.1:28003',
      'mainchain-grpc-url': 'http://localhost:50051',
    },
  };
}
