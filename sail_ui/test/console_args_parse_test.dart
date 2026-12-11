import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/widgets/console/console_view.dart';

void main() {
  test('words split on spaces', () {
    expect(parseConsoleArgs('market-buy --market-id abc  --outcome-index 0'), [
      'market-buy',
      '--market-id',
      'abc',
      '--outcome-index',
      '0',
    ]);
  });

  test('a quote groups words', () {
    expect(parseConsoleArgs('--title "Will it rain?" --beta 7'), ['--title', 'Will it rain?', '--beta', '7']);
  });

  test('a single quote keeps the double quotes of a JSON argument', () {
    expect(parseConsoleArgs('''--dimensions-json '[{"type":"new", "period_index":1}]' --beta 7'''), [
      '--dimensions-json',
      '[{"type":"new", "period_index":1}]',
      '--beta',
      '7',
    ]);
  });

  test('a JSON body after a method stays whole', () {
    expect(parseConsoleArgs('Service/Method {"a": {"b": "c d"}}'), ['Service/Method', '{"a": {"b": "c d"}}']);
    expect(parseConsoleArgs('{"blocks":1}'), ['{"blocks":1}']);
  });

  test('an escaped quote is a literal', () {
    expect(parseConsoleArgs(r'say \"hi\"'), ['say', '"hi"']);
  });
}
