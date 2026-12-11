import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// What the wallet menu shows under the name of a wallet and at the right of its row.
class WalletMenuSummary {
  /// Such as "Bitcoin and 2 sidechains".
  final String subtitle;

  /// The total of every account of the wallet, with no unit. Null when no balance is known.
  final String? total;
  final String unit;

  const WalletMenuSummary({required this.subtitle, this.total, this.unit = ''});
}

/// One more action at the end of the wallet menu.
class WalletMenuAction {
  final SailSVGAsset icon;
  final String label;
  final VoidCallback onSelected;

  const WalletMenuAction({required this.icon, required this.label, required this.onSelected});
}

/// Dropdown widget for wallet selection using SailDropdownButton
class WalletDropdown extends StatelessWidget {
  final WalletMetadata? currentWallet;
  final List<WalletMetadata> availableWallets;
  final Function(String walletId) onWalletSelected;
  final VoidCallback onCreateWallet;
  final Function(WalletMetadata wallet)? onEditWallet;

  /// Wallets that hold something the user still has to act on.
  final Set<String> walletsNeedingAttention;

  /// Replaces the menu while no wallet exists, and reads "No wallet". Null
  /// keeps "Create new wallet".
  final ({VoidCallback onGenerate, VoidCallback onPasteSeed, VoidCallback onImportDescriptor})? noWalletActions;

  /// The line and the total of each wallet, by wallet id. Non-null lists every wallet, the active one with a
  /// check, and an Edit on each row.
  final Map<String, WalletMenuSummary>? summaries;

  /// The actions after "Create new wallet" while a wallet exists.
  final List<WalletMenuAction> moreActions;

  /// The widest the trigger grows. Infinity fills the parent.
  final double maxWidth;

  const WalletDropdown({
    super.key,
    required this.currentWallet,
    required this.availableWallets,
    required this.onWalletSelected,
    required this.onCreateWallet,
    this.onEditWallet,
    this.walletsNeedingAttention = const {},
    this.noWalletActions,
    this.summaries,
    this.moreActions = const [],
    this.maxWidth = 200,
  });

  @override
  Widget build(BuildContext context) {
    final empty = availableWallets.isEmpty ? noWalletActions : null;
    if (SailStyleValues.phoneLayout(context)) {
      return _PhoneWalletButton(dropdown: this);
    }
    final summaries = this.summaries;
    if (summaries != null) {
      return _summaryDropdown(context, summaries, empty);
    }

    return SizedBox(
      width: maxWidth,
      child: SailDropdownButton<String>(
        key: ValueKey(
          'wallet_dropdown_${currentWallet?.id}_${currentWallet?.gradient.backgroundSvg}',
        ),
        value: currentWallet?.id,
        hint: empty == null ? null : 'No wallet',
        neutralHint: empty != null,
        hideCurrentlySelectedFromList: true,
        items: availableWallets
            .map(
              (wallet) => SailDropdownItem<String>(
                key: ValueKey(
                  'wallet_item_${wallet.id}_${wallet.gradient.backgroundSvg}',
                ),
                value: wallet.id,
                triggerChild: _WalletRow(
                  wallet: wallet,
                  attention: walletsNeedingAttention.contains(wallet.id),
                  compact: true,
                ),
                child: _WalletRow(
                  wallet: wallet,
                  attention: walletsNeedingAttention.contains(wallet.id),
                  onEdit: onEditWallet != null && wallet.id != currentWallet?.id
                      ? () async => onEditWallet!(wallet)
                      : null,
                ),
              ),
            )
            .toList(),
        onChanged: (walletId) async {
          if (walletId != null && walletId != currentWallet?.id) {
            onWalletSelected(walletId);
          }
        },
        menuChildren: [
          if (availableWallets.any((wallet) => wallet.id != currentWallet?.id))
            Divider(key: const Key('wallet_menu_divider'), height: 9, color: SailTheme.of(context).colors.divider),
          if (onEditWallet != null && currentWallet != null)
            SailMenuItem(
              onSelected: () async => onEditWallet!(currentWallet!),
              child: Row(
                children: [
                  WalletBlobAvatar(gradient: currentWallet!.gradient, size: 24),
                  const SizedBox(width: 12),
                  SailText.primary13('Edit ${currentWallet!.name}'),
                ],
              ),
            ),
          if (empty == null)
            _MenuAction(icon: SailSVGAsset.plus, label: 'Create new wallet', onSelected: onCreateWallet)
          else ...[
            _MenuAction(icon: SailSVGAsset.plus, label: 'Generate wallet', onSelected: empty.onGenerate),
            _MenuAction(icon: SailSVGAsset.clipboardPaste, label: 'Paste seed phrase', onSelected: empty.onPasteSeed),
            _MenuAction(icon: SailSVGAsset.download, label: 'Import descriptor', onSelected: empty.onImportDescriptor),
          ],
        ],
      ),
    );
  }
}

