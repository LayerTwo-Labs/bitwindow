import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/main.dart' show SubWindowTypes;
import 'package:bitwindow/pages/sidechain_host_page.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/sidechains/sidechain_window.dart';
import 'package:bitwindow/widgets/hash_calculator_modal.dart';
import 'package:bitwindow/widgets/open_tool.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';

/// The menus of a chain window, after the Qt sidechain wallet: File, View, Tools, Settings and Help.
/// [editing] disables the items that leave the home page while it is being edited.
List<PlatformMenuItem> chainMenus({
  required BuildContext context,
  required HostedChainViewModel model,
  required TabsRouter tabs,
  required List<ChainEntry> others,
  bool editing = false,
}) {
  final module = model.module;
  final name = model.chain.name;
  final index = ShellTabIndex.of(module);
  final windows = GetIt.I.get<SidechainWindows>();
  void open(int tab) => tabs.setActiveIndex(tab);
  VoidCallback? navigate(VoidCallback run) => editing ? null : run;
  VoidCallback? whenRunning(VoidCallback run) => model.running && !editing ? run : null;
  PlatformMenuItem item(String label, VoidCallback? run, {MenuSerializableShortcut? shortcut}) =>
      PlatformMenuItem(label: label, onSelected: run, shortcut: shortcut);
  PlatformMenuItemGroup group(List<PlatformMenuItem> members) => PlatformMenuItemGroup(members: members);

  final top = hostedTabs(module);
  return [
    PlatformMenu(
      label: 'File',
      menus: [
        group([
          if (model.running || model.starting)
            item('Stop $name', () => unawaited(model.stop()))
          else if (model.chain.isDownloaded)
            item('Start $name', () => unawaited(model.start()))
          else
            item('Download $name', () => unawaited(model.download(context))),
        ]),
        group([
          item('All Sidechains', () => unawaited(windows.showSidechains())),
          if (others.isEmpty) item('No Other Sidechains Running', null),
          for (final entry in others)
            item(
              entry.problem == null ? entry.module.chain.name : '${entry.module.chain.name} (failed to start)',
              () => unawaited(windows.open(entry.module.chain)),
            ),
        ]),
        group([
          item(
            'Exit',
            () => unawaited(GetIt.I.get<SidechainWindows>().closeWindow()),
            shortcut: const SingleActivator(LogicalKeyboardKey.keyQ, meta: true),
          ),
        ]),
      ],
    ),
    PlatformMenu(
      label: 'View',
      menus: [
        PlatformMenu(
          label: top.firstWhere((t) => t.parentChain).label,
          menus: [
            for (final (n, label) in ParentChainSubTabs.labels.indexed)
              item(label, navigate(() => open(index.parentChainTabs[n]))),
          ],
        ),
        group([
          for (final tab in top.where((t) => !t.chainTab && !t.parentChain))
            item(tab.label, whenRunning(() => open(tab.group.first))),
        ]),
        if (index.chainTabCount > 0)
          group([
            for (final tab in top.where((t) => t.chainTab)) item(tab.label, whenRunning(() => open(tab.group.first))),
          ]),
      ],
    ),
    PlatformMenu(
      label: 'Tools',
      menus: [
        group([
          item('Hash Calculator', () => unawaited(showHashCalculator(context))),
          for (final tool in module.tools) item(tool.label, () => unawaited(showChainTool(module, tool))),
          item('Block Explorer', whenRunning(() => open(index.explorer))),
          item('View Logs', model.viewLogs),
        ]),
      ],
    ),
    PlatformMenu(
      label: 'Settings',
      menus: [
        group([
          item('Node Settings', () => unawaited(model.openNodeSettings(context))),
          if (module.hasConfEditor) item('Edit Configuration', model.editConf),
          item(
            'Edit Home Page',
            homepageEditable(context, module)
                ? whenRunning(() {
                    open(index.homepage);
                    model.editHomepage();
                  })
                : null,
          ),
        ]),
        group([item('Options...', whenRunning(() => open(index.settings)))]),
      ],
    ),
    PlatformMenu(
      label: 'Help',
      menus: [
        group([
          item(
            'Debug Window',
            () => unawaited(model.openDebugWindow(context)),
            shortcut: const SingleActivator(LogicalKeyboardKey.keyD, meta: true, shift: true),
          ),
          item('Command-Line Options', null),
        ]),
        group([item('About $name', () => unawaited(showChainAbout(context, model.chain)))]),
        group([
          item('Documentation', () => unawaited(openUrl(Uri.parse('https://drivechain.info')))),
          item(
            'Report Issue',
            () => unawaited(openUrl(Uri.parse('https://github.com/LayerTwo-Labs/drivechain-frontends/issues'))),
          ),
        ]),
      ],
    ),
  ];
}

