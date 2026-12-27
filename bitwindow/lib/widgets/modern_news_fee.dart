import 'package:bitwindow/widgets/news_cost.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Fee line of a news form. The user types the fee at the right.
class NewsFeeRow extends StatelessWidget {
  final TextEditingController controller;
  final String unit;
  final List<TextInputFormatter> inputFormatters;

  /// Shows while the field is empty.
  final String hint;

  /// Shows under the line.
  final String? detail;

  const NewsFeeRow({
    super.key,
    required this.controller,
    required this.unit,
    required this.inputFormatters,
    this.hint = '0',
    this.detail,
  });

  /// The fee field of a story. While it is empty, the wallet pays the fee of [quote].
  NewsFeeRow.quote({
    super.key,
    required this.controller,
    required BitcoinUnit unit,
    required FeeQuote quote,
  }) : unit = unit.symbol,
       inputFormatters = [AmountInputFormatter(unit)],
       hint = quoteText(quote) ?? 'Optional',
       detail = quote.estimate == null ? null : feeRate(quote.estimate!);

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    TextStyle style(Color color) =>
        TextStyle(fontSize: 16, height: 1.25, color: color, fontFamily: theme.chrome.textFamily());
    return ModernLabelled(
      key: const ValueKey('news_fee'),
      detail: detail,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            ModernText('Fee', color: theme.colors.textSecondary),
            Expanded(
              child: TextField(
                controller: controller,
                textAlign: TextAlign.end,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: inputFormatters,
                cursorColor: theme.colors.text,
                style: style(theme.colors.text),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: hint,
                  hintStyle: style(theme.colors.textSecondary),
                ),
              ),
            ),
            // The field keeps room for the caret after its text, so the unit needs no space.
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) => controller.text.isEmpty ? const SizedBox.shrink() : ModernText(unit),
            ),
          ],
        ),
      ),
    );
  }
}

/// The fee of [quote], or null while there is none.
String? quoteText(FeeQuote quote) => switch (quote) {
  FeeQuote(pending: true) => 'Checking the fee…',
  FeeQuote(:final estimate?) => feeAmount(estimate),
  _ => null,
};
