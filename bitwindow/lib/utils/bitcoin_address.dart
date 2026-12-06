import 'package:bitwindow/utils/base58.dart';
import 'package:bitwindow/utils/bech32.dart';
import 'package:sidechain_core/sidechain_core.dart';

typedef _Encoding = ({String name, String hrp, Set<int> versions});

const _knownPrefixes = {'bc', 'tb', 'bcrt'};

/// The address encoding of [network]. eCash uses the mainnet encoding.
_Encoding? _encodingOf(BitcoinNetwork network) => switch (network) {
  BitcoinNetwork.BITCOIN_NETWORK_MAINNET => (name: 'Mainnet', hrp: 'bc', versions: {0x00, 0x05}),
  BitcoinNetwork.BITCOIN_NETWORK_ECASH => (name: 'eCash', hrp: 'bc', versions: {0x00, 0x05}),
  BitcoinNetwork.BITCOIN_NETWORK_TESTNET => (name: 'Testnet', hrp: 'tb', versions: {0x6f, 0xc4}),
  BitcoinNetwork.BITCOIN_NETWORK_SIGNET => (name: 'Signet', hrp: 'tb', versions: {0x6f, 0xc4}),
  BitcoinNetwork.BITCOIN_NETWORK_REGTEST => (name: 'Regtest', hrp: 'bcrt', versions: {0x6f, 0xc4}),
  _ => null,
};

/// The bech32 prefix of a valid segwit address, or null.
String? _segwitPrefix(String address) {
  final decoded = decodeBech32(address);
  if (decoded == null || decoded.words.isEmpty || !_knownPrefixes.contains(decoded.hrp)) {
    return null;
  }
  final version = decoded.words.first;
  final List<int> program;
  try {
    program = convertBits(decoded.words.sublist(1), 5, 8, pad: false);
  } on FormatException {
    return null;
  }
  final valid = switch (version) {
    0 => decoded.variant == Bech32Variant.bech32 && (program.length == 20 || program.length == 32),
    <= 16 => decoded.variant == Bech32Variant.bech32m && program.length >= 2 && program.length <= 40,
    _ => false,
  };
  return valid ? decoded.hrp : null;
}

/// The version byte of a valid base58 address, or null.
int? _base58Version(String address) {
  final decoded = Base58Check.decode(address);
  if (decoded == null || !decoded.checksumValid || decoded.payload.length != 20) {
    return null;
  }
  return decoded.versionByte;
}

/// Why [address] is not an address of [network], or null when it is one.
String? addressError(String address, BitcoinNetwork network) {
  final encoding = _encodingOf(network);
  if (encoding == null) {
    return null;
  }
  final prefix = _segwitPrefix(address);
  final version = prefix == null ? _base58Version(address) : null;
  if (prefix == null && version == null) {
    return 'Invalid address';
  }
  final match = prefix != null ? prefix == encoding.hrp : encoding.versions.contains(version);
  return match ? null : '$address is not a ${encoding.name} address';
}
