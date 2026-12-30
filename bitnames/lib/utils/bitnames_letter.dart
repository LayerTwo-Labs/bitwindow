import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show Hmac, sha256;
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/gcm.dart';
import 'package:sail_ui/sail_ui.dart';

/// A BitName with the key that encrypts to it and signs for it.
typedef BitNameKey = ({String name, String xpubkey});

/// What [openLetter] read.
class OpenedLetter {
  final String text;

  /// The name that signed it, or null when nobody did.
  final String? signer;

  /// Whether the signature matches the signer's key on the chain.
  final bool signatureValid;

  /// Which of your names could read it, or null when it was not encrypted.
  final String? readAs;

  const OpenedLetter({required this.text, this.signer, this.signatureValid = false, this.readAs});
}

const _signedBegin = '-----BEGIN BITNAMES SIGNED MESSAGE-----';
const _signatureBegin = '-----BEGIN BITNAMES SIGNATURE-----';
const _signatureEnd = '-----END BITNAMES SIGNATURE-----';
const _messageBegin = '-----BEGIN BITNAMES MESSAGE-----';
const _messageEnd = '-----END BITNAMES MESSAGE-----';

/// Signs [text] as [signer] if given, then encrypts it to each of [recipients].
Future<String> sealLetter({
  required BitnamesRPC rpc,
  required String text,
  BitNameKey? signer,
  List<BitNameKey> recipients = const [],
}) async {
  var body = text;
  if (signer != null) {
    final signed = 'From: ${signer.name}\n\n$text';
    final signature = await rpc.signArbitraryMsg(msg: signed, pubkey: signer.xpubkey);
    body = '$_signedBegin\n$signed\n$_signatureBegin\n$signature\n$_signatureEnd';
  }
  if (recipients.isEmpty) {
    return body;
  }
  final lines = [
    for (final recipient in recipients)
      'To ${recipient.name}: ${await rpc.encryptMsg(msg: body, pubkey: recipient.xpubkey)}',
  ];
  return '$_messageBegin\n${lines.join('\n')}\n$_messageEnd';
}

/// The names [letter] is encrypted to, or empty when it is not encrypted.
List<String> letterRecipients(String letter) => [
  for (final m in RegExp(
    r'^To (.+?): [0-9a-fA-F]+$',
    multiLine: true,
  ).allMatches(_between(letter, _messageBegin, _messageEnd) ?? ''))
    m.group(1)!,
];

/// Decrypts [letter] with one of [mine] and checks its signature.
///
/// [keyOf] finds the key a name holds on the chain.
Future<OpenedLetter> openLetter({
  required BitnamesRPC rpc,
  required String letter,
  required List<BitNameKey> mine,
  required Future<String?> Function(String name) keyOf,
}) async {
  var text = letter.trim();
  String? readAs;
  final encrypted = _between(text, _messageBegin, _messageEnd);
  if (encrypted != null) {
    final parts = {
      for (final m in RegExp(r'^To (.+?): ([0-9a-fA-F]+)$', multiLine: true).allMatches(encrypted))
        m.group(1)!: m.group(2)!,
    };
    final mineHere = mine.where((k) => parts.containsKey(k.name)).toList();
    if (mineHere.isEmpty) {
      throw FormatException('This message is for ${parts.keys.join(', ')}, and none of them is yours.');
    }
    final key = mineHere.first;
    text = await rpc.decryptMsg(ciphertext: parts[key.name]!, pubkey: key.xpubkey);
    readAs = key.name;
  }

  final signed = _between(text, _signedBegin, _signatureEnd);
  if (signed == null) {
    return OpenedLetter(text: text, readAs: readAs);
  }
  final split = signed.lastIndexOf('\n$_signatureBegin\n');
  final header = RegExp(r'^From: (.+)\n\n').firstMatch(signed);
  if (split < 0 || header == null) {
    throw const FormatException('The signed message is malformed.');
  }
  final message = signed.substring(0, split);
  final signature = signed.substring(split + _signatureBegin.length + 2).trim();
  final signer = header.group(1)!;
  final key = await keyOf(signer);
  final valid = key != null && await rpc.verifySignature(msg: message, signature: signature, pubkey: key);
  return OpenedLetter(
    text: message.substring(header.end),
    signer: signer,
    signatureValid: valid,
    readAs: readAs,
  );
}

/// The text between [begin] and [end] lines, or null when [text] has no such block.
String? _between(String text, String begin, String end) {
  final start = text.indexOf('$begin\n');
  if (start < 0) return null;
  final stop = text.indexOf('\n$end', start);
  if (stop < 0) return null;
  return text.substring(start + begin.length + 1, stop);
}

const _passwordBegin = '-----BEGIN BITNAMES PASSWORD MESSAGE-----';
const _passwordEnd = '-----END BITNAMES PASSWORD MESSAGE-----';
const _pbkdf2Rounds = 100000;

/// Whether [letter] needs a password to open.
bool needsPassword(String letter) => _between(letter.trim(), _passwordBegin, _passwordEnd) != null;

/// Encrypts [body] with [password] (PBKDF2-SHA256, AES-256-GCM).
Future<String> lockWithPassword(String body, String password) => Isolate.run(() {
  final random = Random.secure();
  final salt = Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
  final nonce = Uint8List.fromList(List.generate(12, (_) => random.nextInt(256)));
  final sealed = _gcm(true, _passwordKey(password, salt), nonce).process(Uint8List.fromList(utf8.encode(body)));
  return '$_passwordBegin\n${base64.encode([...salt, ...nonce, ...sealed])}\n$_passwordEnd';
});

/// Decrypts a letter that [lockWithPassword] made.
Future<String> unlockWithPassword(String letter, String password) async {
  final inner = _between(letter.trim(), _passwordBegin, _passwordEnd);
  if (inner == null) throw const FormatException('This message has no password.');
  return Isolate.run(() {
    final bytes = base64.decode(inner.replaceAll(RegExp(r'\s'), ''));
    if (bytes.length < 28 + 16) throw const FormatException('The password message is malformed.');
    try {
      final opened = _gcm(
        false,
        _passwordKey(password, bytes.sublist(0, 16)),
        bytes.sublist(16, 28),
      ).process(Uint8List.fromList(bytes.sublist(28)));
      return utf8.decode(opened);
    } on InvalidCipherTextException {
      throw const FormatException('Wrong password.');
    }
  });
}

/// PBKDF2-HMAC-SHA256, one 32-byte block.
Uint8List _passwordKey(String password, List<int> salt) {
  final hmac = Hmac(sha256, utf8.encode(password));
  var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  final key = Uint8List.fromList(u);
  for (var i = 1; i < _pbkdf2Rounds; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < key.length; j++) {
      key[j] ^= u[j];
    }
  }
  return key;
}

GCMBlockCipher _gcm(bool encrypt, Uint8List key, List<int> nonce) =>
    GCMBlockCipher(AESEngine())
      ..init(encrypt, AEADParameters(KeyParameter(key), 128, Uint8List.fromList(nonce), Uint8List(0)));