extension on WalletDropdown {
  Widget _summaryDropdown(
    BuildContext context,
    Map<String, WalletMenuSummary> summaries,
    ({VoidCallback onGenerate, VoidCallback onPasteSeed, VoidCallback onImportDescriptor})? empty,
  ) {
    final theme = SailTheme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: SailDropdownButton<String>(
        key: ValueKey('wallet_dropdown_${currentWallet?.id}_${currentWallet?.gradient.backgroundSvg}'),
        value: currentWallet?.id,
        hint: empty == null ? null : 'No wallet',
        neutralHint: empty != null,
        itemHeight: 52,
        items: [
          for (final wallet in availableWallets)
            SailDropdownItem<String>(
              key: ValueKey('wallet_item_${wallet.id}_${wallet.gradient.backgroundSvg}'),
              value: wallet.id,
              triggerChild: SailText.primary13(wallet.name, maxLines: 1),
              child: _SummaryRow(
                wallet: wallet,
                summary: summaries[wallet.id],
                active: wallet.id == currentWallet?.id,
                attention: walletsNeedingAttention.contains(wallet.id),
                onEdit: onEditWallet == null ? null : () async => onEditWallet!(wallet),
              ),
            ),
        ],
        onChanged: (walletId) async {
          if (walletId != null && walletId != currentWallet?.id) {
            onWalletSelected(walletId);
          }
        },
        menuChildren: [
          if (availableWallets.isNotEmpty)
            Divider(key: const Key('wallet_menu_divider'), height: 9, color: theme.colors.divider),
          if (empty == null) ...[
            _MenuAction(icon: SailSVGAsset.plus, label: 'Create new wallet', onSelected: onCreateWallet, plain: true),
            for (final action in moreActions)
              _MenuAction(icon: action.icon, label: action.label, onSelected: action.onSelected, plain: true),
          ] else ...[
            _MenuAction(icon: SailSVGAsset.plus, label: 'Generate wallet', onSelected: empty.onGenerate, plain: true),
            _MenuAction(
              icon: SailSVGAsset.clipboardPaste,
              label: 'Paste seed phrase',
              onSelected: empty.onPasteSeed,
              plain: true,
            ),
            _MenuAction(
              icon: SailSVGAsset.download,
              label: 'Import descriptor',
              onSelected: empty.onImportDescriptor,
              plain: true,
            ),
          ],
        ],
      ),
    );
  }
}

/// A wallet in the menu: picture, name, line, total, a check on the active one, and Edit.
class _SummaryRow extends StatelessWidget {
  final WalletMetadata wallet;
  final WalletMenuSummary? summary;
  final bool active;
  final bool attention;
  final Future<void> Function()? onEdit;

  const _SummaryRow({
    required this.wallet,
    required this.summary,
    required this.active,
    required this.attention,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final summary = this.summary;
    final total = summary?.total;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: active ? theme.colors.backgroundSecondary : null,
        borderRadius: theme.chrome.radius,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          key: ValueKey('wallet_row_${wallet.id}_${wallet.gradient.backgroundSvg}'),
          children: [
            WalletBlobAvatar(
              key: ValueKey('wallet_avatar_${wallet.id}_${wallet.gradient.backgroundSvg}'),
              gradient: wallet.gradient,
              size: 28,
            ),
            const SizedBox(width: 12),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SailText.primary13(wallet.name, bold: true),
                    if (attention) ...[
                      const SizedBox(width: 8),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: theme.colors.error, shape: BoxShape.circle),
                      ),
                    ],
                  ],
                ),
                if (summary != null) SailText.primary12(summary.subtitle, color: theme.colors.textSecondary),
              ],
            ),
            const SizedBox(width: 24),
            const Spacer(),
            if (total != null)
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SailText.primary13(total, bold: true),
                  if (summary!.unit.isNotEmpty) SailText.primary12(summary.unit, color: theme.colors.textSecondary),
                ],
              ),
            SizedBox(
              width: 28,
              child: active
                  ? Align(
                      alignment: Alignment.centerRight,
                      child: SailSVG.fromAsset(SailSVGAsset.check, width: 14, height: 14, color: theme.colors.text),
                    )
                  : null,
            ),
            if (onEdit != null) ...[
              const SizedBox(width: 12),
              SailTappable(
                onTap: onEdit!,
                child: SailText.primary12('Edit', color: theme.colors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MenuAction extends StatelessWidget {
  final SailSVGAsset icon;
  final String label;
  final VoidCallback onSelected;

  /// True draws the icon with no round fill.
  final bool plain;

  const _MenuAction({required this.icon, required this.label, required this.onSelected, this.plain = false});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailMenuItem(
      onSelected: () async => onSelected(),
      child: plain
          ? Row(
              children: [
                const SizedBox(width: 4),
                SailSVG.fromAsset(icon, width: 16, height: 16, color: theme.colors.text),
                const SizedBox(width: 12),
                SailText.primary13(label, bold: true),
              ],
            )
          : _ActionLabel(icon: icon, label: label),
    );
  }
}

class _ActionLabel extends StatelessWidget {
  final SailSVGAsset icon;
  final String label;

  const _ActionLabel({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(shape: BoxShape.circle, color: theme.colors.formField),
          child: Center(
            child: SailSVG.fromAsset(icon, width: 14, height: 14, color: theme.colors.text),
          ),
        ),
        const SizedBox(width: 12),
        SailText.primary13(label),
      ],
    );
  }
}

