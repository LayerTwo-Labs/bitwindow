import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/sidechain_core.dart';
import 'package:sidechain_core/utils/base58.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

void main() {
  const regtest = BitcoinNetwork.BITCOIN_NETWORK_REGTEST;
  const mainnet = BitcoinNetwork.BITCOIN_NETWORK_MAINNET;
  const p2pkh = 'mnLFNzA8i3VBecKpDvDFhm9SMCkaSF6p1r';
  final p2sh = Base58Check.encode(0xc4, List.filled(20, 7))!;

  test('legacy test addresses show with the mainnet prefixes 1 and 3', () {
    expect(displayAddress(p2pkh), startsWith('1'));
    expect(displayAddress(p2sh), startsWith('3'));
    expect(Base58Check.decode(displayAddress(p2pkh))!.payload, Base58Check.decode(p2pkh)!.payload);
  });

  test('a shown address goes back to the test prefix for a test node, and stays on mainnet', () {
    expect(nodeAddress(displayAddress(p2pkh), regtest), p2pkh);
    expect(nodeAddress(displayAddress(p2sh), BitcoinNetwork.BITCOIN_NETWORK_SIGNET), p2sh);
    expect(nodeAddress(p2pkh, regtest), p2pkh);
    expect(nodeAddress(displayAddress(p2pkh), mainnet), displayAddress(p2pkh));
  });

  test('a test network accepts both forms; mainnet still refuses test addresses', () {
    expect(addressError(displayAddress(p2pkh), regtest), isNull);
    expect(addressError(p2pkh, regtest), isNull);
    expect(addressError(p2pkh, mainnet), isNotNull);
  });

  test('segwit and taproot addresses show as bc1 and go back to the test prefix for a test node', () {
    const segwit = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';
    const taproot = 'tb1pqqqqp399et2xygdj5xreqhjjvcmzhxw4aywxecjdzew6hylgvsesf3hn0c';
    final shownSegwit = displayAddress(segwit);
    final shownTaproot = displayAddress(taproot);
    expect(shownSegwit, startsWith('bc1q'));
    expect(shownTaproot, startsWith('bc1p'));
    expect(addressError(shownSegwit, mainnet), isNull);
    expect(addressError(shownTaproot, mainnet), isNull);
    expect(nodeAddress(shownSegwit, regtest), segwit);
    expect(nodeAddress(shownTaproot, BitcoinNetwork.BITCOIN_NETWORK_TESTNET), taproot);
    expect(addressError(shownSegwit, regtest), isNull);
    expect(nodeAddress(shownSegwit, mainnet), shownSegwit);
  });
}
