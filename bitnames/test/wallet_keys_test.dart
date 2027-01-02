import 'dart:convert';

import 'package:bitnames/utils/ristretto.dart';
import 'package:bitnames/utils/wallet_keys.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:thirds/blake3.dart';

import 'test_utils.dart';

// The mnemonic, public key and address that BitNames-2 gives for "abc", "asdf jkl; 1234" and "ünïcode\n".
const _vectors = [
  (
    'risk scheme quiz bulk brother vivid agree chimney tattoo uniform mass elbow',
    'bn-cpk1hqwxvzm70ctsgd7sefa027e4wqfu5mucjhyjyhamzekpd9vmpyxsmwpszp',
    '2ZTRgqVrDWKoP8STr697HAAVk8YU',
  ),
  (
    'risk scheme quiz bulk brother vivid agree chimney tattoo uniform mass electric ability radio mixture seed kind toss aerobic yard busy abandon find prepare',
    'bn-cpk1rqesksyppdnufklg6kuefyqmlx0nuy829wmzww9yaczxcwjrl9dq4u47nh',
    '3THo17HAqkQy7BMqVbh9BUmfK6WR',
  ),
  (
    'squeeze cram woman marine rural cage fire escape remain people anxiety swear',
    'bn-cpk1lftvknutd87ptmp55kpz35ktawqnr0kwt3usuuppyjx67eauseds4zu4pz',
    'GPcMd8QPXJ9Lj22e2CjB8ZBGuaz',
  ),
  (
    'squeeze cram woman marine rural cage fire escape remain people anxiety swift dolphin soup atom phrase element soup habit couch palm movie owner invite',
    'bn-cpk1zcucuw59x5ym80syx8987z02grm5c2j0ayfax22l5yrkg896fv2qrwfljt',
    '3pjejU9nsmYGy9G4A6a3Gr15VcSo',
  ),
  (
    'purse viable universe below segment addict conduct ripple mesh basket control where',
    'bn-cpk1azw5y0rczct9q8n3cw9sp8f5g5gek4hl287qgv4z439vvzlxjugq6xd2v8',
    '3GvGkLeJcKo1Gr973KSKZZarRRrF',
  ),
  (
    'purse viable universe below segment addict conduct ripple mesh basket control width ill mandate system people public student board banana culture lion grunt good',
    'bn-cpk12q6l0vaetpzwaj3rzm99862dmmsj4mv7h4lwr28ytvxq0c8v5sys8jj8uh',
    '2WYSmKjXWHskzzycT4jssrQVELjb',
  ),
];

void main() {
  test('the keys are those of the BitNames II node', () {
    for (final (mnemonic, publicKey, address) in _vectors) {
      final keys = WalletKeys.fromSeed(bip39Seed(mnemonic), slot: 3);
      expect(keys.publicKey, publicKey);
      expect(keys.address, address);
    }
  });

  test('another slot gives other keys', () {
    final seed = bip39Seed(_vectors.first.$1);
    expect(WalletKeys.fromSeed(seed, slot: 2).publicKey, isNot(_vectors.first.$2));
  });

  // RFC 9496, appendix A.1.
  test('ristretto255 small multiples of the base point', () {
    expect(hexEncode(ristrettoPublicKey(BigInt.zero)), '00' * 32);
    expect(
      hexEncode(ristrettoPublicKey(BigInt.one)),
      'e2f2ae0a6abc4e71a884a961c500515f58e30b6aa582dd8db6a65945e08d2d76',
    );
    expect(
      hexEncode(ristrettoPublicKey(BigInt.two)),
      '6a493210f7499cd17fecb510ae0cea23a110e8d5b901f8acadd3095c73a3b919',
    );
  });

  // The official BLAKE3 test vectors, for an input of 1 byte.
  test('BLAKE3 gives more than one block of output', () {
    const key = 'whats the Elvish word for friend';
    const context = 'BLAKE3 2019-12-27 16:29:52 test vectors context';
    expect(
      hexEncode(blake3([0], 131)),
      '2d3adedff11b61f14c886e35afa036736dcd87a74d27b5c1510225d0f592e213'
      'c3a6cb8bf623e20cdb535f8d1a5ffb86342d9c0b64aca3bce1d31f60adfa137b'
      '358ad4d79f97b47c3d5e79f179df87a3b9776ef8325f8329886ba42f07fb138b'
      'b502f4081cbcec3195c5871e6c23e2cc97d3c69a613eba131e5f1351f3f1da78'
      '6545e5',
    );
    expect(
      hexEncode(blake3KeyedHash(utf8.encode(key), [0])),
      '6d7878dfff2f485635d39013278ae14f1454b8c0a3a2d34bc1ab38228a80c95b',
    );
    expect(
      hexEncode(blake3DeriveKey(context, [0])),
      'b3e2e340a117a499c6cf2398a19ee0d29cca2bb7404c73063382693bf66cb06c',
    );
  });
}
