import 'package:bitwindow/widgets/coinnews.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => GetIt.I.reset());

  final time = DateTime.utc(2026, 11, 16, 16, 32);

  CoinNews story({
    String headline = 'Headline',
    int subtype = 0,
    bool nsfw = false,
    String url = '',
    String content = '',
  }) => CoinNews(
    headline: headline,
    topic: 'a1a1a1a1',
    subtype: subtype,
    nsfw: nsfw,
    url: url,
    content: content,
    createTime: Timestamp.fromDateTime(time),
  );

  test('the story line names each kind but a link, and marks NSFW', () {
    expect(storyMeta(story(), topicName: 'US Weekly', date: 'today'), 'US Weekly · today');
    expect(storyMeta(story(subtype: 2), topicName: 'US Weekly', date: 'today'), 'US Weekly · Ask · today');
    expect(storyMeta(story(subtype: 5, nsfw: true), topicName: null, date: 'today'), 'Job · NSFW · today');
    expect(storyMeta(story(subtype: 99), topicName: null, date: 'today'), 'today');
  });

  test('the story text joins the headline and the content, with no break where the headline was cut', () {
    expect(storyText(story(content: 'Body')), 'Headline\nBody');
    expect(storyText(story(url: 'https://a.com', content: 'https://a.com')), 'Headline');
    final cut = 'W' * 64;
    expect(storyText(story(headline: cut, content: 'ord')), '${cut}ord');
  });

  test('the headline of an article ends at its first sentence', () {
    expect(splitHeadline('One. Two. Three'), (headline: 'One.', body: 'Two. Three'));
    expect(splitHeadline('v1.2 is out'), (headline: 'v1.2 is out', body: ''));
    expect(splitHeadline('Why?\nBecause'), (headline: 'Why?', body: 'Because'));
  });

  test('a row line adds the fee, except for a pending story or no fee', () {
    final paid = story()..feeSats = Int64(2100);
    expect(storyLine(paid, topicName: 'US Weekly', age: 'Now'), 'US Weekly · Now · ${formatSatoshis(2100)}');
    expect(storyLine(story(), topicName: 'US Weekly', age: 'Now'), 'US Weekly · Now');
    final pending = story()
      ..feeSats = Int64(2100)
      ..pending = true;
    expect(storyLine(pending, topicName: 'US Weekly', age: 'Pending'), 'US Weekly · Pending');
  });
}
