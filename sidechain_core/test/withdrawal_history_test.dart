import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/well_known_types/google/protobuf/wrappers.pb.dart';
import 'package:sidechain_core/gen/cusf/common/v1/common.pb.dart';
import 'package:sidechain_core/gen/cusf/mainchain/v1/validator.connect.client.dart';
import 'package:sidechain_core/gen/cusf/mainchain/v1/validator.pb.dart';
import 'package:sidechain_core/providers/sidechain/withdrawal_history_provider.dart';

const _slot = 9;
const _activation = 100;

final _m6tx = [
  '02000000',
  '01',
  '00' * 36,
  '00',
  'ffffffff',
  '04',
  'e803000000000000',
  '03b45151',
  '0000000000000000',
  '036a0100',
  '50c3000000000000',
  '160014${'11' * 20}',
  'a861000000000000',
  '160014${'22' * 20}',
  '00000000',
].join();

BlockHeaderInfo _header(int height, String hash) => BlockHeaderInfo(
  height: height,
  blockHash: ReverseHex(hex: StringValue(value: hash)),
);

GetTwoWayPegDataResponse_ResponseItem _block(int height, List<WithdrawalBundleEvent> events) {
  return GetTwoWayPegDataResponse_ResponseItem(
    blockHeaderInfo: _header(height, 'hash$height'),
    blockInfo: BlockInfo(events: [for (final e in events) BlockInfo_Event(withdrawalBundle: e)]),
  );
}

WithdrawalBundleEvent _submitted(String m6id) => WithdrawalBundleEvent(
  m6id: ConsensusHex(hex: StringValue(value: m6id)),
  event: WithdrawalBundleEvent_Event(submitted: WithdrawalBundleEvent_Event_Submitted()),
);

WithdrawalBundleEvent _failed(String m6id) => WithdrawalBundleEvent(
  m6id: ConsensusHex(hex: StringValue(value: m6id)),
  event: WithdrawalBundleEvent_Event(failed: WithdrawalBundleEvent_Event_Failed()),
);

WithdrawalBundleEvent _succeeded(String m6id) => WithdrawalBundleEvent(
  m6id: ConsensusHex(hex: StringValue(value: m6id)),
  event: WithdrawalBundleEvent_Event(
    succeeded: WithdrawalBundleEvent_Event_Succeeded(
      sequenceNumber: UInt64Value(value: Int64(3)),
      transaction: ConsensusHex(hex: StringValue(value: _m6tx)),
    ),
  ),
);

/// A mainchain that answers each call with an error when [answer] completes.
class _Held implements Transport {
  final answer = Completer<void>();

  @override
  Future<UnaryResponse<I, O>> unary<I extends Object, O extends Object>(
    Spec<I, O> spec,
    I input, [
    CallOptions? options,
  ]) async {
    await answer.future;
    throw ConnectException(Code.unavailable, 'the enforcer stopped');
  }

  @override
  Future<StreamResponse<I, O>> stream<I extends Object, O extends Object>(
    Spec<I, O> spec,
    Stream<I> input, [
    CallOptions? options,
  ]) {
    throw UnimplementedError(spec.procedure);
  }
}

/// A mainchain with one block per height, from the activation height up to [tip].
class _Chain implements Transport {
  int tip;
  String Function(int height) hashAt = (height) => 'hash$height';
  final Map<int, List<WithdrawalBundleEvent>> events;
  final List<String> pegStarts = [];
  Map<String, int> votes = {};

  _Chain({required this.tip, required this.events});

