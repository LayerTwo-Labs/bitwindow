import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';

TextEditingValue _type(String old, String next, int cursor) => ThousandSpacerInputFormatter().formatEditUpdate(
  TextEditingValue(
    text: old,
    selection: TextSelection.collapsed(offset: old.length),
  ),
  TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: cursor),
  ),
);

void main() {
  test('digits group in threes with a space', () {
    expect(_type('600 000', '6000000', 7).text, '6 000 000');
    expect(_type('', '12', 2).text, '12');
  });

  test('letters and other marks go out', () {
    expect(_type('', '1a2,3', 5).text, '123');
  });

  test('the cursor stays after the same digit', () {
    final value = _type('12 345', '102 345', 2);
    expect(value.text, '102 345');
    expect(value.selection.baseOffset, 2);
  });

  test('a backspace on a space removes the digit before it', () {
    final value = ThousandSpacerInputFormatter().formatEditUpdate(
      const TextEditingValue(text: '1 234', selection: TextSelection.collapsed(offset: 2)),
      const TextEditingValue(text: '1234', selection: TextSelection.collapsed(offset: 1)),
    );
    expect(value.text, '234');
    expect(value.selection.baseOffset, 0);
  });

  test('a delete on a space removes the digit after it', () {
    final value = ThousandSpacerInputFormatter().formatEditUpdate(
      const TextEditingValue(text: '12 345', selection: TextSelection.collapsed(offset: 2)),
      const TextEditingValue(text: '12345', selection: TextSelection.collapsed(offset: 2)),
    );
    expect(value.text, '1 245');
    expect(value.selection.baseOffset, 3);
  });

  test('a cut of a lone space keeps every digit', () {
    final value = ThousandSpacerInputFormatter().formatEditUpdate(
      const TextEditingValue(text: '12 345', selection: TextSelection(baseOffset: 2, extentOffset: 3)),
      const TextEditingValue(text: '12345', selection: TextSelection.collapsed(offset: 2)),
    );
    expect(value.text, '12 345');
  });

  test('parse reads the number without the spaces', () {
    expect(ThousandSpacerInputFormatter.parse('6 000 000'), 6000000);
    expect(ThousandSpacerInputFormatter.parse(''), isNull);
  });
}