class _WalletRow extends StatelessWidget {
  final WalletMetadata wallet;
  final bool attention;
  final bool compact;
  final Future<void> Function()? onEdit;

  const _WalletRow({required this.wallet, required this.attention, this.compact = false, this.onEdit});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Row(
      key: ValueKey('wallet_row_${wallet.id}_${wallet.gradient.backgroundSvg}'),
      children: [
        WalletBlobAvatar(
          key: ValueKey('wallet_avatar_${wallet.id}_${wallet.gradient.backgroundSvg}'),
          gradient: wallet.gradient,
          size: 24,
        ),
        const SizedBox(width: 12),
        if (compact) Expanded(child: SailText.primary13(wallet.name, maxLines: 1)) else SailText.primary13(wallet.name),
        if (attention) ...[
          const SizedBox(width: 8),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: theme.colors.error,
              shape: BoxShape.circle,
            ),
          ),
        ],
        if (onEdit != null) ...[
          // A menu row lays out unbounded while the menu measures
          // its width, and a flex child throws there.
          const SizedBox(width: 12),
          SailTappable(
            onTap: onEdit!,
            child: SailText.primary12('Edit', color: theme.colors.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// The phone form of [WalletDropdown]: a small button that opens the wallet menu as a sheet.
class _PhoneWalletButton extends StatelessWidget {
  final WalletDropdown dropdown;

  const _PhoneWalletButton({required this.dropdown});

  Future<void> _open(BuildContext context) async {
    final d = dropdown;
    final empty = d.availableWallets.isEmpty ? d.noWalletActions : null;
    final others = d.availableWallets.where((w) => w.id != d.currentWallet?.id).toList();
    final theme = SailTheme.of(context);

    Widget row(BuildContext sheet, {required Widget child, required VoidCallback onTap}) => SailTappable(
      onTap: () async {
        Navigator.of(sheet).pop();
        onTap();
      },
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerLeft,
        child: child,
      ),
    );

    await showThemedDialog<void>(
      context: context,
      builder: (sheet) => Dialog(
        backgroundColor: SailColorScheme.transparent,
        child: SailCard(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (others.isNotEmpty)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colors.background,
                      borderRadius: theme.chrome.radius,
                      border: Border.all(color: theme.colors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final wallet in others)
                          row(
                            sheet,
                            onTap: () => d.onWalletSelected(wallet.id),
                            child: _WalletRow(
                              wallet: wallet,
                              attention: d.walletsNeedingAttention.contains(wallet.id),
                              onEdit: d.onEditWallet == null
                                  ? null
                                  : () async {
                                      Navigator.of(sheet).pop();
                                      d.onEditWallet!(wallet);
                                    },
                            ),
                          ),
                      ],
                    ),
                  ),
                if (d.onEditWallet != null && d.currentWallet != null)
                  row(
                    sheet,
                    onTap: () => d.onEditWallet!(d.currentWallet!),
                    child: Row(
                      children: [
                        WalletBlobAvatar(gradient: d.currentWallet!.gradient, size: 24),
                        const SizedBox(width: 12),
                        SailText.primary13('Edit ${d.currentWallet!.name}'),
                      ],
                    ),
                  ),
                if (empty == null)
                  row(
                    sheet,
                    onTap: d.onCreateWallet,
                    child: const _ActionLabel(icon: SailSVGAsset.plus, label: 'Create new wallet'),
                  )
                else ...[
                  row(
                    sheet,
                    onTap: empty.onGenerate,
                    child: const _ActionLabel(icon: SailSVGAsset.plus, label: 'Generate wallet'),
                  ),
                  row(
                    sheet,
                    onTap: empty.onPasteSeed,
                    child: const _ActionLabel(icon: SailSVGAsset.clipboardPaste, label: 'Paste seed phrase'),
                  ),
                  row(
                    sheet,
                    onTap: empty.onImportDescriptor,
                    child: const _ActionLabel(icon: SailSVGAsset.download, label: 'Import descriptor'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final current = dropdown.currentWallet;
    final noWallet = dropdown.availableWallets.isEmpty && dropdown.noWalletActions != null;
    return SailTappable(
      onTap: () async => _open(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: theme.colors.border),
          borderRadius: theme.chrome.radius,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
          child: SailRow(
            spacing: SailStyleValues.padding08,
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: noWallet || current == null
                    ? SailText.primary12('No wallet', color: theme.colors.textSecondary)
                    : SailText.primary12(current.name),
              ),
              SailSVG.fromAsset(SailSVGAsset.chevronDown, color: theme.colors.text, width: 13),
            ],
          ),
        ),
      ),
    );
  }
}
