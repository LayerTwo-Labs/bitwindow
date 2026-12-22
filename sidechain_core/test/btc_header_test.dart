import 'package:flutter_test/flutter_test.dart';
import 'package:sidechain_core/models/btc_header.dart';

const _tip = {
  'height': 10,
  'hash': '7b6e41ce059cf4408c2ed6362129f4e3f55ef8411a87a282df436dc8a6d02c3d',
  'prev_hash': '0f9188f13cb7b2c71f2a335e3a4fc328bf5beb436012afca590b1a11466e2206',
  'version': 1129531185,
  'merkle_root': 'a5fb0b45',
  'time': 1796969658,
  'bits': '207fffff',
  'nonce': 4,
  'chainwork': '0000000000000000000000000000000000000000000000000000000000000016',
  'median_time_past': 1796969658,
  'arrived_l2_height': 3,
  'in_best_chain': true,
  'raw': '00',
};

void main() {
  test('BtcHeaderInfo reads the node JSON', () {
    final h = BtcHeaderInfo.fromJson(_tip);
    expect(h.height, 10);
    expect(h.version, 1129531185);
    expect(h.inBestChain, isTrue);
    expect(h.shortHash, '7b6e41...d02c3d');
    expect(h.chainworkDisplay, '0x16');
    expect(h.bitsDisplay, '0x207fffff');
    expect(h.arrivedDisplay, '3');
  });

  test('the anchor has no L2 block', () {
    final h = BtcHeaderInfo.fromJson({..._tip, 'arrived_l2_height': null, 'chainwork': '0' * 63 + '2'});
    expect(h.arrivedL2Height, -1);
    expect(h.arrivedDisplay, '—');
    expect(h.chainworkDisplay, '0x2');
  });

  test('RelayBtcHeadersResult reads nulls', () {
    final r = RelayBtcHeadersResult.fromJson({
      'txid': null,
      'pending_txid': null,
      'count': 0,
      'first_height': null,
      'last_height': null,
      'source_tip_height': 16,
      'source_tip_hash': 'ab',
      'note': 'BTC block 17 is more than 2 h ahead of the ECX clock; mine an ECX block',
    });
    expect(r.txid, isNull);
    expect(r.pendingTxid, isNull);
    expect(r.count, 0);
    expect(r.firstHeight, isNull);
    expect(r.sourceTipHeight, 16);
    expect(r.note, contains('ECX clock'));

    final sent = RelayBtcHeadersResult.fromJson({
      'txid': 'tx',
      'count': 6,
      'first_height': 11,
      'last_height': 16,
      'source_tip_height': 16,
      'source_tip_hash': 'ab',
    });
    expect((sent.txid, sent.count, sent.firstHeight, sent.lastHeight), ('tx', 6, 11, 16));
  });

  group('BtcChainInfo', () {
    test('test mode names the local guest', () {
      final info = BtcChainInfo.fromJson({
        'mode': 'test',
        'guest_network': 'regtest',
        'anchor_height': 0,
        'anchor_hash': '0f9188f1',
        'tip_height': 110,
        'source_kind': 'core',
        'source_host': '127.0.0.1:19843',
        'source_tip': 110,
        'source_error': null,
      });
      expect(info.isReal, isFalse);
      expect(info.tag, 'test');
      expect(info.modeLine, 'Test headers: local regtest BTC guest (not real Bitcoin)');
      expect(info.syncLine, 'CoinShift tip 110 / source tip 110');
    });

    test('real mode names the source and the checkpoint, and says when it syncs', () {
      final info = BtcChainInfo.fromJson({
        'mode': 'real',
        'guest_network': 'bitcoin',
        'anchor_height': 979776,
        'anchor_hash': '00000000000000000000c067',
        'tip_height': 979776,
        'source_kind': 'esplora',
        'source_host': 'mempool.space',
        'source_tip': 981045,
      });
      expect(info.tag, 'mainnet');
      expect(info.syncing, isTrue);
      expect(
        info.modeLine,
        'Real Bitcoin mainnet headers from the Esplora API at mempool.space, checkpoint 979776',
      );
      expect(info.syncLine, 'CoinShift tip 979776 / source tip 981045 (syncing)');
    });

    test('an unreachable source says why', () {
      final info = BtcChainInfo.fromJson({
        'mode': 'real',
        'tip_height': 979800,
        'source_kind': 'core',
        'source_host': '127.0.0.1:8332',
        'source_error': 'connection refused',
      });
      expect(info.modeLine, contains('the Bitcoin Core node at 127.0.0.1:8332'));
      expect(info.syncLine, 'CoinShift tip 979800; source unreachable: connection refused');
    });

    test('test LTC headers are forged by CoinShift', () {
      final info = BtcChainInfo.fromJson({
        'chain': 'ltc',
        'mode': 'test',
        'guest_network': 'regtest',
        'tip_height': 7,
        'source_kind': 'forge',
      });
      expect(info.isLtc, isTrue);
      expect(info.symbol, 'LTC');
      expect(info.modeLine, 'Test headers: forged by CoinShift under Litecoin regtest rules (not real Litecoin)');
      expect(info.syncLine, 'CoinShift tip 7; new test headers are forged when you relay');
    });

    test('real LTC names Litecoin, its source and the checkpoint', () {
      final info = BtcChainInfo.fromJson({
        'chain': 'ltc',
        'mode': 'real',
        'guest_network': 'litecoin',
        'anchor_height': 3233664,
        'tip_height': 3233664,
        'source_kind': 'core',
        'source_host': '127.0.0.1:9332',
      });
      expect(
        info.modeLine,
        'Real Litecoin mainnet headers from the Litecoin Core node at 127.0.0.1:9332, checkpoint 3233664',
      );
      expect(info.syncLine, 'CoinShift tip 3233664; no LTC source configured');
    });

    test('a node without the chain field is BTC', () {
      expect(BtcChainInfo.fromJson({'mode': 'test'}).chain, 'btc');
    });
  });
}
