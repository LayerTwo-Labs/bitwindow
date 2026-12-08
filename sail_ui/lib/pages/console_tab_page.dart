import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

@RoutePage()
class ConsoleTabPage extends StatefulWidget {
  const ConsoleTabPage({super.key});

  @override
  State<ConsoleTabPage> createState() => _ConsoleTabPageState();
}

class _ConsoleTabPageState extends State<ConsoleTabPage> {
  @override
  Widget build(BuildContext context) {
    final console = CLIConsoleView(
      sidechain: GetIt.I.isRegistered<SidechainRPC>() ? GetIt.I.get<SidechainRPC>().binaryType : null,
    );
    if (SailTheme.of(context).isBitwindowV2) {
      return QtPage(
        child: SailCard(padding: false, child: console),
      );
    }
    return QtPage(
      child: SailColumn(
        children: [Expanded(child: console)],
      ),
    );
  }
}
