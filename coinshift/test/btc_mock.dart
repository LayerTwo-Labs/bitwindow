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
