import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// What stands for a value that is not known yet, so that its row keeps its place.
const String noValue = '–';

/// [sats] in the unit of the user at the end of a row, with the name of the unit under it.
ModernAmount satsAmount(int sats, {bool chevron = true}) {
  final formatter = GetIt.I.get<FormatterProvider>();
  final unit = formatter.currentUnit.symbol;
  return ModernAmount(formatter.formatSats(sats).replaceAll(' $unit', ''), unit, chevron: chevron);
}

/// True while the page of [context] has room for a panel beside it.
bool roomForPanel(BuildContext context) => !(context.findAncestorStateOfType<ModernColumnsState>()?.oneColumn ?? true);

/// The most lines of a market question in a row. A phone shows the full question.
int marketTitleLines(BuildContext context) => SailStyleValues.phoneLayout(context) ? 8 : 2;

/// Such as "1 market" or "3 markets".
String plural(int count, String one) => '$count $one${count == 1 ? '' : 's'}';

/// The count in [text] of a [ModernCountField], such as 1200 for "1,200".
int? parseCount(String text) => int.tryParse(text.replaceAll(',', ''));

/// Keeps only digits and groups them in threes with a comma, as in "1,200".
class CountInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    String digitsOf(String text) => text.replaceAll(RegExp(r'\D'), '');
    final cursor = newValue.selection.isValid ? newValue.selection.end : newValue.text.length;
    var digits = digitsOf(newValue.text);
    var digitsBefore = digitsOf(newValue.text.substring(0, cursor)).length;
    // A backspace on a comma removes the digit before it.
    if (digits == digitsOf(oldValue.text) && newValue.text.length == oldValue.text.length - 1 && digitsBefore > 0) {
      digits = digits.substring(0, digitsBefore - 1) + digits.substring(digitsBefore);
      digitsBefore--;
    }
    final text = digits.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (match) => '${match[1]},');
    var offset = 0;
    for (var seen = 0; offset < text.length && seen < digitsBefore; offset++) {
      if (text[offset] != ',') seen++;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// A grey text that may wrap.
class ModernGreyText extends StatelessWidget {
  final String text;

  const ModernGreyText(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: ModernText(text, size: 14, maxLines: 6, color: SailTheme.of(context).colors.textSecondary),
  );
}

/// The large count at the top of a form, such as "100 shares", with [detail] and Max under it.
class ModernCountField extends StatelessWidget {
  final TextEditingController controller;

  /// The word after the count.
  final String unit;
  final String detail;
  final ValueChanged<String>? onChanged;

  /// Fills in the largest count. Null leaves out Max.
  final Future<void> Function()? onMax;

  const ModernCountField({
    super.key,
    required this.controller,
    required this.unit,
    required this.detail,
    this.onChanged,
    this.onMax,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    TextStyle style(Color color) => TextStyle(
      fontSize: 34,
      height: 1.25,
      fontWeight: SailStyleValues.boldWeight,
      color: color,
      fontFamily: theme.chrome.textFamily(),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        spacing: 6,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                IntrinsicWidth(
                  child: TextField(
                    key: const ValueKey('count_field'),
                    controller: controller,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: [CountInputFormatter()],
                    onChanged: onChanged,
                    cursorColor: theme.colors.text,
                    style: style(theme.colors.text),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      hintText: '0',
                      hintStyle: style(theme.colors.textTertiary),
                    ),
                  ),
                ),
                ModernText(unit, size: 34, bold: true),
              ],
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 16,
            children: [
              Flexible(child: ModernText(detail, color: theme.colors.textSecondary)),
              if (onMax case final onMax?) ModernLink('Max', key: const ValueKey('count_max'), onTap: onMax),
            ],
          ),
        ],
      ),
    );
  }
}

/// One answer of [ModernChoices]: its name, and a grey line under it.
class ModernChoice<T> {
  final T value;
  final String label;
  final String detail;

  const ModernChoice(this.value, this.label, [this.detail = '']);
}

/// Answers in boxes beside each other. The selected box has a fill.
class ModernChoices<T> extends StatelessWidget {
  final List<ModernChoice<T>> choices;
  final T? selected;
  final ValueChanged<T>? onChanged;

  const ModernChoices({super.key, required this.choices, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return SelectionContainer.disabled(
      child: Opacity(
        opacity: onChanged == null ? 0.45 : 1,
        child: Row(
          spacing: 8,
          children: [
            for (final choice in choices)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: choice.value == selected,
                  child: SailTappable(
                    key: ValueKey('choice_${choice.label}'),
                    onTap: onChanged == null ? null : () async => onChanged!(choice.value),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: choice.value == selected ? colors.background : null,
                        border: Border.all(color: choice.value == selected ? colors.background : colors.divider),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          ModernText(choice.label, size: 15, bold: true),
                          if (choice.detail.isNotEmpty)
                            ModernText(choice.detail, size: 14, color: colors.textSecondary),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A card that says why a list is empty, with one way forward.
class ModernMessageCard extends StatelessWidget {
  final String text;
  final bool error;
  final String action;
  final Future<void> Function() onAction;

  const ModernMessageCard(this.text, {super.key, this.error = false, required this.action, required this.onAction});

  @override
  Widget build(BuildContext context) => ModernCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        spacing: 8,
        children: [
          ModernText(
            text,
            maxLines: 6,
            align: TextAlign.center,
            color: error ? SailTheme.of(context).colors.error : SailTheme.of(context).colors.textSecondary,
          ),
          ModernLink(action, onTap: onAction),
        ],
      ),
    ),
  );
}
