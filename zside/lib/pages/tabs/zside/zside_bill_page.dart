import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:zside/providers/cast_provider.dart';

/// Formats a bill amount in sats, or in whole coins from 1 coin up, without a unit.
String billAmountLabel(int sats) {
  if (sats < 100000000) {
    return _groupDigits(sats.toString());
  }
  return formatBitcoin(satoshiToBTC(sats), symbol: '');
}

String _groupDigits(String digits) {
  final groups = <String>[];
  for (var end = digits.length; end > 0; end -= 3) {
    groups.insert(0, digits.substring(end < 3 ? 0 : end - 3, end));
  }
  return groups.join(' ');
}

/// Shows the bill table of the Classic look in a dialog.
Future<void> showBillAmounts(BuildContext context) =>
    widgetDialog(context: context, title: 'Bill Table', maxWidth: 640, child: const ClassicBillTable());

/// A bill of 2^(powerOf-1) sats in BTC, without a unit.
String billBTC(int powerOf) => formatBitcoin(satoshiToBTC(1 << (powerOf - 1)), symbol: '');

/// The Qt bill table: the broadcast day, then the 42 bills in three columns of 14, smallest first.
class ClassicBillTable extends StatelessWidget {
  const ClassicBillTable({super.key});

  static const rows = 14;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final hairline = BorderSide(color: theme.colors.divider);
    Widget cell(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: child);

    return SailColumn(
      spacing: SailStyleValues.padding08,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.primary13('These bills are the fixed amounts that all Cast operations will choose from.'),
        SailText.secondary13('Deshielding costs .0001 Z so Bill amounts beneath that value are not used in practice.'),
        Table(
          border: TableBorder(horizontalInside: hairline, bottom: hairline),
          defaultColumnWidth: const IntrinsicColumnWidth(),
          children: [
            TableRow(
              children: [
                cell(SailText.secondary12('Bill Broadcast Day')),
                cell(SailText.secondary12('Bill Amounts')),
                cell(const SizedBox.shrink()),
                cell(const SizedBox.shrink()),
              ],
            ),
            for (var row = 0; row < rows; row++)
              TableRow(
                children: [
                  cell(SailText.primary12(billDayName(row + 1))),
                  for (var column = 0; column < 3; column++)
                    cell(
                      SailText.primary12(
                        billBTC(column * rows + row + 1),
                        textAlign: TextAlign.right,
                        monospace: true,
                        color: billGreen,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

/// The green of a bill amount.
const billGreen = Color(0xFF40B134);

@RoutePage()
class ZSideBillPage extends StatelessWidget {
  const ZSideBillPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (!SailTheme.of(context).isClassic) {
      return ModernPushedPage(
        child: ModernToolPage(
          title: 'Bill Amounts',
          children: (context) => const [ModernCard(child: BillDays())],
        ),
      );
    }
    return SailPage(
      widgetTitle: SailText.primary15('Bill Amounts'),
      scrollable: true,
      body: const Padding(
        padding: EdgeInsets.only(bottom: SailStyleValues.padding32),
        child: BillAmountsTable(),
      ),
    );
  }
}

/// The cast bill amounts in sats: one column per weekday, a hairline under each row.
class BillAmountsTable extends StatelessWidget {
  const BillAmountsTable({super.key});

  static final _days = [for (var powerOf = 1; powerOf <= 7; powerOf++) billDayName(powerOf)];

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final hairline = BorderSide(color: theme.colors.divider);

    return SailColumn(
      spacing: SailStyleValues.padding08,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.secondary13('Bill Amounts (in sats)'),
        Table(
          border: TableBorder(horizontalInside: hairline, bottom: hairline),
          children: [
            TableRow(
              children: [
                for (final day in _days)
                  Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: SailText.secondary12(day, textAlign: TextAlign.right),
                  ),
              ],
            ),
            for (var row = 0; row < 6; row++)
              TableRow(
                children: [
                  for (var day = 0; day < 7; day++)
                    Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: SailText.primary12(
                        billAmountLabel(1 << (row * 7 + day)),
                        textAlign: TextAlign.right,
                        monospace: true,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

/// The bill amounts in sats under the day of their cast: seven columns, or a row for each day where these do not fit.
class BillDays extends StatelessWidget {
  const BillDays({super.key});

  static String _amounts(int day) =>
      [for (var bill = day; bill < maxCastFactor; bill += 7) billAmountLabel(1 << bill)].join('\n');

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ModernNote(
        'These bills are the fixed amounts that all Cast operations will choose from. '
        'Amounts below 1 ${activeTicker.symbol} are in ${activeTicker.subunit}.',
      ),
      LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 900
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (var day = 0; day < 7; day++) ModernValueRow(billDayName(day + 1), _amounts(day))],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var day = 0; day < 7; day++)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        spacing: 12,
                        children: [
                          ModernText(billDayName(day + 1), size: 14, color: SailTheme.of(context).colors.textSecondary),
                          ModernText(_amounts(day), size: 14, maxLines: 6, align: TextAlign.end),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    ],
  );
}
