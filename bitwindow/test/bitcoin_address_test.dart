import 'package:bitwindow/utils/bitcoin_address.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/sidechain_core.dart';

const _regtest = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
const _mainnet = BitcoinNetwork.BITCOIN_NETWORK_MAINNET;

void main() {
  group('addressError', () {
    final valid = {
      'bcrt1qwsfaudajafgmp476ycwz0cnyrjaa9cdkypz999': _regtest,
      'BCRT1QWSFAUDAJAFGMP476YCWZ0CNYRJAA9CDKYPZ999': _regtest,
      'bcrt1pv98mw24trgy6f09vdp3atcg8cmw72lps64hm5na3d2m4ts6un53qnt7a7v': _regtest,
      'mo3F3REd2ta4u2vc2CZpsJVC7ZgXQ8KkUf': _regtest,
      '2MzQwSSnBHWHqSAqtTVQ6v47XtaisrJa1Vc': _regtest,
      'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx': BitcoinNetwork.BITCOIN_NETWORK_SIGNET,
      'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq': _mainnet,
      'bc1p5d7rjq7g6rdk2yhzks9smlaqtedr4dekq08ge8ztwac72sfr9rusxg3297': _mainnet,
      '1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2': _mainnet,
      '3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy': BitcoinNetwork.BITCOIN_NETWORK_ECASH,
    };
    valid.forEach((address, network) {
      test('$address is an address of ${network.name}', () {
        expect(addressError(address, network), isNull);
      });
    });

    final otherNetwork = {
      'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq': 'Regtest',
      'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx': 'Regtest',
      '1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2': 'Regtest',
    };
    otherNetwork.forEach((address, name) {
      test('$address is refused on regtest', () {
        expect(addressError(address, _regtest), '$address is not a $name address');
      });
    });

    test('a regtest address is refused on mainnet', () {
      expect(
        addressError('mo3F3REd2ta4u2vc2CZpsJVC7ZgXQ8KkUf', _mainnet),
        'mo3F3REd2ta4u2vc2CZpsJVC7ZgXQ8KkUf is not a Mainnet address',
      );
    });

    for (final address in [
      'bcrt1qwsfaudajafgmp476ycwz0cnyrjaa9cdkypz99q',
      'mo3F3REd2ta4u2vc2CZpsJVC7ZgXQ8KkUe',
      'ltc1qg82h0jy6e9wq0vz0dl5tk6n8gydpwqyf5mwhzr',
      'hello',
      '',
    ]) {
      test('"$address" is not a valid address', () {
        expect(addressError(address, _regtest), 'Invalid address');
      });
    }

    test('a segwit v0 program with a bech32m checksum is refused', () {
      // BIP350 test vector: v0 program encoded with bech32m.
      expect(addressError('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kemeawh', _mainnet), 'Invalid address');
    });
  });
}
