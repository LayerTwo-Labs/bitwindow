import 'package:auto_route/auto_route.dart';
import 'package:bitassets/bitassets_module.dart';
import 'package:bitnames/bitnames2_module.dart';
import 'package:bitnames/bitnames_module.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/sidechains/sidepot/sidepot_module.dart';
import 'package:coinshift/coinshift_module.dart';
import 'package:photon/photon_module.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:thunder/thunder_module.dart';
import 'package:truthcoin/truthcoin_module.dart';
import 'package:zside/zside_module.dart';

/// The sidechains that BitWindow shows, each in a window of its own.
final List<SidechainModule> hostedModules = [
  ThunderModule(),
  BitnamesModule(),
  Bitnames2Module(),
  BitAssetsModule(),
  TruthcoinModule(),
  ZSideModule(),
  PhotonModule(),
  CoinShiftModule(),
  SidepotModule(),
];

SidechainModule? hostedModuleFor(Binary chain) {
  for (final module in hostedModules) {
    if (module.chain.type == chain.type) {
      return module;
    }
  }
  return null;
}

/// The name BitWindow shows for [chain]: the app name of its module, else the binary name.
String binaryTitle(Binary chain) => hostedModuleFor(chain)?.appName ?? chain.name;

SidechainModule? hostedModuleByKey(String registryKey) {
  for (final module in hostedModules) {
    if (module.chain.registryKey == registryKey) {
      return module;
    }
  }
  return null;
}

/// The tab routes of every hosted chain, under the host route.
List<AutoRoute> hostedTabRoutes() => [
  ...shellTabRouteConfig([for (final module in hostedModules) ...module.tabRoutes]),
  AutoRoute(page: ChainActivityRoute.page),
  AutoRoute(page: ChainMoreRoute.page),
];

/// The pages of every hosted chain that open on top of its view.
List<AutoRoute> hostedPageRoutes() => [for (final module in hostedModules) ...module.pageRoutes];
