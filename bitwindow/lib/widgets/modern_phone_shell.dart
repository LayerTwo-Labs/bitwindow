import 'dart:async';

import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/modern_top_bar.dart';
import 'package:bitwindow/widgets/node_panel.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:sidechain_core/providers/price_provider.dart';

/// The phone layout: the chain picker at the top, the page, and the floating tab bar.
class ModernPhoneShell extends StatefulWidget {
  final ChainNavActions actions;

  /// False shows L1 alone, for a network with no sidechains.
  final bool sidechains;

  /// The name of the open wallet, or null for none.
  final String? walletName;
  final VoidCallback onSearch;

  /// Opens the wallet menu.
  final VoidCallback onWallet;

  /// Hides the header and the tab bar, while the user edits the home page.
  final bool locked;
  final Widget child;

  const ModernPhoneShell({
    super.key,
    required this.actions,
    required this.sidechains,
    required this.walletName,
    required this.onSearch,
    required this.onWallet,
    this.locked = false,
    required this.child,
  });

  @override
  State<ModernPhoneShell> createState() => _ModernPhoneShellState();
}

class _ModernPhoneShellState extends State<ModernPhoneShell> with WidgetsBindingObserver {
  bool _keyboard = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboard = View.of(context).viewInsets.bottom > 0;
  }

  // The scaffold above removes the keyboard from MediaQuery.
  @override
  void didChangeMetrics() {
    final keyboard = View.of(context).viewInsets.bottom > 0;
    if (keyboard != _keyboard) {
      setState(() => _keyboard = keyboard);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ModernPhoneShell(:actions, :sidechains, :walletName, :onSearch, :onWallet, :locked, :child) = widget;
    final bars = !locked;
    final room = MediaQuery.sizeOf(context).width - 2 * modernGap - modernControlHeight;
    return Column(
      children: [
        if (bars)
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(modernGap, 8, modernGap, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ListenableBuilder(
                        listenable: chainListSources(actions.rail),
                        builder: (context, _) => _ChainPickerButton(
                          actions: actions,
                          walletName: walletName,
                          onTap: () => unawaited(
                            showChainPicker(context, actions, sidechains: sidechains, onWallet: onWallet),
                          ),
                        ),
                      ),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: GetIt.I.get<PriceProvider>(),
                    builder: (context, _) => switch (pricePillText(GetIt.I.get<PriceProvider>().usdPrice)) {
                      final text? when PricePill.widthOf(context, text) + 8 <= room - _pickerMin => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: PricePill(text: text),
                      ),
                      _ => const SizedBox.shrink(),
                    },
                  ),
                  const ModernBell(),
                ],
              ),
            ),
          ),
        Expanded(
          child: ModernTabPage(
            bar: bars && !_keyboard
                ? ListenableBuilder(
                    listenable: actions.rail,
                    builder: (context, _) => ModernTabBar(actions: actions, drivechain: sidechains, onSearch: onSearch),
                  )
                : null,
            child: MediaQuery.removePadding(
              context: context,
              removeTop: bars,
              removeBottom: bars && !_keyboard,
              child: child,
            ),
          ),
        ),
      ],
    );
  }
}

/// The width that the chain picker keeps before the header shows the price.
const double _pickerMin = 160;

SidechainModule? _openModule(ChainNavActions actions) {
  final chain = actions.headerChain;
  return chain == null ? null : hostedModules.firstWhere((m) => m.chain.registryKey == chain);
}

/// The tile of L1 with the state of the node.
class _L1Tile extends StatelessWidget {
  final bool selected;

  const _L1Tile({required this.selected});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<BottomNavViewModel>.reactive(
    viewModelBuilder: nodeStatusModel,
    builder: (context, model, _) => ChainTile.l1(selected: selected, tone: nodeStatus(model).tone),
  );
}

class _ChainPickerButton extends StatelessWidget {
  final ChainNavActions actions;
  final String? walletName;
  final VoidCallback onTap;

