import 'package:bitwindow/providers/news_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final topics = [
    Topic(id: Int64(1), topic: 'a1a1a1a1', name: 'US Weekly', confirmed: true),
    Topic(id: Int64(2), topic: 'b2b2b2b2', name: 'Japan Weekly'),
  ];

  test('topicName returns the name of a known topic and null for an unknown topic', () async {
    await registerTestDependencies();
    final provider = GetIt.I.get<NewsProvider>();
    provider.topics = topics;

    expect(provider.topicName('a1a1a1a1'), 'US Weekly');
    expect(provider.topicName('b2b2b2b2'), 'Japan Weekly');
    expect(provider.topicName('ffffffff'), isNull);
  });
}
