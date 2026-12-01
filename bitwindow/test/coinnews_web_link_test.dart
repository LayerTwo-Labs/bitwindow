import 'package:bitwindow/utils/web_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only an http or https address is a web link', () {
    expect(webLink('https://example.com/a?b=c'), Uri.parse('https://example.com/a?b=c'));
    expect(webLink(' http://example.com '), Uri.parse('http://example.com'));
    expect(webLink('example.com/no-scheme'), isNull);
    expect(webLink('file:///System/Applications/Calculator.app'), isNull);
    expect(webLink('https:///no-host'), isNull);
    expect(webLink('not a url %%'), isNull);
    expect(webLink(''), isNull);
  });
}
