import 'dart:async';

import 'package:bitwindow/pages/sidechain_activation_management_page.dart';
import 'package:bitwindow/pages/sidechains/make_deposit_tab.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

const double _rowHeight = 22;

/// The width of the slot number column, so the names line up.
const double _numberWidth = 36;

/// The slot number of a row, such as "9:".
Widget _number(int slot, Color? color, {bool bold = false}) => SizedBox(
  width: _numberWidth,
  child: bold ? _selectedText('$slot:') : SailText.primary12('$slot:', monospace: true, color: color),
);

/// The weight of the selected row; the monospace font hardly shows a lighter bold.
const selectedSlotWeight = FontWeight.w800;

Widget _selectedText(String text) => Builder(
  builder: (context) {
    final theme = SailTheme.of(context);
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: SailStyleValues.twelve.copyWith(
        color: theme.colors.text,
        fontWeight: selectedSlotWeight,
        fontFamily: theme.chrome.textFamily(monospace: true),
      ),
    );
  },
);

/// Every sidechain slot, one row each: number, name and escrow balance.
class SidechainSlotList extends ViewModelWidget<SidechainsViewModel> {
  /// False lists the active slots only.
  final bool showInactive;

  /// True ends the list with the Add / Remove button.
  final bool addRemove;

  /// True lets a click select the slot of the Sidechains tab.
  final bool selectable;

  /// True shows the Download, Open or Exit button of each slot.
  final bool nodeButtons;

  const SidechainSlotList({
    super.key,
    this.showInactive = true,
    this.addRemove = true,
    this.selectable = true,
    this.nodeButtons = false,
  });

  @override
  Widget build(BuildContext context, SidechainsViewModel viewModel) {
    final theme = SailTheme.of(context);
    final formatter = GetIt.I<FormatterProvider>();
    final sidechains = viewModel.sidechains;
    final slots = [
      for (var slot = 0; slot < sidechains.length; slot++)
        if (showInactive || sidechains[slot] != null) slot,
    ];
    final selected = viewModel.selectedSlot;
    final phone = SailStyleValues.phoneLayout(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: DecoratedBox(
            decoration: theme.chrome.panel(theme.colors),
            child: ListenableBuilder(
              listenable: formatter,
              builder: (context, _) => slots.isEmpty
                  ? Center(child: SailText.secondary12('No active sidechains'))
                  : ListView.builder(
                      key: const ValueKey('sidechain_slot_list'),
                      itemCount: slots.length,
                      itemExtent: phone ? 40 : _rowHeight,
                      itemBuilder: (context, index) {
                        final slot = slots[index];
                        return _SlotListRow(
                          slot: slot,
                          viewModel: viewModel,
                          selectable: selectable && !phone,
                          selected: selectable && !phone && slot == selected,
                          formatter: formatter,
                          nodeButtons: nodeButtons,
                        );
                      },
                    ),
            ),
          ),
        ),
        if (addRemove) ...[
          const SailSpacing(SailStyleValues.padding08),
          SailButton(
            label: 'Add / Remove',
            variant: ButtonVariant.secondary,
            onPressed: viewModel.sidechainManagementUnavailable
                ? null
                : () => showSidechainActivationManagementModal(context),
          ),
        ],
      ],
    );
  }
}

class _SlotListRow extends StatefulWidget {
  final int slot;
  final SidechainsViewModel viewModel;
  final bool selectable;
  final bool selected;
  final FormatterProvider formatter;
  final bool nodeButtons;

  const _SlotListRow({
    required this.slot,
    required this.viewModel,
    required this.selectable,
    required this.selected,
    required this.formatter,
    required this.nodeButtons,
  });

  @override
  State<_SlotListRow> createState() => _SlotListRowState();
}

class _SlotListRowState extends State<_SlotListRow> {
  bool hovered = false;

  void _showMenu(Offset position) {
    final items = widget.viewModel.menuItems(context, widget.slot);
    if (items.isEmpty) {
      return;
    }
    unawaited(
      showSailMenu(
        context: context,
        preferredAnchorPoint: position,
        menu: SailMenu(items: items),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final colors = theme.colors;
    final viewModel = widget.viewModel;
    final slot = widget.slot;
    final overview = viewModel.sidechains[slot];
    final phone = SailStyleValues.phoneLayout(context);

    if (overview == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding08),
        child: Row(
          children: [
            const SizedBox(width: 13),
            _number(slot, colors.textTertiary),
            SailText.primary12('Inactive', color: colors.textTertiary),
          ],
        ),
      );
    }

    final status = viewModel.statusFor(slot);
    final button = widget.nodeButtons && !phone ? _nodeButton(context, viewModel, slot) : null;
    final selection = theme.chrome.tableSelection ?? colors.formField;
    final shade = slotShade(theme, slot);
    final title = overview.info.title;
    return MouseRegion(
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: Listener(
        onPointerDown: widget.selectable ? (_) => viewModel.selectSlot(slot) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: phone ? () => unawaited(showDepositModal(context, slot, title)) : null,
          onDoubleTap: phone ? null : () => unawaited(viewModel.openOrDownload(context, slot)),
          onSecondaryTapDown: (details) => _showMenu(details.globalPosition),
          onLongPressStart: (details) => _showMenu(details.globalPosition),
          child: Container(
            key: ValueKey('slot_row_$slot'),
            // A chain row keeps its colour when selected, and shows the selection in bold.
            color: widget.selected && shade == null
                ? selection
                : hovered && !widget.selected
                ? Color.alphaBlend(selection.withValues(alpha: 0.5), shade ?? const Color(0x00000000))
                : shade,
            padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding08),
            child: Row(
              children: [
                SizedBox(
                  width: 13,
                  child: status == null
                      ? null
                      : SailTooltip(
                          message: status.detail == null ? status.label : '${status.label} ${status.detail}',
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SailStatusDot(tone: status.tone),
                          ),
                        ),
                ),
                _number(slot, null, bold: widget.selected),
                Expanded(
                  child: widget.selected
                      ? _selectedText(title)
                      : SailText.primary12(title, monospace: true, maxLines: 1),
                ),
                if (button != null) ...[const SizedBox(width: SailStyleValues.padding08), button],
                const SizedBox(width: SailStyleValues.padding08),
                if (widget.selected)
                  _selectedText(widget.formatter.formatSats(overview.info.balanceSatoshi.toInt()))
                else
                  SailText.primary12(
                    widget.formatter.formatSats(overview.info.balanceSatoshi.toInt()),
                    monospace: true,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The menu bar colour of the window of the chain in [slot], so each row of the list wears its chain's colour.
/// Null in Modern, and for a slot whose chain this app does not know.
Color? slotShade(SailThemeData theme, int slot) {
  if (!theme.isClassic) {
    return null;
  }
  final chain = Sidechain.fromSlot(slot);
  if (chain == null) {
    return null;
  }
  return classicMenuBar(chain.windowColor ?? classicHighlight, dark: !theme.isLightMode());
}

/// The node button of [slot], or the in-app run button when the chain runs in this app.
Widget? _nodeButton(BuildContext context, SidechainsViewModel viewModel, int slot) {
  if (viewModel.nodeButton(context, slot) case final button?) {
    return button;
  }
  final appRun = viewModel.appRunButton(slot);
  if (appRun == null) {
    return null;
  }
  return SailButton(
    label: appRun.label,
    variant: ButtonVariant.outline,
    small: true,
    insideTable: true,
    loading: appRun.run == null,
    onPressed: appRun.run,
  );
}
