import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// The cell padding of an account table.
const EdgeInsets accountCellPadding = EdgeInsets.symmetric(horizontal: SailStyleValues.padding08);

/// The width of a chain icon and the space after it.
const double chainIconWidth = 40;

/// The padding of the header over a cell with a chain icon, so the name lines up with the cells.
const EdgeInsets chainHeaderPadding = EdgeInsets.only(
  left: SailStyleValues.padding08 + chainIconWidth,
  right: SailStyleValues.padding08,
);

/// The grey box with the icon of a chain, at the left of a row.
class ChainIconBox extends StatelessWidget {
  final SailSVGAsset icon;

  const ChainIconBox({super.key, required this.icon});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
      alignment: Alignment.center,
      child: SailSVG.fromAsset(icon, width: 14, height: 14, color: theme.colors.text),
    );
  }
}

/// A bold name over a grey line, with a chain icon at the left when [icon] is set.
class ChainTitle extends StatelessWidget {
  final SailSVGAsset? icon;
  final String name;
  final String detail;

  const ChainTitle({super.key, this.icon, required this.name, required this.detail});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.primary13(name, bold: true, maxLines: 1),
        if (detail.isNotEmpty) SailText.primary12(detail, color: theme.colors.textSecondary, maxLines: 1),
      ],
    );
    if (icon == null) {
      return text;
    }
    return Row(
      children: [
        ChainIconBox(icon: icon!),
        const SizedBox(width: chainIconWidth - 28),
        Expanded(child: text),
      ],
    );
  }
}

/// The first cell of a row: [name] over [detail], after a chain icon when [icon] is set.
SailTableCell chainTitleCell({
  SailSVGAsset? icon,
  required String name,
  required String detail,
  String? copyValue,
}) => SailTableCell(
  value: name.length >= detail.length ? name : detail,
  copyValue: copyValue,
  padding: accountCellPadding,
  fill: true,
  leadingWidth: icon == null ? 0 : chainIconWidth,
  child: ChainTitle(icon: icon, name: name, detail: detail),
);

/// The "All sidechains" dropdown of a card toolbar: null shows every sidechain.
class ChainFilterButton extends StatelessWidget {
  final String? value;
  final List<AccountInfo> chains;
  final ValueChanged<String?> onChanged;

  const ChainFilterButton({super.key, required this.value, required this.chains, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    SailDropdownItem<String?> item(String? key, SailSVGAsset icon, String label) => SailDropdownItem<String?>(
      value: key,
      label: label,
      triggerChild: SailText.primary13(label, bold: true),
      child: Row(
        children: [
          ChainIconBox(icon: icon),
          const SizedBox(width: 10),
          Expanded(child: SailText.primary13(label, bold: true)),
          if (key == value) SailSVG.fromAsset(SailSVGAsset.check, width: 14, height: 14, color: theme.colors.text),
        ],
      ),
    );
    return SailDropdownButton<String?>(
      key: const Key('chain_filter'),
      value: value,
      variant: ButtonVariant.secondary,
      itemHeight: 44,
      items: [
        item(null, SailSVGAsset.layers, 'All sidechains'),
        for (final chain in chains) item(chain.key, chain.icon, chain.name),
      ],
      onChanged: onChanged,
    );
  }
}
