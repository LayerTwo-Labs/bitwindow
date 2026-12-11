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