  const _ChainPickerButton({required this.actions, required this.walletName, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final module = _openModule(actions);
    return SelectionContainer.disabled(
      child: SailTappable(
        key: const ValueKey('phone_chain_picker'),
        onTap: () async => onTap(),
        borderRadius: BorderRadius.circular(12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            module == null ? const _L1Tile(selected: true) : ChainTile.of(module, selected: true),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: ModernText(module?.appName ?? activeTicker.name, bold: true)),
                      const SizedBox(width: 8),
                      SailSVG.fromAsset(SailSVGAsset.chevronDown, width: 11, height: 11, color: theme.colors.text),
                    ],
                  ),
                  ModernText(walletName ?? 'No wallet', size: 13, color: theme.colors.textSecondary),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The tab bar of a phone. The tabs stay the same on every chain. Search is a button of its own at the right.
class ModernTabBar extends StatelessWidget {
  final ChainNavActions actions;
  final bool drivechain;
  final VoidCallback onSearch;

  const ModernTabBar({super.key, required this.actions, required this.drivechain, required this.onSearch});

  @override
  Widget build(BuildContext context) {
    ModernTab page(ShellPage page) => ModernTab(
      key: ValueKey('phone_tab_${page.name}'),
      label: page.label,
      icon: page.icon,
      selected: !actions.onDrivechain && actions.page == page,
      onTap: () => actions.open(actions.headerChain, page),
    );
    return ModernTabRow(
      tabs: [
        page(ShellPage.home),
        page(ShellPage.activity),
        if (drivechain)
          ModernTab(
            key: const ValueKey('phone_tab_drivechain'),
            label: 'Drivechain',
            icon: SailSVGAsset.arrowRightLeft,
            selected: actions.onDrivechain,
            onTap: actions.openHeaderDrivechain,
          ),
        page(ShellPage.more),
      ],
      trailing: Semantics(
        button: true,
        label: 'Search',
        child: SailTappable(
          key: const ValueKey('phone_search'),
          onTap: () async => onSearch(),
          borderRadius: BorderRadius.circular(ModernTabRow.height / 2),
          child: Container(
            width: ModernTabRow.height,
            height: ModernTabRow.height,
            alignment: Alignment.center,
            decoration: ModernTabRow.decoration(context),
            child: SailSVG.fromAsset(
              SailSVGAsset.search,
              width: 20,
              height: 20,
              color: SailTheme.of(context).colors.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the chain picker: every chain with its balance, then the wallet and the node.
Future<void> showChainPicker(
  BuildContext context,
  ChainNavActions actions, {
  required bool sidechains,
  required VoidCallback onWallet,
}) => showThemedDialog<void>(
  context: context,
  builder: (sheet) => ModernSheet(
    child: _ChainPicker(
      actions: actions,
      sidechains: sidechains,
      onWallet: () {
        Navigator.of(sheet).pop();
        onWallet();
      },
      onNode: () {
        Navigator.of(sheet).pop();
        unawaited(showNodePanel(context, actions));
      },
      onChain: (chain) {
        Navigator.of(sheet).pop();
        actions.openHeaderChain(chain);
      },
    ),
  ),
);

class _ChainPicker extends StatelessWidget {
  final ChainNavActions actions;
  final bool sidechains;
  final VoidCallback onWallet;
  final VoidCallback onNode;
  final void Function(String? chain) onChain;

  const _ChainPicker({
    required this.actions,
    required this.sidechains,
    required this.onWallet,
    required this.onNode,
    required this.onChain,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final accounts = GetIt.I.isRegistered<AccountsProvider>() ? GetIt.I.get<AccountsProvider>() : null;
    final formatter = GetIt.I.get<FormatterProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([chainListSources(actions.rail), formatter, ?accounts]),
      builder: (context, _) {
        final groups = chainGroups();
        final selected = actions.headerChain;
        final wallet = GetIt.I.get<WalletReaderProvider>().activeWallet;
        final solana = solanaRow();

        String? balance(String key) {
          final account = accounts?.ownAccounts.firstWhereOrNull((a) => a.key == key);
          return account == null || !account.balanceKnown
              ? null
              : formatter.formatSats(account.balanceSats).replaceAll(' ${formatter.currentUnit.symbol}', '');
        }

        Widget chain(SidechainModule module, {required bool muted}) {
          final key = module.chain.registryKey;
          return _PickerRow(
            key: ValueKey('picker_$key'),
            leading: ChainTile.of(module, selected: selected == key, muted: muted),
            title: module.appName,
            muted: muted,
            selected: selected == key,
            value: balance(key),
            onTap: () => onChain(key),
          );
        }

        final divider = Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SizedBox(height: 1, child: ColoredBox(color: theme.colors.divider)),
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PickerRow(
                key: const ValueKey('picker_l1'),
                leading: _L1Tile(selected: selected == null),
                title: activeTicker.name,
                selected: selected == null,
                value: balance(bitcoinAccountKey),
                onTap: () => onChain(null),
              ),
              if (sidechains && (groups.yours.isNotEmpty || solana != null)) ...[
                divider,
                for (final module in groups.yours) chain(module, muted: false),
                if (solana != null)
                  _PickerRow(
                    key: const ValueKey('picker_solana'),
                    leading: const ChainTile(selected: false, icon: SolanaIcon()),
                    title: 'Solana',
                    value: switch (solana.balanceSats) {
                      final sats? => formatter.formatSats(sats).replaceAll(' ${formatter.currentUnit.symbol}', ''),
                      null => null,
                    },
                    icon: SailSVGAsset.externalLink,
                    onTap: () => unawaited(() async {
                      await openSolana(context, solana);
                      if (context.mounted) {
                        Navigator.of(context).pop();
                      }
                    }()),
                  ),
              ],
              if (sidechains && groups.available.isNotEmpty) ...[
                divider,
                for (final module in groups.available) chain(module, muted: true),
              ],
              divider,
              _PickerRow(
                key: const ValueKey('picker_wallet'),
                leading: wallet == null
                    ? SailSVG.fromAsset(SailSVGAsset.wallet, width: 18, height: 18, color: theme.colors.text)
                    : WalletBlobAvatar(gradient: wallet.gradient, size: 36),
                title: wallet?.name ?? 'No wallet',
                subtitle: switch (accounts?.allChains.totalSats) {
                  final sats? => formatter.formatSats(sats),
                  null => null,
                },
                chevron: true,
                onTap: onWallet,
              ),
              ViewModelBuilder<BottomNavViewModel>.reactive(
                viewModelBuilder: nodeStatusModel,
                builder: (context, model, _) {
                  final status = nodeStatus(model);
                  return _PickerRow(
                    key: const ValueKey('picker_node'),
                    leading: SailStatusDot(tone: status.tone),
                    title: 'Node',
                    subtitle: status.text,
                    chevron: true,
                    onTap: onNode,
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PickerRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String? subtitle;
  final String? value;
  final bool selected;
  final bool muted;
  final bool chevron;

  /// The icon at the right, in place of the check mark.
  final SailSVGAsset? icon;
  final VoidCallback onTap;

  const _PickerRow({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.value,
    this.selected = false,
    this.muted = false,
    this.chevron = false,
    this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailTappable(
      onTap: () async => onTap(),
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Row(
          children: [
            SizedBox(width: 40, child: Center(child: leading)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // A long value goes under the title when large text leaves no room beside it.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      ModernText(title, bold: selected, color: muted ? theme.colors.textSecondary : null),
                      if (value case final value?) FittedBox(fit: BoxFit.scaleDown, child: ModernText(value)),
                    ],
                  ),
                  if (subtitle case final subtitle?) ModernText(subtitle, size: 14, color: theme.colors.textSecondary),
                ],
              ),
            ),
            if (chevron)
              SailSVG.fromAsset(SailSVGAsset.chevronRight, width: 14, height: 14, color: theme.colors.textSecondary)
            else
              SizedBox(
                width: 28,
                child: icon != null
                    ? Align(
                        alignment: Alignment.centerRight,
                        child: SailSVG.fromAsset(icon!, width: 14, height: 14, color: theme.colors.textSecondary),
                      )
                    : selected
                    ? Align(
                        alignment: Alignment.centerRight,
                        child: SailSVG.fromAsset(SailSVGAsset.check, width: 14, height: 14, color: theme.colors.text),
                      )
                    : null,
              ),
          ],
        ),
      ),
    );
  }
}