/// The keyboard menu bar of a chain window. It rebuilds its menus only when the chain state or the other chains change.
class ChainMenuBar extends StatefulWidget {
  final HostedChainViewModel model;
  final TabsRouter tabs;
  final Widget child;

  const ChainMenuBar({super.key, required this.model, required this.tabs, required this.child});

  @override
  State<ChainMenuBar> createState() => _ChainMenuBarState();
}

class _ChainMenuBarState extends State<ChainMenuBar> {
  final ChainEntriesViewModel _entries = ChainEntriesViewModel();
  List<PlatformMenuItem>? _menus;
  String? _key;

  @override
  void initState() {
    super.initState();
    _entries.addListener(_redraw);
  }

  void _redraw() => setState(() {});

  @override
  void dispose() {
    _entries.removeListener(_redraw);
    _entries.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final others = [
      for (final entry in _entries.entries())
        if (entry.module != model.module) entry,
    ];
    final editing = GetIt.I.get<SidechainHomepageProvider>().editing;
    final key = [
      editing,
      homepageEditable(context, model.module),
      model.running,
      model.starting,
      model.chain.isDownloaded,
      for (final entry in others) '${entry.module.chain.registryKey}:${entry.problem != null}',
    ].join(',');
    if (key != _key || _menus == null) {
      _key = key;
      _menus = chainMenus(context: context, model: model, tabs: widget.tabs, others: others, editing: editing);
    }
    return SailMenuBar(menus: _menus!, child: widget.child);
  }
}

/// Shows the hash calculator.
Future<void> showHashCalculator(BuildContext context) => _showTool(context, 'Hash Calculator', const HashCalculator());

/// Opens a tool that only [module] has, in a window of its own.
Future<void> showChainTool(SidechainModule module, ChainTool tool) => GetIt.I.get<WindowProvider>().open(
  SubWindowTypes.chainTool(tool.label),
  arguments: {'chain': module.chain.registryKey, 'tool': tool.label},
);

/// The page of the window of a chain tool.
class ChainToolPage extends StatelessWidget {
  final String chain;
  final String label;

  const ChainToolPage({super.key, required this.chain, required this.label});

  @override
  Widget build(BuildContext context) {
    final page = hostedModuleByKey(chain)!.tools.firstWhere((t) => t.label == label).page;
    return context.sailTheme.isClassic
        ? SingleChildScrollView(padding: const EdgeInsets.all(SailStyleValues.padding12), child: page)
        : page;
  }
}

Future<void> _showTool(BuildContext context, String title, Widget page) => context.sailTheme.isClassic
    ? showThemedDialog(
        context: context,
        builder: (context) => SailDialog(
          title: title,
          maxWidth: 900,
          maxHeight: 720,
          withCloseButton: true,
          child: page,
        ),
      )
    : pushModernTool(context, page);

/// Shows the name, version and source of [chain].
Future<void> showChainAbout(BuildContext context, Sidechain chain) => !context.sailTheme.isClassic
    ? ModernColumns.show(
        context,
        id: 'chain_about',
        (context, close) => ModernPanel(
          title: 'About ${chain.name}',
          close: close,
          children: [
            ModernText(chain.description, maxLines: 12),
            const SizedBox(height: 8),
            ModernValueRow('Version', chain.version),
            ModernValueRow('Sidechain Slot', '${chain.slot}'),
            ModernRow(
              icon: SailSVGAsset.externalLink,
              title: 'View Source Code',
              subtitle: chain.repoUrl,
              subtitleLines: 3,
              onTap: () => openUrl(Uri.parse(chain.repoUrl)),
            ),
          ],
        ),
      )
    : showThemedDialog(
        context: context,
        builder: (context) => SailDialog(
          title: 'About ${chain.name}',
          maxWidth: 520,
          maxHeight: 360,
          withCloseButton: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailText.primary13(chain.description),
              const SizedBox(height: SailStyleValues.padding12),
              SailText.secondary13('Version ${chain.version} · sidechain slot ${chain.slot}'),
              const SizedBox(height: SailStyleValues.padding12),
              SailText.secondary12(chain.repoUrl),
              const SizedBox(height: SailStyleValues.padding08),
              SailButton(
                label: 'View Source Code',
                variant: ButtonVariant.link,
                onPressed: () => openUrl(Uri.parse(chain.repoUrl)),
              ),
            ],
          ),
        ),
      );