  Object _answer(String procedure, Object input) {
    switch (procedure) {
      case '/cusf.mainchain.v1.ValidatorService/GetChainTip':
        return GetChainTipResponse(blockHeaderInfo: _header(tip, hashAt(tip)));
      case '/cusf.mainchain.v1.ValidatorService/GetSidechains':
        return GetSidechainsResponse(
          sidechains: [
            GetSidechainsResponse_SidechainInfo(
              sidechainNumber: UInt32Value(value: _slot),
              activationHeight: UInt32Value(value: _activation),
            ),
          ],
        );
      case '/cusf.mainchain.v1.ValidatorService/GetBlockHeaderInfo':
        final request = input as GetBlockHeaderInfoRequest;
        return GetBlockHeaderInfoResponse(
          headerInfos: [for (var h = tip; h >= tip - request.maxAncestors; h--) _header(h, hashAt(h))],
        );
      case '/cusf.mainchain.v1.ValidatorService/GetTwoWayPegData':
        final request = input as GetTwoWayPegDataRequest;
        final start = request.startBlockHash.hex.value;
        pegStarts.add(start);
        final from = [for (var h = _activation; h <= tip; h++) h].firstWhere((h) => hashAt(h) == start);
        return GetTwoWayPegDataResponse(
          blocks: [
            for (var h = from; h <= tip; h++)
              GetTwoWayPegDataResponse_ResponseItem(
                blockHeaderInfo: _header(h, hashAt(h)),
                blockInfo: BlockInfo(
                  events: [
                    for (final e in events[h] ?? <WithdrawalBundleEvent>[]) BlockInfo_Event(withdrawalBundle: e),
                  ],
                ),
              ),
          ],
        );
      case '/cusf.mainchain.v1.ValidatorService/GetWithdrawalBundleProposals':
        expect((input as GetWithdrawalBundleProposalsRequest).sidechainId.value, _slot);
        return GetWithdrawalBundleProposalsResponse(
          proposals: [
            for (final MapEntry(:key, :value) in votes.entries)
              GetWithdrawalBundleProposalsResponse_ResponseItem(
                m6id: ConsensusHex(hex: StringValue(value: key)),
                voteCount: UInt32Value(value: value),
              ),
          ],
        );
      case '/cusf.mainchain.v1.ValidatorService/GetChainInfo':
        return GetChainInfoResponse(
          bip300Constants: GetChainInfoResponse_Bip300Constants(withdrawalBundleInclusionThreshold: 6048),
        );
    }
    throw UnimplementedError(procedure);
  }

  @override
  Future<UnaryResponse<I, O>> unary<I extends Object, O extends Object>(
    Spec<I, O> spec,
    I input, [
    CallOptions? options,
  ]) async {
    return UnaryResponse(spec, Headers(), _answer(spec.procedure, input) as O, Headers());
  }

  @override
  Future<StreamResponse<I, O>> stream<I extends Object, O extends Object>(
    Spec<I, O> spec,
    Stream<I> input, [
    CallOptions? options,
  ]) {
    throw UnimplementedError(spec.procedure);
  }
}

