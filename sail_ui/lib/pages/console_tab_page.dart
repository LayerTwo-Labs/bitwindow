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
    return QtPage(
      child: context.sailTheme.isClassic
          ? SailCard(padding: false, child: console)
          : ModernToolPage(
              title: 'Console',
              children: (context) => [ModernFillSliver(child: console)],
            ),
    );
  }
}
