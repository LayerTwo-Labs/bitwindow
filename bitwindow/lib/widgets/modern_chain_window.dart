import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/sidechains/chain_menu_bar.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

/// A sidechain in its own window: the side nav, or the tab bar of a narrow window, around the page [child].
class ModernChainWindow extends StatelessWidget {
  final HostedChainViewModel model;
  final TabsRouter tabs;
  final Widget child;

  const ModernChainWindow({super.key, required this.model, required this.tabs, required this.child});

  void _open(ShellPage page) =>
      tabs.setActiveIndex(embeddedTabRoutes(model.module).indexWhere((r) => r.routeName == page.chainRoute.routeName));

  @override
  Widget build(BuildContext context) {
    final homepage = GetIt.I.get<SidechainHomepageProvider>();
    final windows = GetIt.I.get<SidechainWindows>();
    final phone = phoneShellShown(context);
    final view = ViewModelBuilder<ChainEntriesViewModel>.reactive(
      viewModelBuilder: ChainEntriesViewModel.new,
      builder: (context, entries, page) => ListenableBuilder(
        listenable: Listenable.merge([homepage, tabs]),
        builder: (context, _) {
          final open = ShellPage.ofChainRoute(tabs.current.name);
          if (phone) {
            return ModernTabPage(
              bar: homepage.editing
                  ? null
                  : ModernTabRow(
                      tabs: [
                        for (final page in ShellPage.values)
                          ModernTab(
                            key: ValueKey('phone_tab_${page.name}'),
                            label: page.label,
                            icon: page.icon,
                            selected: page == open,
                            onTap: () => _open(page),
                          ),
                        ModernTab(
                          label: 'Sidechains',
                          icon: SailSVGAsset.arrowRightLeft,
                          selected: false,
                          onTap: () => unawaited(windows.showSidechains()),
                        ),
                      ],
                    ),
              child: page!,
            );
          }
          return ModernSideNav(
            locked: homepage.editing,
            items: [
              ChainRailItem.of(model.module, muted: false, selected: true, onTap: () => _open(ShellPage.home)),
              for (final page in ShellPage.values)
                ChainPageItem(
                  key: ValueKey('chain_page_${page.name}'),
                  page: page,
                  selected: page == open,
                  onTap: () => _open(page),
                ),
              const SizedBox(height: 8),
              const ModernNavDivider(),
              for (final entry in entries.entries())
                if (entry.module != model.module)
                  ChainRailItem.of(
                    entry.module,
                    muted: false,
                    selected: false,
                    onTap: () => unawaited(windows.open(entry.module.chain)),
                  ),
              ModernNavPage(
                label: 'All Sidechains',
                icon: SailSVGAsset.arrowRightLeft,
                selected: false,
                onTap: () => unawaited(windows.showSidechains()),
              ),
            ],
            child: page!,
          );
        },
      ),
      staticChild: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: ModernColumns.maxContentWidth),
          child: QtPageInsets(
            insets: phone ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
            child: child,
          ),
        ),
      ),
    );
    // The macOS menu bar is the one of the whole app.
    return Platform.isMacOS ? view : ChainMenuBar(model: model, tabs: tabs, child: view);
  }
}
