import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/explorer/m4_explorer_page.dart';
import 'package:bitwindow/pages/sidechain_activation_management_page.dart';
import 'package:bitwindow/pages/transaction_censorship_page.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Goes to the More page of L1.
Future<void> openMore() async => GetIt.I.get<AppRouter>().navigate(const MoreRoute());

bool _showBesideNav(Widget page) {
  final rail = GetIt.I.isRegistered<ChainRail>() ? GetIt.I.get<ChainRail>() : null;
  if (rail == null || !rail.inUse || !rail.sideNav) {
    return false;
  }
  rail.showOver(page);
  return true;
}

/// Opens the tool page [child] beside the side nav, or over the page of [context] when no side nav shows.
Future<void> pushModernTool(BuildContext context, Widget child) async {
  if (!_showBesideNav(child)) {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => ModernPushedPage(child: child)),
    );
  }
}

/// Opens [page] beside the side nav, or its [route] when no side nav shows.
Future<void> _openRoute(Widget page, PageRouteInfo route) async {
  if (!_showBesideNav(page)) {
    await GetIt.I.get<AppRouter>().push(route);
  }
}

/// Opens the withdrawal admin with [slot] selected.
Future<void> openWithdrawalAdmin([int? slot]) =>
    _openRoute(M4ExplorerPage(key: UniqueKey(), initialSlot: slot), M4ExplorerRoute(initialSlot: slot));

Future<void> openSidechainActivation() =>
    _openRoute(const SidechainActivationManagementPage(), const SidechainActivationManagementRoute());

Future<void> openTransactionCensorship() =>
    _openRoute(const TransactionCensorshipPage(), const TransactionCensorshipRoute());
