import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/pages/more_page.dart';
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/sidechains/chain_menu_bar.dart';
import 'package:bitwindow/sidechains/chain_status_bar.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/widgets/modern_activity.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

/// The history of the open sidechain.
@RoutePage()
class ChainActivityPage extends ViewModelWidget<HostedChainViewModel> {
  const ChainActivityPage({super.key});

  @override
  Widget build(BuildContext context, HostedChainViewModel viewModel) => QtPage(
    child: ActivityView(
      source: ActivitySource.chain(
        slot: viewModel.chain.slot,
        transactions: GetIt.I.get<SidechainTransactionsProvider>(),
        openTransaction: (request) async =>
            openChainTransaction(viewModel.module, request, AutoTabsRouter.of(context).setActiveIndex),
        note: viewModel.module.historyNote,
      ),
    ),
  );
}

/// The tools and the node controls of the open sidechain.
@RoutePage()
class ChainMorePage extends ViewModelWidget<HostedChainViewModel> {
  const ChainMorePage({super.key});

  @override
  Widget build(BuildContext context, HostedChainViewModel viewModel) {
    final model = viewModel;
    final tabs = AutoTabsRouter.of(context);
    final index = ShellTabIndex.of(model.module);
    MoreItem tab(String label, SailSVGAsset icon, int target, {bool needsNode = true}) => MoreItem(
      label,
      icon,
      needsNode && !model.running ? null : () async => tabs.setActiveIndex(target),
    );

    final downloads = GetIt.I.isRegistered<DownloadProvider>() ? GetIt.I.get<DownloadProvider>() : null;
    return ListenableBuilder(
      listenable: Listenable.merge([?downloads]),
      builder: (context, _) => MoreView(
        top: ModernCard(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ChainStatusBar(
            chain: () => model.chain,
            leading: [
              ?model.module.statusBarSegment(context, openChainTab: (n) => tabs.setActiveIndex(index.chainTab(n))),
            ],
            inCard: true,
            onOpenBundles: () {
              withdrawalExplorerView.value = 0;
              tabs.setActiveIndex(index.withdrawalExplorer);
            },
          ),
        ),
        groups: (context) => {
          model.module.appName: [
            tab('Explorer', SailSVGAsset.search, index.explorer),
            for (final t in hostedTabs(model.module).where((t) => t.chainTab))
              tab(t.label, t.icon ?? SailSVGAsset.layers, t.group.first),
            tab('Console', SailSVGAsset.iconTerminal, index.console),
            tab('Settings', SailSVGAsset.settings, index.settings),
          ],
          if (model.module.tools.isNotEmpty)
            'Tools': [
              for (final tool in model.module.tools)
                MoreItem(tool.label, tool.icon, () => showChainTool(model.module, tool)),
            ],
          'Parent Chain': [
            tab(ParentChainSubTabs.labels[0], SailSVGAsset.arrowRightLeft, index.parentChain, needsNode: false),
            tab(ParentChainSubTabs.labels[1], SailSVGAsset.layers, index.withdrawalExplorer, needsNode: false),
            tab(ParentChainSubTabs.labels[2], SailSVGAsset.pickaxe, index.bmm, needsNode: false),
          ],
          'Node': [
            if (model.running || model.starting)
              MoreItem(
                'Stop ${model.chain.name}',
                SailSVGAsset.stop,
                () => tryOrToast(context, 'Could not stop ${model.chain.name}', model.stop),
              )
            else if (sidechainNodeStep(context, model.chain) case final step?)
              MoreItem(
                step.label,
                step.label.startsWith('Download') ? SailSVGAsset.download : SailSVGAsset.play,
                step.run,
              ),
            MoreItem('Node Settings', SailSVGAsset.settings, () => model.openNodeSettings(context)),
            if (model.module.hasConfEditor)
              MoreItem('Edit Configuration', SailSVGAsset.iconPen, () async => model.editConf()),
            if (modernChainEditable(model.module))
              MoreItem(
                'Edit Homepage',
                SailSVGAsset.house,
                model.running && homepageEditable(context, model.module)
                    ? () async {
                        tabs.setActiveIndex(index.homepage);
                        model.editHomepage();
                      }
                    : null,
              ),
            MoreItem('View Logs', SailSVGAsset.menu, () async => model.viewLogs()),
            MoreItem('Debug Window', SailSVGAsset.bug, () => model.openDebugWindow(context)),
            if (hasDesktopWindow && EmbeddedChain.of(context))
              MoreItem(
                'Open in a New Window',
                SailSVGAsset.externalLink,
                () => GetIt.I.get<SidechainWindows>().openRailChainInWindow(),
              ),
            MoreItem('About ${model.chain.name}', SailSVGAsset.info, () => showChainAbout(context, model.chain)),
          ],
        },
      ),
    );
  }
}
