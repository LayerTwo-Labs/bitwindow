import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/edit_wallet_flow.dart';
import 'package:bitwindow/widgets/import_descriptor_dialog.dart';
import 'package:bitwindow/widgets/lock_wallet_action.dart';
import 'package:bitwindow/widgets/modern_top_bar.dart';
import 'package:bitwindow/widgets/no_wallet_card.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The providers that a list of the wallets reads.
Listenable walletMenuSources() => Listenable.merge([
  GetIt.I.get<WalletReaderProvider>(),
  GetIt.I.get<ForkProvider>(),
  GetIt.I.get<FormatterProvider>(),
  if (GetIt.I.isRegistered<AccountsProvider>()) GetIt.I.get<AccountsProvider>(),
]);

/// A wallet: its picture, name and total. A red dot marks a wallet with coins to claim.
class ModernWalletRow extends StatelessWidget {
  final WalletMetadata wallet;

  /// Names the wallet as the active one.
  final bool active;

  /// True shows a check, false shows nothing, and null shows a chevron.
  final bool? selected;
  final Future<void> Function() onTap;

  const ModernWalletRow({
    super.key,
    required this.wallet,
    this.active = false,
    this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final summary = walletMenuSummaries()?[wallet.id];
    final total = summary?.total;
    final watchOnly = summary != null && (GetIt.I.get<AccountsProvider>().walletTotals[wallet.id]?.watchOnly ?? false);
    final subtitle = [
      if (active) 'Active',
      if (watchOnly && total != null) 'Watch-only',
      if (total != null) '$total ${summary!.unit}' else ?summary?.subtitle,
    ].join(' · ');
    final picture = Stack(
      children: [
        WalletBlobAvatar(gradient: wallet.gradient, size: 44),
        if (GetIt.I.get<ForkProvider>().walletsWithClaims.contains(wallet.id))
          Positioned(
            right: 0,
            top: 0,
            child: Container(
              key: ValueKey('wallet_attention_${wallet.id}'),
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: SailTheme.of(context).colors.error,
                border: Border.all(color: SailTheme.of(context).colors.backgroundSecondary, width: 2),
              ),
            ),
          ),
      ],
    );
    return switch (selected) {
      final selected? => ModernChoiceRow(
        leading: picture,
        title: wallet.name,
        subtitle: subtitle,
        selected: selected,
        onTap: onTap,
      ),
      null => ModernRow(leading: picture, title: wallet.name, subtitle: subtitle, onTap: onTap),
    };
  }
}

/// The wallets to select from, then the wallet actions.
class ModernWalletMenu extends StatelessWidget {
  /// Closes the menu, then runs the action with a context that stays.
  final Future<void> Function(Future<void> Function(BuildContext context) action) leave;

  /// Opens the wallet with this id.
  final Future<void> Function(String id) onSelect;

  const ModernWalletMenu({super.key, required this.leave, required this.onSelect});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: walletMenuSources(),
    builder: (context, _) {
      final reader = GetIt.I.get<WalletReaderProvider>();
      final wallets = reader.availableWallets;
      final current = wallets.where((wallet) => wallet.id == reader.activeWalletId).firstOrNull;
      ModernRow action(
        SailSVGAsset icon,
        String title,
        Future<void> Function(BuildContext context) run, {
        Widget? trailing,
      }) => ModernRow(icon: icon, title: title, trailing: trailing, onTap: () => leave(run));
      if (wallets.isEmpty) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            action(SailSVGAsset.plus, 'Generate Wallet', openGenerateWallet),
            action(SailSVGAsset.clipboardPaste, 'Paste Seed Phrase', openPasteSeed),
            action(SailSVGAsset.fileText, 'Import Descriptor', showImportDescriptorDialog),
          ],
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final wallet in wallets)
            ModernWalletRow(
              key: ValueKey('wallet_menu_${wallet.id}'),
              wallet: wallet,
              selected: wallet.id == current?.id,
              onTap: () => leave((_) async {
                if (wallet.id != current?.id) {
                  await onSelect(wallet.id);
                }
              }),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SizedBox(height: 1, child: ColoredBox(color: SailTheme.of(context).colors.divider)),
          ),
          if (current != null) action(SailSVGAsset.iconPen, 'Edit Wallet', (context) => editWallet(context, current)),
          action(
            SailSVGAsset.plus,
            'Create New Wallet',
            (_) async => GetIt.I.get<AppRouter>().push(CreateAnotherWalletRoute()),
          ),
          if (reader.walletStateKnown && reader.encrypted)
            action(SailSVGAsset.shield, 'Lock Wallet', lockWalletNow, trailing: const SizedBox.shrink()),
        ],
      );
    },
  );
}

/// The wallet picker of the top bar. Its menu opens under it.
class ModernWalletPicker extends StatefulWidget {
  final WalletMetadata? wallet;
  final Future<void> Function(String id) onSelect;

  const ModernWalletPicker({super.key, required this.wallet, required this.onSelect});

  @override
  State<ModernWalletPicker> createState() => _ModernWalletPickerState();
}

class _ModernWalletPickerState extends State<ModernWalletPicker> {
  static const double _width = 384;

  final _menu = SailPopoverController();

  @override
  void dispose() {
    _menu.dispose();
    super.dispose();
  }

  Future<void> _leave(Future<void> Function(BuildContext context) action) async {
    _menu.hide();
    await action(context);
  }

  @override
  Widget build(BuildContext context) => SailPopover(
    controller: _menu,
    alignment: SailPopoverAlignment.end,
    offset: 8,
    borderRadius: BorderRadius.circular(modernCardRadius),
    popover: ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: _width,
        maxWidth: _width,
        maxHeight: MediaQuery.sizeOf(context).height - modernControlHeight - modernPageMargin * 2,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: modernCardPadding, vertical: 10),
        child: ModernWalletMenu(leave: _leave, onSelect: widget.onSelect),
      ),
    ),
    child: ModernWalletTrigger(wallet: widget.wallet, toggle: _menu.toggle),
  );
}

/// Opens the wallet menu as a sheet.
Future<void> showWalletMenu(BuildContext context, {required Future<void> Function(String id) onSelect}) =>
    showSailSidePanel(
      context,
      (_, close) => ModernPanel(
        title: 'Wallets',
        close: close,
        children: [
          ModernWalletMenu(
            onSelect: onSelect,
            leave: (action) async {
              await close();
              if (context.mounted) {
                await action(context);
              }
            },
          ),
        ],
      ),
    );
