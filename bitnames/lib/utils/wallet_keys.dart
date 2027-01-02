import 'package:bitnames/utils/ristretto.dart';
import 'package:sidechain_core/utils/base58.dart';
import 'package:sidechain_core/utils/bech32.dart';
import 'package:thirds/blake3.dart';

/// The first keys of a BitNames II wallet, as its node derives them.
class WalletKeys {
  /// The first key that owns a BitName, as bn-cpk1….
  final String publicKey;

  /// The first address.
  final String address;

  const WalletKeys({required this.publicKey, required this.address});

  /// [seed] is the 64-byte BIP39 seed, with no passphrase. [slot] is the slot of the sidechain.
  factory WalletKeys.fromSeed(List<int> seed, {required int slot}) => WalletKeys(
    publicKey: bytesToBech32('bn-cpk', _firstPublicKey(seed, slot, 1), Bech32Variant.bech32m),
    address: Base58Check.encodeRaw(blake3(_firstPublicKey(seed, slot, 0), 20)),
  );
}

/// The public key at m/43'/1899'/0'/slot'/0'/purpose'/0.
List<int> _firstPublicKey(List<int> seed, int slot, int purpose) {
  var key = _XPriv.fromBytes(blake3DeriveKey('BitNames seed', seed, 96));
  for (final index in [43, 1899, 0, slot, 0, purpose]) {
    key = key.hardened(index);
  }
  return ristrettoPublicKey(key.child(0).secret);
}

/// A secret key with its chain code, after the bip32ish crate on ristretto255 and BLAKE3.
class _XPriv {
  final BigInt secret;
  final List<int> chainCode;

  const _XPriv(this.secret, this.chainCode);

  /// 64 big-endian bytes of the scalar, then 32 of the chain code.
  factory _XPriv.fromBytes(List<int> bytes) => _XPriv(
    bytes.take(64).fold(BigInt.zero, (n, byte) => (n << 8) | BigInt.from(byte)) % ristrettoOrder,
    bytes.sublist(64, 96),
  );

  _XPriv hardened(int index) => _tweak([0, ...littleEndian32(secret), ..._bigEndian4(index | 1 << 31)]);

  _XPriv child(int index) => _tweak([...ristrettoPublicKey(secret), ..._bigEndian4(index)]);

  _XPriv _tweak(List<int> data) {
    final tweak = _XPriv.fromBytes(blake3KeyedHash(chainCode, data, 96));
    return _XPriv((secret + tweak.secret) % ristrettoOrder, tweak.chainCode);
  }
}

List<int> _bigEndian4(int n) => [for (var shift = 24; shift >= 0; shift -= 8) (n >> shift) & 0xff];
