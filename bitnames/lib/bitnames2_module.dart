import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitnames/bitnames_module.dart';
import 'package:bitnames/providers/address_book.dart';
import 'package:bitnames/providers/bitnames_chain.dart';
import 'package:bitnames/providers/bitnames_provider.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

/// BitNames II: the BitNames app on slot 3, run on the redesigned node.
class Bitnames2Module extends BitnamesModule {
  @override
  Sidechain get chain => BitNamesII();

  @override
  String get appName => 'BitNames II';

  // Its own client and providers, ahead of any BitNames ones in an outer scope.
  @override
  SidechainRPC registerRPC(GetIt getIt) {
    final rpc = Bitnames2Live();
    getIt.registerSingleton<BitnamesRPC>(rpc);
    return rpc;
  }

  @override
  Future<void> registerChainProviders(GetIt getIt, Directory applicationDir, Logger log) async {
    getIt.registerLazySingleton<BitnamesProvider>(() => BitnamesProvider(), dispose: (p) => p.dispose());
    getIt.registerLazySingleton<AddressBook>(AddressBook.new, dispose: (book) => book.dispose());
    getIt.registerLazySingleton<BitNamesChain>(BitNamesChain.new, dispose: (chain) => chain.dispose());
  }

  // The BitNames module registers the same pages once for both.
  @override
  List<AutoRoute> get tabRoutes => const [];

  @override
  List<AutoRoute> get pageRoutes => const [];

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