void main() {
  group('bundleEvents', () {
    test('reads submit, fail and pay events with the mainchain height', () {
      final records = bundleEvents([
        _block(101, [_submitted('aa')]),
        _block(102, [_failed('aa'), _succeeded('bb')]),
      ]);
      expect(records.map((r) => (r.m6id, r.height, r.status)).toList(), [
        ('aa', 101, BundleStatus.pending),
        ('aa', 102, BundleStatus.failed),
        ('bb', 102, BundleStatus.paidOut),
      ]);
      expect(records.last.sequenceNumber, 3);
      expect(records.last.transactionHex, _m6tx);
    });

    test('reads the time of the mainchain block', () {
      final block = _block(101, [_submitted('aa')]);
      block.blockHeaderInfo.timestamp = Int64(1761962400);
      final records = bundleEvents([
        block,
        _block(102, [_failed('bb')]),
      ]);
      expect(records.first.time, DateTime.fromMillisecondsSinceEpoch(1761962400 * 1000));
      expect(records.last.time, isNull);
    });

    test('skips a block with no block info', () {
      final records = bundleEvents([GetTwoWayPegDataResponse_ResponseItem(blockHeaderInfo: _header(101, 'x'))]);
      expect(records, isEmpty);
    });
  });

  group('mergeBundles', () {
    test('a decided bundle keeps the height of its submit', () {
      final merged = mergeBundles(
        [const BundleRecord(m6id: 'aa', height: 101, status: BundleStatus.pending)],
        [
          BundleRecord(
            m6id: 'aa',
            height: 140,
            status: BundleStatus.paidOut,
            transactionHex: _m6tx,
            time: DateTime(2026),
          ),
        ],
      );
      expect(merged.single.height, 101);
      expect(merged.single.status, BundleStatus.paidOut);
      expect(merged.single.time, isNull);
      expect(merged.single.transactionHex, _m6tx);
    });

    test('a second submit moves the bundle to the new height', () {
      final merged = mergeBundles(
        [const BundleRecord(m6id: 'aa', height: 101, status: BundleStatus.failed)],
        [const BundleRecord(m6id: 'aa', height: 150, status: BundleStatus.pending)],
      );
      expect(merged.single.height, 150);
      expect(merged.single.status, BundleStatus.pending);
    });

    test('sorts by height, then by hash', () {
      final merged = mergeBundles(
        [],
        [
          const BundleRecord(m6id: 'cc', height: 120, status: BundleStatus.pending),
          const BundleRecord(m6id: 'bb', height: 110, status: BundleStatus.pending),
          const BundleRecord(m6id: 'aa', height: 120, status: BundleStatus.pending),
        ],
      );
      expect(merged.map((b) => b.m6id), ['bb', 'aa', 'cc']);
    });
  });

  test('cacheOnChain needs the same height and hash', () {
    const cache = WithdrawalHistoryCache(bundles: [], lastBlockHash: 'h5', lastBlockHeight: 5, activationHeight: 1);
    expect(cacheOnChain(cache, [_header(6, 'h6'), _header(5, 'h5')]), isTrue);
    expect(cacheOnChain(cache, [_header(6, 'h6'), _header(5, 'other')]), isFalse);
    expect(cacheOnChain(cache, [_header(6, 'h6')]), isFalse);
  });

  group('bundlePayout', () {
    test('counts the outputs after the treasury, except OP_RETURN', () {
      final payout = bundlePayout(_m6tx);
      expect(payout.count, 2);
      expect(payout.totalSats, 75000);
    });

    test('throws on a short transaction', () {
      expect(() => bundlePayout('0200'), throwsFormatException);
    });
  });

  group('nextWithdrawalBundle', () {
    test('a pending bundle shows its height', () {
      expect(
        nextWithdrawalBundle(pending: true, heightCreated: 812, lastFailedHeight: 0, blockCount: 900),
        'Pending since height 812',
      );
      expect(nextWithdrawalBundle(pending: true, heightCreated: 0, lastFailedHeight: 0, blockCount: 900), 'Pending');
    });

    test('after a failure the chain waits four blocks', () {
      expect(
        nextWithdrawalBundle(pending: false, heightCreated: 0, lastFailedHeight: 898, blockCount: 900),
        'In 3 blocks',
      );
      expect(
        nextWithdrawalBundle(pending: false, heightCreated: 0, lastFailedHeight: 896, blockCount: 900),
        'Waiting for withdrawals',
      );
    });

    test('with no failure the chain waits for withdrawals', () {
      expect(
        nextWithdrawalBundle(pending: false, heightCreated: 0, lastFailedHeight: 0, blockCount: 3),
        'Waiting for withdrawals',
      );
    });
  });

  group('myBundleWithdrawals', () {
    Map<String, dynamic> output(String address, Map<String, dynamic> content) => {
      'address': address,
      'content': content,
    };

    test('keeps the withdrawals that pay from a wallet address', () {
      final bundle = {
        'spend_utxos': [
          [
            {'Regular': {}},
            output('mine1', {
              'Withdrawal': {'value_sats': 5000, 'main_fee_sats': 300, 'main_address': 'bc1qa'},
            }),
          ],
          [
            {'Regular': {}},
            output('theirs', {
              'Withdrawal': {'value_sats': 7000, 'main_fee_sats': 400, 'main_address': 'bc1qb'},
            }),
          ],
          [
            {'Regular': {}},
            output('mine2', {
              'BitcoinWithdrawal': {'value': 9000, 'main_fee': 100, 'main_address': 'bc1qc'},
            }),
          ],
          [
            {'Regular': {}},
            output('mine1', {'Value': 1}),
          ],
        ],
      };
      expect(myBundleWithdrawals(bundle, {'mine1', 'mine2'}), [
        withdrawalKey('bc1qa', 5000, 300),
        withdrawalKey('bc1qc', 9000, 100),
      ]);
    });

    test('no bundle has no withdrawals', () {
      expect(myBundleWithdrawals(null, {'mine1'}), isEmpty);
    });

    test('throws on a bundle with no spend_utxos', () {
      expect(() => myBundleWithdrawals({'tx': {}}, {'mine1'}), throwsFormatException);
    });
  });

  group('bundleVotes', () {
    test('shows the votes against the threshold', () {
      expect(bundleVotes(1506, 6048), '1506 / 6048');
    });

    test('shows the votes alone when the enforcer gives no threshold', () {
      expect(bundleVotes(7, 0), '7');
    });

    test('shows a dash for a bundle the mainchain decided', () {
      expect(bundleVotes(null, 6048), '—');
    });
  });

  group('readWithdrawalHistory', () {
    late _Chain chain;
    late ValidatorServiceClient validator;

    setUp(() {
      chain = _Chain(
        tip: 110,
        events: {
          103: [_submitted('aa')],
          108: [_succeeded('aa'), _submitted('bb')],
        },
      );
      validator = ValidatorServiceClient(chain);
    });

    test('a first read starts at the activation block', () async {
      final history = await readWithdrawalHistory(validator, _slot, null);
      expect(chain.pegStarts, ['hash$_activation']);
      expect(history.lastBlockHeight, 110);
      expect(history.bundles.map((b) => (b.m6id, b.height, b.status)), [
        ('aa', 103, BundleStatus.paidOut),
        ('bb', 108, BundleStatus.pending),
      ]);
    });

    test('an unchanged tip returns the same cache', () async {
      final first = await readWithdrawalHistory(validator, _slot, null);
      final second = await readWithdrawalHistory(validator, _slot, first);
      expect(identical(first, second), isTrue);
      expect(chain.pegStarts, hasLength(1));
    });

    test('a new block reads from the cached block only', () async {
      final first = await readWithdrawalHistory(validator, _slot, null);
      chain.tip = 112;
      chain.events[112] = [_failed('bb')];
      final next = await readWithdrawalHistory(validator, _slot, first);
      expect(chain.pegStarts.last, 'hash110');
      expect(next.bundles.last.status, BundleStatus.failed);
      expect(next.bundles.last.height, 108);
    });

    test('a reorg past the cached block reads again from the activation block', () async {
      final first = await readWithdrawalHistory(validator, _slot, null);
      chain.tip = 112;
      chain.hashAt = (height) => height >= 109 ? 'fork$height' : 'hash$height';
      chain.events.remove(108);
      final next = await readWithdrawalHistory(validator, _slot, first);
      expect(chain.pegStarts.last, 'hash$_activation');
      expect(next.bundles.single.status, BundleStatus.pending);
    });

    test('a read holds the votes of each bundle that waits for votes', () async {
      chain.votes = {'bb': 42};
      final first = await readWithdrawalHistory(validator, _slot, null);
      expect(first.votes, {'bb': 42});
      expect(first.voteThreshold, 6048);

      chain.tip = 111;
      chain.votes = {'bb': 43};
      final next = await readWithdrawalHistory(validator, _slot, first);
      expect(next.votes, {'bb': 43});
    });

    test('an inactive slot is an error', () async {
      await expectLater(readWithdrawalHistory(validator, 3, null), throwsStateError);
    });
  });

  test('a read that ends after dispose leaves the provider alone', () async {
    final held = _Held();
    final provider = WithdrawalHistoryProvider(validator: () => ValidatorServiceClient(held), slot: () => _slot);
    provider.addListener(() {});

    provider.dispose();
    held.answer.complete();
    await pumpEventQueue();

    expect(provider.error, isNull);
  });
}
