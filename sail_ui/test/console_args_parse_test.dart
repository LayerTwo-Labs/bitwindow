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

  test('a JSON object before flags stops at its closer', () {
    expect(parseConsoleArgs('channel-sign {"a":1} --signer addr'), ['channel-sign', '{"a":1}', '--signer', 'addr']);
    expect(parseConsoleArgs('create-transfer-many {"x":1} --fee-rate 2'), [
      'create-transfer-many',
      '{"x":1}',
      '--fee-rate',
      '2',
    ]);
    expect(parseConsoleArgs('sign-transaction {"inputs":[]} true'), ['sign-transaction', '{"inputs":[]}', 'true']);
  });

  test('a JSON array after a flag keeps its quotes', () {
    expect(parseConsoleArgs('channel-open x --opening [{"sats":0,"shares":[1]},{"sats":1}]'), [
      'channel-open',
      'x',
      '--opening',
      '[{"sats":0,"shares":[1]},{"sats":1}]',
    ]);
  });

  test('a JSON array inside a word keeps its quotes', () {
    expect(parseConsoleArgs('channel-open --opening=[{"sats":0}] --beta 7'), [
      'channel-open',
      '--opening=[{"sats":0}]',
      '--beta',
      '7',
    ]);
  });

  test('an empty quote gives an empty argument', () {
    expect(parseConsoleArgs('getnewaddress "" bech32m'), ['getnewaddress', '', 'bech32m']);
    expect(parseConsoleArgs("getnewaddress ''"), ['getnewaddress', '']);
  });

  test('a closer and a space in a JSON string do not end the span', () {
    expect(parseConsoleArgs(r'cmd {"a":"x} y","b":"q\"}"} next'), ['cmd', r'{"a":"x} y","b":"q\"}"}', 'next']);
  });

  test('nested arrays stay whole', () {
    expect(parseConsoleArgs('cmd [[1,[2,3]],[4]] tail'), ['cmd', '[[1,[2,3]],[4]]', 'tail']);
  });

  test('an unbalanced JSON span runs to the end', () {
    expect(parseConsoleArgs('cmd {"a": [1, 2 --flag x  '), ['cmd', '{"a": [1, 2 --flag x']);
  });
}
