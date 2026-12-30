import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/modern_sidechain_home.dart';
import 'package:sail_ui/shell/sidechain_homepage_provider.dart';

/// Builds the homepage of the sidechains under it, in place of the shared one.
class SidechainHomeBuilder extends InheritedWidget {
  final Widget Function(BuildContext context, SidechainHomepageProvider provider) builder;

  const SidechainHomeBuilder({super.key, required this.builder, required super.child});

  @override
  bool updateShouldNotify(SidechainHomeBuilder oldWidget) => builder != oldWidget.builder;
}

@RoutePage()
class SidechainHomepagePage extends StatelessWidget {
  const SidechainHomepagePage({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = GetIt.I.get<SidechainHomepageProvider>();
    final home = context.dependOnInheritedWidgetOfExactType<SidechainHomeBuilder>();
    if (home != null) {
      return QtPage(child: home.builder(context, provider));
    }
    if (!context.sailTheme.isClassic) {
      return QtPage(
        child: ModernSidechainHome(provider: provider, select: AutoTabsRouter.of(context).setActiveIndex),
      );
    }
    return QtPage(
      child: HomepageView(provider: provider, sideColumns: true, halvesRight: provider.module.homepageCardsRight),
    );
  }
}
