import 'package:get_it/get_it.dart';
import 'package:sidechain_core/gen/bitwindowd/v1/bitwindowd.pbenum.dart';
import 'package:sidechain_core/providers/bitcoin_conf_provider.dart';
import 'package:sidechain_core/utils/base58.dart';
import 'package:sidechain_core/utils/bech32.dart';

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
  final match = prefix != null
      ? prefix == encoding.hrp || prefix == _mainnetHrp
      : encoding.versions.contains(version) || _testVersionOf.containsKey(version);
  return match ? null : '$address is not a ${encoding.name} address';
}

/// Mainnet base58 version bytes ('1' P2PKH, '3' P2SH) and their test-network counterparts.
const _testVersionOf = {0x00: 0x6f, 0x05: 0xc4};

/// [address] re-encoded with [version] when it is a base58 address of a version in [from].
String _reversion(String address, Map<int, int> from) {
  final decoded = Base58Check.decode(address);
  if (decoded == null || !decoded.checksumValid || decoded.payload.length != 20) {
    return address;
  }
  final to = from[decoded.versionByte];
  return to == null ? address : Base58Check.encode(to, decoded.payload) ?? address;
}

const _mainnetHrp = 'bc';

/// [address] with the bech32 prefix [hrp] when it is a valid segwit or taproot address of another prefix.
String _rehrp(String address, String hrp) {
  final prefix = _segwitPrefix(address);
  if (prefix == null || prefix == hrp) {
    return address;
  }
  final decoded = decodeBech32(address)!;
  return encodeBech32(hrp, decoded.words, decoded.variant);
}

/// [address] as shown on every network, in mainnet form: '1', '3' or 'bc1'.
String displayAddress(String address) =>
    _rehrp(_reversion(address, {for (final e in _testVersionOf.entries) e.value: e.key}), _mainnetHrp);

/// [address] as the node of [network] reads it: a mainnet-form address takes the prefix of a test network.
String nodeAddress(String address, BitcoinNetwork network) {
  final encoding = _encodingOf(network);
  if (encoding == null || encoding.hrp == _mainnetHrp) {
    return address;
  }
  final legacy = _reversion(address, _testVersionOf);
  return _segwitPrefix(legacy) == _mainnetHrp ? _rehrp(legacy, encoding.hrp) : legacy;
}

/// True when [query], in lower case, is part of [address] in the form of the node or in the form shown.
bool addressMatchesSearch(String address, String query) =>
    address.toLowerCase().contains(query) || displayAddress(address).toLowerCase().contains(query);

/// [address], trimmed, as the node BitWindow runs reads it.
String nodeAddressOfNode(String address) => GetIt.I.isRegistered<BitcoinConfProvider>()
    ? nodeAddress(address.trim(), GetIt.I.get<BitcoinConfProvider>().network)
    : address.trim();
