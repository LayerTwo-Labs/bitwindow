import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sail_ui/sail_ui.dart';

class LargeEmbeddedInput extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final bool bitcoinInput;
  final bool numberInput;
  final Widget? suffixWidget;
  final String? suffixText;
  final bool autofocus;
  final bool disabled;

  const LargeEmbeddedInput({
    super.key,
    required this.controller,
    required this.hintText,
    this.bitcoinInput = false,
    this.numberInput = false,
    this.suffixWidget,
    this.suffixText,
    this.autofocus = false,
    this.disabled = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return TextField(
      autofocus: autofocus,
      enabled: !disabled,
      controller: controller,
      cursorColor: theme.colors.primary,
      style: TextStyle(color: SailTheme.of(context).colors.text, fontSize: 15),
      inputFormatters: [
        if (bitcoinInput) FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,8}')),
        if (numberInput) FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
        if (bitcoinInput || numberInput) CommaReplacerInputFormatter(),
      ],
      decoration: InputDecoration(
        errorBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        enabledBorder: InputBorder.none,
        hintText: hintText,
        suffix: suffixText != null ? SailText.primary13(suffixText!, bold: true) : null,
        contentPadding: const EdgeInsets.all(SailStyleValues.padding20),
        hintStyle: TextStyle(
          color: SailTheme.of(context).colors.textHint,
          fontSize: 15,
        ),
      ),
    );
  }
}

class BitcoinTextInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final newText = newValue.text;

    if (newText.contains('.') && newText.substring(newText.indexOf('.') + 1).length > 8) {
      return oldValue;
    }
    if (newText.contains(',') && newText.substring(newText.indexOf(',') + 1).length > 8) {
      return oldValue;
    }

    return newValue;
  }
}

class CommaReplacerInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final newText = newValue.text.replaceAll(',', '.');

    return newValue.copyWith(
      text: newText,
      selection: TextSelection.collapsed(offset: newValue.selection.end),
    );
  }
}

/// Keeps only digits and groups them in threes with a space, as in "6 000 000".
class ThousandSpacerInputFormatter extends TextInputFormatter {
  /// The number in [text], with the spaces removed. Null when [text] holds no number.
  static int? parse(String text) => int.tryParse(text.replaceAll(RegExp(r'\s'), ''));

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final cursor = newValue.selection.isValid ? newValue.selection.end : newValue.text.length;
    var digits = _digits(newValue.text);
    var digitsBefore = _digits(newValue.text.substring(0, cursor)).length;
    final removedOneSpace =
        oldValue.selection.isCollapsed &&
        digits == _digits(oldValue.text) &&
        newValue.text.length == oldValue.text.length - 1;
    if (removedOneSpace) {
      final backspace = newValue.selection.end == oldValue.selection.end - 1;
      // A backspace on a space removes the digit before it, a delete the digit after it.
      if (backspace && digitsBefore > 0) {
        digits = digits.substring(0, digitsBefore - 1) + digits.substring(digitsBefore);
        digitsBefore--;
      } else if (!backspace && digitsBefore < digits.length) {
        digits = digits.substring(0, digitsBefore) + digits.substring(digitsBefore + 1);
      }
    }
    final text = formatWithThousandSpacers(digits);
    var offset = 0;
    for (var seen = 0; offset < text.length && seen < digitsBefore; offset++) {
      if (text[offset] != ' ') {
        seen++;
      }
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  static String _digits(String text) => text.replaceAll(RegExp(r'\D'), '');
}
