import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/well_known_types/google/protobuf/wrappers.pb.dart';
import 'package:sidechain_core/gen/cusf/common/v1/common.pb.dart';
import 'package:sidechain_core/gen/cusf/mainchain/v1/validator.connect.client.dart';
import 'package:sidechain_core/gen/cusf/mainchain/v1/validator.pb.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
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
      expect(records.map((r) => r.paidHeight), [null, null, 102]);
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
            paidHeight: 140,
            transactionHex: _m6tx,
            time: DateTime(2026),
          ),
        ],
      );
      expect(merged.single.height, 101);
      expect(merged.single.paidHeight, 140);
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
        'Pending since height\u00A0812',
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
      expect(bundleVotes(1506, 6048), '1 506 of 6 048');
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

  group('bundleVerdict', () {
    Map<String, dynamic> known(String status) => {
      'info': {
        'Known': {'spend_utxos': []},
      },
      'status': status,
    };

    test('a bundle the chain built and stands behind is real', () {
      for (final status in ['Pending', 'Submitted', 'Confirmed']) {
        expect(bundleVerdict(known(status)), BundleVerdict.real, reason: status);
      }
    });

    test('a bundle the node has no record of gets no verdict', () {
      expect(bundleVerdict(null), isNull, reason: 'the node can be behind the submit');
    });

    test('an answer of another shape is an error', () {
      expect(() => bundleVerdict('Unknown'), throwsFormatException);
    });

    test('a bundle the chain saw but did not build is an attack', () {
      expect(bundleVerdict({'info': 'Unknown', 'status': 'Submitted'}), BundleVerdict.attack);
      expect(
        bundleVerdict({
          'info': {
            'UnknownConfirmed': {'spend_utxos': {}},
          },
          'status': 'Confirmed',
        }),
        BundleVerdict.attack,
      );
    });

    test('a bundle the chain built and gave up is abandoned', () {
      for (final status in ['Dropped', 'Failed', 'SubmittedUnexpected']) {
        expect(bundleVerdict(known(status)), BundleVerdict.abandoned, reason: status);
      }
    });
  });

  test('sameM6id matches either byte order', () {
    final id = '00' * 31 + 'ff';
    expect(sameM6id(id, 'ff${'00' * 31}'), isTrue);
    expect(sameM6id(id, id.toUpperCase()), isTrue);
    expect(sameM6id(id, 'ee${'00' * 31}'), isFalse);
    expect(otherOrder('ab'), 'ab', reason: 'a short id stays as it is');
  });

  test('the status bar names only the bundle of the chain', () {
    String? banner(pb.GetWithdrawalsResponse? own, {String? current, int? blockCount}) =>
        bundleBanner(own: own, current: current, blockCount: blockCount);

    expect(banner(null, current: 'ab' * 32), isNull, reason: 'nothing before the node answers');
    expect(banner(pb.GetWithdrawalsResponse()), 'Bundle: None yet. Waiting for withdrawals.');
    expect(banner(pb.GetWithdrawalsResponse(), current: 'ab' * 32), 'Bundle: ${'ab' * 32}');
    expect(banner(pb.GetWithdrawalsResponse(bundle: pb.WithdrawalBundle(present: true))), 'Bundle: Pending');
    expect(
      banner(pb.GetWithdrawalsResponse(lastFailedHeight: 20), blockCount: 21),
      'Bundle: None right now. Next in: 3 blocks.',
    );
    expect(
      banner(pb.GetWithdrawalsResponse(lastFailedHeight: 20), blockCount: 24),
      'Bundle: None right now. Waiting for withdrawals.',
    );
    expect(attackBanner(const []), isNull);
    expect(attackBanner(['ab' * 32]), "ATTACK: bundle ${'ab' * 8}… is not this chain's");
    expect(attackBanner(['ab' * 32, 'cd' * 32]), "ATTACK: 2 bundles are not this chain's");
    expect(abandonedBanner(const []), isNull);
    expect(abandonedBanner(['ab' * 32]), "DROPPED: bundle ${'ab' * 8}… is no longer this chain's");
    expect(abandonedBanner(['ab' * 32, 'cd' * 32]), "DROPPED: 2 bundles are no longer this chain's");
    expect(
      bundleBanner(own: pb.GetWithdrawalsResponse(), current: null, blockCount: 1, unjudged: true),
      'Bundle: Unknown',
    );
  });

  test('nodeLacksMethod reads the JSON-RPC code of a missing method', () {
    expect(nodeLacksMethod(Exception('rpc error -32601: Method not found')), isTrue);
    expect(nodeLacksMethod(Exception('connection refused')), isFalse);
  });

  group('the node judges each bundle the mainchain votes on', () {
    final real = 'aa' * 32;
    final attack = 'bb' * 32;
    late _Chain chain;
    late Map<String, Object?> answers;
    late List<String> asked;
    pb.GetWithdrawalsResponse own = pb.GetWithdrawalsResponse();

    WithdrawalHistoryProvider provider({bool node = true}) => WithdrawalHistoryProvider(
      validator: () => ValidatorServiceClient(chain),
      slot: () => _slot,
      node: node
          ? BundleNode(
              own: () async => own,
              lookup: (m6id) async {
                asked.add(m6id);
                return answers[m6id];
              },
            )
          : BundleNode.none,
    );

    setUp(() {
      chain = _Chain(
        tip: 110,
        events: {
          104: [_submitted(real)],
          105: [_submitted(attack)],
        },
      )..votes = {real: 30, attack: 900};
      own = pb.GetWithdrawalsResponse();
      asked = [];
      answers = {
        otherOrder(real): {
          'info': {
            'Known': {'spend_utxos': []},
          },
          'status': 'Submitted',
        },
        otherOrder(attack): {'info': 'Unknown', 'status': 'Submitted'},
      };
    });

    test('a submitted bundle of the chain is its bundle, and the other one an attack', () async {
      final history = provider();
      await history.fetch();

      expect(asked, unorderedEquals([otherOrder(real), otherOrder(attack)]), reason: 'the node reads txid order');
      expect(history.current, otherOrder(real));
      expect(history.attacks, [otherOrder(attack)]);
      expect(history.isAttack(attack), isTrue, reason: 'either byte order');
      expect(history.isAttack(real), isFalse);
      expect(history.votesOf(otherOrder(attack)), 900);
    });

    test('a node behind the submit calls no bundle an attack, until it has a record', () async {
      final synced = answers;
      answers = {};
      final history = provider();
      await history.fetch();

      expect(history.current, isNull);
      expect(history.attacks, isEmpty);
      expect(history.abandoned, isEmpty);
      expect(history.unjudged, isFalse, reason: 'the node answered');
      expect(bundleBanner(own: history.own, current: history.current, blockCount: 0), contains('None yet'));

      answers = synced;
      await history.fetch();
      expect(history.current, otherOrder(real));
      expect(history.attacks, [otherOrder(attack)]);

      answers = {};
      await history.fetch();
      expect(history.attacks, isEmpty, reason: 'a reorg can remove the record');
    });

    test('a bundle the chain dropped before its submit is abandoned, not an attack', () async {
      (answers[otherOrder(real)]! as Map<String, dynamic>)['status'] = 'SubmittedUnexpected';
      final history = provider();
      await history.fetch();

      expect(history.abandoned, [otherOrder(real)]);
      expect(history.isAbandoned(real), isTrue, reason: 'either byte order');
      expect(history.attacks, [otherOrder(attack)]);
      expect(history.current, isNull);
    });

    test('a node with no bundle lookup says why it gives no verdict', () async {
      final history = WithdrawalHistoryProvider(
        validator: () => ValidatorServiceClient(chain),
        slot: () => _slot,
        node: BundleNode(
          own: () async => own,
          lookup: (m6id) async => throw StateError('rpc error -32601: Method not found'),
        ),
      );
      await history.fetch();

      expect(history.unjudged, isTrue);
      expect(history.nodeError, contains('-32601'));
      expect(history.attacks, isEmpty);
    });

    test('a failed read of the own bundle shows its reason, and a good one clears it', () async {
      var down = true;
      final history = WithdrawalHistoryProvider(
        validator: () => ValidatorServiceClient(chain),
        slot: () => _slot,
        node: BundleNode(
          own: () async => down ? throw StateError('node down') : own,
          lookup: (m6id) async => answers[m6id],
        ),
      );
      var told = 0;
      history.addListener(() => told++);
      addTearDown(history.dispose);
      await pumpEventQueue();
      expect(history.nodeError, contains('node down'));
      expect(told, 1);

      down = false;
      await history.fetch();
      expect(history.nodeError, isNull);
      expect(told, 2);
    });

    test('the bundle the node builds is the current one before the mainchain sees it', () async {
      own = pb.GetWithdrawalsResponse(bundle: pb.WithdrawalBundle(present: true, m6id: 'cc' * 32));
      final history = provider();
      await history.fetch();

      expect(history.current, 'cc' * 32);
    });

    test('with no node there is no bundle and no verdict', () async {
      final history = provider(node: false);
      await history.fetch();

      expect(history.own, isNull);
      expect(history.current, isNull);
      expect(history.attacks, isEmpty);
    });

    test('an attack the mainchain stops voting on leaves the alert', () async {
      final other = 'cc' * 32;
      answers[otherOrder(other)] = {'info': 'Unknown', 'status': 'Submitted'};
      chain.votes = {attack: 900, other: 1000};
      final history = provider();
      await history.fetch();
      expect(history.attacks, [otherOrder(other), otherOrder(attack)], reason: 'most votes first');

      chain.tip = 111;
      chain.votes = {attack: 901};
      await history.fetch();
      expect(history.attacks, [otherOrder(attack)]);
    });

    test('a node that stops answering keeps its last verdict', () async {
      var down = false;
      final history = WithdrawalHistoryProvider(
        validator: () => ValidatorServiceClient(chain),
        slot: () => _slot,
        node: BundleNode(
          own: () async => own,
          lookup: (m6id) async => down ? throw StateError('node down') : answers[m6id],
        ),
      );
      await history.fetch();
      down = true;
      chain.tip = 111;
      await history.fetch();
      expect(history.current, otherOrder(real));
      expect(history.attacks, [otherOrder(attack)]);
    });
  });

  test('ownBundleHistory reads the bundles the node built, with their withdrawals', () {
    Map<String, dynamic> withdrawal(int value) => {
      'address': 'a',
      'content': {
        'Withdrawal': {'value_sats': value, 'main_fee_sats': 1, 'main_address': 'bc1q'},
      },
    };
    final history = ownBundleHistory([
      {
        'm6id': 'ab' * 32,
        'bundle': {
          'spend_utxos': [
            [
              {'Regular': {}},
              withdrawal(30000),
            ],
            [
              {'Regular': {}},
              withdrawal(20000),
            ],
          ],
          'tx': '00',
        },
        'height_created': 12,
        'status': 'Pending',
        'status_height': 12,
      },
    ]);
    expect(history.single.m6id, 'ab' * 32);
    expect(history.single.heightCreated, 12);
    expect(history.single.count, 2);
    expect(history.single.totalSats, 50000);
    expect(ownBundleStatusLabel(history.single.status), 'Created');
    expect(ownBundleStatusLabel('Confirmed'), 'Spent');
    expect(ownBundleStatusLabel('Failed'), 'Failed');
    expect(() => ownBundleHistory({'not': 'a list'}), throwsFormatException);
  });
}
