import 'package:sidechain_core/mocks/mocks.dart';
import 'package:sidechain_core/models/btc_header.dart';

/// A CoinShift node whose BTC header chain is at [tip], with one header per height from 0.
MockCoinShiftRPC btcChainRPC(int tip) {
  String hash(int h) => h == tip ? '7b6e41ce${'0' * 56}' : h.toRadixString(16).padLeft(64, 'a');
  return MockCoinShiftRPC()
    ..btcHeaders = [
      for (var h = 0; h <= tip; h++)
        BtcHeaderInfo(
          height: h,
          hash: hash(h),
          prevHash: h == 0 ? '0' * 64 : hash(h - 1),
          version: 1129531185,
          merkleRoot: '',
          time: 1796969658 + h,
          bits: '207fffff',
          nonce: 0,
          chainwork: (2 * (h + 1)).toRadixString(16).padLeft(64, '0'),
          medianTimePast: 1796969658,
          arrivedL2Height: h == 0 ? -1 : h,
          inBestChain: true,
          raw: '',
        ),
    ];
}

/// Gives [rpc] an LTC header chain from [anchor] to [tip], one header per height.
MockCoinShiftRPC withLtcHeaders(MockCoinShiftRPC rpc, int anchor, int tip) {
  String hash(int h) => h == tip ? 'c0ffee00${'0' * 56}' : h.toRadixString(16).padLeft(64, 'b');
  return rpc
    ..ltcHeaders = [
      for (var h = anchor; h <= tip; h++)
        BtcHeaderInfo(
          height: h,
          hash: hash(h),
          prevHash: h == anchor ? '0' * 64 : hash(h - 1),
          version: 0x43534c31,
          merkleRoot: '',
          time: 1796969658 + h,
          bits: '207fffff',
          nonce: 0,
          chainwork: (2 * (h - anchor + 1)).toRadixString(16).padLeft(64, '0'),
          medianTimePast: 1796969658,
          arrivedL2Height: h == anchor ? -1 : h,
          inBestChain: true,
          raw: '',
        ),
    ];
}

/// Gives [rpc] a forged-looking BCH header chain from [anchor] to [tip], one header per height.
MockCoinShiftRPC withBchHeaders(MockCoinShiftRPC rpc, int anchor, int tip) {
  String hash(int h) => h == tip ? 'bcbcbc00${'0' * 56}' : h.toRadixString(16).padLeft(64, 'c');
  return rpc
    ..bchHeaders = [
      for (var h = anchor; h <= tip; h++)
        BtcHeaderInfo(
          height: h,
          hash: hash(h),
          prevHash: h == anchor ? '0' * 64 : hash(h - 1),
          version: 0x43534831,
          merkleRoot: '',
          time: 1798522703 + h,
          bits: '207fffff',
          nonce: 0,
          chainwork: (2 * (h - anchor + 1)).toRadixString(16).padLeft(64, '0'),
          medianTimePast: 1798522703,
          arrivedL2Height: h == anchor ? -1 : h,
          inBestChain: true,
          raw: '',
        ),
    ];
}

/// Gives [rpc] an XMR header chain from [anchor] to [tip], one header per height, 2 minutes apart.
MockCoinShiftRPC withXmrHeaders(MockCoinShiftRPC rpc, int anchor, int tip) {
  String id(int h) => h == tip ? 'e229401c${'0' * 50}be01aa' : h.toRadixString(16).padLeft(64, 'd');
  return rpc
    ..xmrHeaders = [
      for (var h = anchor; h <= tip; h++)
        XmrHeaderInfo(
          height: h,
          id: id(h),
          prevId: h == anchor ? '0' * 64 : id(h - 1),
          timestamp: 1797827169 + 120 * (h - anchor),
          txCount: 47,
          difficulty: h == anchor ? null : '781799018475',
          cumulativeDifficulty: '745555820111611716',
          arrivedL2Height: h == anchor ? -1 : 9,
        ),
    ];
}
