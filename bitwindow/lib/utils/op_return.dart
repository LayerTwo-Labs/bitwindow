import 'dart:convert';

/// The data an OP_RETURN script carries: its text, or its hex when it is not text.
String opReturnText(String scriptHex) {
  final script = _bytesOfHex(scriptHex);
  if (script == null || script.isEmpty || script.first != 0x6a) {
    return scriptHex;
  }
  final data = _pushedData(script.sublist(1));
  if (data == null) {
    return scriptHex.substring(2);
  }
  try {
    final text = utf8.decode(data);
    if (!text.runes.any(_isControl)) {
      return text;
    }
  } on FormatException {
    // Not text.
  }
  return [for (final byte in data) byte.toRadixString(16).padLeft(2, '0')].join();
}

bool _isControl(int rune) =>
    (rune < 0x20 && rune != 0x09 && rune != 0x0a && rune != 0x0d) || (rune >= 0x7f && rune < 0xa0);

List<int>? _bytesOfHex(String hex) {
  if (hex.length.isOdd) {
    return null;
  }
  final bytes = <int>[];
  for (var i = 0; i < hex.length; i += 2) {
    final byte = int.tryParse(hex.substring(i, i + 2), radix: 16);
    if (byte == null) {
      return null;
    }
    bytes.add(byte);
  }
  return bytes;
}

/// The bytes that [script] pushes, or null when it holds more than pushes.
List<int>? _pushedData(List<int> script) {
  final data = <int>[];
  var at = 0;
  while (at < script.length) {
    final opcode = script[at++];
    final lengthBytes = switch (opcode) {
      <= 0x4b => 0,
      0x4c => 1,
      0x4d => 2,
      0x4e => 4,
      _ => -1,
    };
    if (lengthBytes < 0 || at + lengthBytes > script.length) {
      return null;
    }
    var length = lengthBytes == 0 ? opcode : 0;
    for (var i = 0; i < lengthBytes; i++) {
      length |= script[at + i] << (8 * i);
    }
    at += lengthBytes;
    if (at + length > script.length) {
      return null;
    }
    data.addAll(script.sublist(at, at + length));
    at += length;
  }
  return data;
}
