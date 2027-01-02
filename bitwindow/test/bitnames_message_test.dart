import 'dart:typed_data';

import 'package:bitwindow/services/bitnames_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sidechain_core/utils/base58.dart';
import 'package:sidechain_core/utils/hex.dart';

// BitWindow web made this message: encodeEnvelope with a wallet-core signature, as carol to bob.
const webMessage =
    'bitnames-message:{"version":1,"id":"29acc5f5-c59e-4eb3-903a-a325bd47ac54",'
    '"sender":"aa9d603439c50c73783d66b2725e26ced4311e8d1f18e840dc3c13f360092545",'
    '"recipient":"e476f1b379438de7a1acfd567a94a8c53f08b9714042f7f17e5791645afc3176","text":"Hi from the web",'
    '"key":"00f893e7a7f023120854c9ddae22f4e52e25eff51fb0f7bb2e1213d6115d834e",'
    '"signature":"18ea7d10f7fafed6fc7dd02f14252a6f519da4ec692bff1e48c65bea1b99a952'
    'b7bb514cc152a447a7d3262b37896a4b22f79565ce1a75ff51ed8baf475f4908","name":"carol"}';

// The text that the web signed for [webMessage], from its signedText.
const _webSigned =
    'bitnames-message:{"version":1,"id":"29acc5f5-c59e-4eb3-903a-a325bd47ac54",'
    '"sender":"aa9d603439c50c73783d66b2725e26ced4311e8d1f18e840dc3c13f360092545",'
    '"recipient":"e476f1b379438de7a1acfd567a94a8c53f08b9714042f7f17e5791645afc3176","text":"Hi from the web"}';

// The address that the web check (bitnamesVerifyMessage) gives for the key of [webMessage]: the owner of carol.
final _owner = base58Encode(Uint8List.fromList(hexDecode('1f7d429a745a31c9c1c3fdbf9af1ab1c687f0b32')));

class _Node extends MockBitnamesRPC {
  @override
  Future<String> getBitNameOwner(String bitname) async =>
      bitname == BitnamesMessage.nameHash('carol') ? _owner : throw StateError('no owner');

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    final web = BitnamesMessage.decode(webMessage)!;
    return method == 'verify_signature' &&
        params is List &&
        params.length == 4 &&
        params[0] == web.signature &&
        params[1] == web.key &&
        params[2] == 'arbitrary' &&
        params[3] == _webSigned;
  }
}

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
    final message = BitnamesMessage.decode(webMessage)!;
    expect(message.sender, BitnamesMessage.nameHash('carol'));
    expect(message.recipient, BitnamesMessage.nameHash('bob'));
    expect(message.text, 'Hi from the web');
    expect(message.name, 'carol');
    expect(message.senderName, 'carol');
    expect(message.encode(), webMessage);
  });

  test('a message of the web passes the sender check of the desktop', () async {
    final message = BitnamesMessage.decode(webMessage)!;
    expect(message.signedText, _webSigned);
    expect(BitnamesMessage.addressForKey(message.key), _owner);
    expect(await message.checkSender(_Node(), BitnamesMessage.nameHash('bob')), _owner);
  });

  // The web check gives the owner of carol for this desktop text, which has no name.
  test('a message of the desktop is the text that the web check accepts', () {
    final web = BitnamesMessage.decode(webMessage)!;
    final desktop = BitnamesMessage(
      id: web.id,
      sender: web.sender,
      recipient: web.recipient,
      text: web.text,
      key: web.key,
      signature: web.signature,
    );
    expect(
      desktop.encode(),
      'bitnames-message:{"version":1,"id":"29acc5f5-c59e-4eb3-903a-a325bd47ac54",'
      '"sender":"aa9d603439c50c73783d66b2725e26ced4311e8d1f18e840dc3c13f360092545",'
      '"recipient":"e476f1b379438de7a1acfd567a94a8c53f08b9714042f7f17e5791645afc3176","text":"Hi from the web",'
      '"key":"00f893e7a7f023120854c9ddae22f4e52e25eff51fb0f7bb2e1213d6115d834e",'
      '"signature":"18ea7d10f7fafed6fc7dd02f14252a6f519da4ec692bff1e48c65bea1b99a952'
      'b7bb514cc152a447a7d3262b37896a4b22f79565ce1a75ff51ed8baf475f4908"}',
    );
  });

  test('an owner key that is not the hex of the node does not give an address', () {
    const key = '00f893e7a7f023120854c9ddae22f4e52e25eff51fb0f7bb2e1213d6115d834e';
    expect(() => BitnamesMessage.addressForKey(key.toUpperCase()), throwsFormatException);
    expect(() => BitnamesMessage.addressForKey(key.substring(2)), throwsFormatException);
    expect(
      () => BitnamesMessage.addressForKey('bn-svk1qrlf8eal7gp3yzz5e8w6ugh56fdztmu7rlv0hwewzgfav9zasd8qvtgvqy'),
      throwsFormatException,
    );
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
