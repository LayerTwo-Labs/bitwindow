import 'package:bitwindow/services/bitnames_message.dart';
import 'package:flutter_test/flutter_test.dart';

// BitWindow web made this message: encodeEnvelope with a wallet-core signature, as carol to bob.
const _web =
    'bitnames-message:{"version":1,"id":"29acc5f5-c59e-4eb3-903a-a325bd47ac54",'
    '"sender":"aa9d603439c50c73783d66b2725e26ced4311e8d1f18e840dc3c13f360092545",'
    '"recipient":"e476f1b379438de7a1acfd567a94a8c53f08b9714042f7f17e5791645afc3176","text":"Hi from the web",'
    '"key":"00f893e7a7f023120854c9ddae22f4e52e25eff51fb0f7bb2e1213d6115d834e",'
    '"signature":"18ea7d10f7fafed6fc7dd02f14252a6f519da4ec692bff1e48c65bea1b99a952'
    'b7bb514cc152a447a7d3262b37896a4b22f79565ce1a75ff51ed8baf475f4908","name":"carol"}';

BitnamesMessage _message({String? name}) => BitnamesMessage(
  id: '29acc5f5-c59e-4eb3-903a-a325bd47ac54',
  sender: BitnamesMessage.nameHash('carol'),
  recipient: BitnamesMessage.nameHash('bob'),
  text: 'x',
  key: 'k',
  signature: 'ab' * 64,
  name: name,
);

void main() {
  test('a message of the web gives the name of its sender, and encodes again the same', () {
    final message = BitnamesMessage.decode(_web)!;
    expect(message.sender, BitnamesMessage.nameHash('carol'));
    expect(message.recipient, BitnamesMessage.nameHash('bob'));
    expect(message.text, 'Hi from the web');
    expect(message.name, 'carol');
    expect(message.senderName, 'carol');
    expect(message.encode(), _web);
  });

  test('a name that does not hash to the sender is not the sender name', () {
    expect(BitnamesMessage.decode(_message(name: 'mallory').encode())!.senderName, isNull);
    expect(BitnamesMessage.decode(_message(name: BitnamesMessage.nameHash('carol')).encode())!.senderName, isNull);
  });

  test('a message with no name or an empty name has no name, and writes no name', () {
    expect(_message().encode(), isNot(contains('"name"')));
    expect(BitnamesMessage.decode(_message().encode())!.name, isNull);
    expect(BitnamesMessage.decode(_message(name: '').encode())!.name, isNull);
  });
}
