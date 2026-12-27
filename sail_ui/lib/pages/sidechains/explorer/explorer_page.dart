import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';

/// ExplorerPage reads the chain: its blocks, its transactions and its addresses.
@RoutePage()
class ExplorerPage extends StatelessWidget {
  const ExplorerPage({super.key});

  @override
  Widget build(BuildContext context) {
    // A kept-alive tab that is not shown stops the refresh below it.
    final tabs = TabsRouterScope.of(context, watch: true)?.controller;
    return TickerMode(
      enabled: tabs == null || tabs.current.name == ExplorerRoute.name,
      child: const QtPage(child: ChainExplorerTab()),
    );
  }
}

/// WithdrawalExplorerPage reads the withdrawal bundle the chain proposes to the parent chain.
@RoutePage()
class WithdrawalExplorerPage extends StatelessWidget {
  const WithdrawalExplorerPage({super.key});

  @override
  Widget build(BuildContext context) {
    final tabs = TabsRouterScope.of(context, watch: true)?.controller;
    return TickerMode(
      enabled: tabs == null || tabs.current.name == WithdrawalExplorerRoute.name,
      child: QtPage(child: WithdrawalsTab(views: tabs == null || !context.sailTheme.isClassic)),
    );
  }
}
