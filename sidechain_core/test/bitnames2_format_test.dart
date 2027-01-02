import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sidechain_core/rpcs/bitnames_rpc.dart';
import 'package:sidechain_core/rpcs/thunder_utxo.dart';
import 'package:sidechain_core/settings/client_settings.dart';
import 'package:sidechain_core/settings/secure_store.dart';

class _Store implements KeyValueStore {
  @override
  Future<String?> getString(String key) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A name as the BitNames II node lists it.
Map<String, dynamic> _name(int number, {Object? owner, Map<String, dynamic>? payload, List<String>? states}) => {
  'plain_name': 'name$number',
  'states': states ?? ['Unlocked', 'New'],
  'row': {
    'id': '$number',
    'name_hash': number.toRadixString(16).padLeft(64, '0'),
    'owner': owner ?? {'Key': 'bn-cpk1owner'},
  },
  'encryption_key': owner == null ? 'bn-cpk1owner' : null,
  'payload': payload,
};

/// Answers like the node, from [names].
class _Node extends Bitnames2Live {
  final List<Map<String, dynamic>> names;
  final calls = <(String, dynamic)>[];
  Object? registered = {'status': 'sent', 'txid': 'f00d'};

  _Node(this.names);

  @override
  Future<dynamic> callRAW(String method, [dynamic params]) async {
    calls.add((method, params));
    switch (method) {
      case 'bitnames':
        final page = (params as List).single as Map<String, dynamic>;
        final start = page['start'] == null ? 0 : names.indexWhere((n) => (n['row'] as Map)['id'] == page['start']);
        return names.skip(start).take(page['limit'] as int).toList();
      case 'my_bitnames':
        return [
          {'role': 'Owner', ...names[0]},
          {'role': 'Member', ...names[1]},
        ];
      case 'register_bitname':
        return registered;
      case 'get_paymail':
        return [
          {
            'outpoint': {
              'Regular': {'txid': 'ab', 'vout': 1},
            },
            'to': {'id': '1739-0129', 'name': 'name1'},
            'value_sats': 700,
            'height': 16,
            'message': null,
            'memo': '00',
          },
        ];
    }
    throw UnimplementedError(method);
  }
}

void main() {
  setUp(() {
    final log = Logger();
    GetIt.I.registerSingleton<Logger>(log);
    GetIt.I.registerSingleton<ClientSettings>(ClientSettings(store: _Store(), log: log));
    GetIt.I.registerSingleton<BitwindowClientSettings>(BitwindowClientSettings(store: _Store(), log: log));
  });
  tearDown(GetIt.I.reset);

  test('the list reads every page, and each name once', () async {
    for (final count in [0, 999, 1000, 1001, 2178]) {
      final entries = await _Node([for (var i = 0; i < count; i++) _name(i)]).listBitNames();
      expect(entries.map((e) => e.details.seqId), [for (var i = 0; i < count; i++) '$i']);
    }
  });

  test('a name reads its keys, fee, texts and states', () async {
    final entries = await _Node([
      _name(1, payload: {'paymail_fee_sats': 700, 'greeting': 'Hi', 'contacts': 'c@example.com', 'ipv4': '1.2.3.4:5'}),
      _name(
        2,
        states: ['PreRegistered', 'New'],
        owner: {
          'Group': {
            'kind': '2-of-3',
            'members': ['3', '4', '5'],
          },
        },
      ),
      _name(3),
    ]).listBitNames();
    final [one, two, three] = [for (final e in entries) e.details];

    expect(entries.first.plaintextName, 'name1');
    expect((one.xpubkey, one.signingKey, one.paymailFeeSats), ('bn-cpk1owner', 'bn-cpk1owner', 700));
    expect((one.greeting, one.contacts, one.socketAddrV4), ('Hi', 'c@example.com', '1.2.3.4:5'));
    expect((one.payTo, one.preRegistered), ('1', false));
    expect((two.xpubkey, two.signingKey, two.paymailFeeSats), (null, null, null));
    expect((two.heldBy, two.preRegistered), ('2-of-3: 3, 4, 5', true));
    expect(three.paymailFeeSats, 1, reason: 'a message pays at least 1 sat');
  });

  test('only the names whose owner key is in the wallet are owned', () async {
    expect(await _Node([_name(1), _name(2)]).ownedNames(), {'1'.padLeft(64, '0')});
  });

  test('a registration sends the fields that are set, and reads the txid', () async {
    final node = _Node([]);
    expect(await node.registerBitName('carol', BitNameData(greeting: 'Hi', paymailFeeSats: 700)), 'f00d');
    final (method, params) = node.calls.single;
    expect(method, 'register_bitname');
    expect(params, [
      'carol',
      {'paymail_fee_sats': 700, 'greeting': 'Hi'},
    ]);

    node.registered = {'status': 'needs_signatures'};
    await expectLater(node.registerBitName('carol', null), throwsStateError);
    await expectLater(node.registerBitName('carol', BitNameData(commitment: 'c' * 64)), throwsFormatException);
  });

  test('a name loses its case and one known ending', () {
    final node = _Node([]);
    expect(
      ['Alice', 'alice.P2P', 'alice.com', 'a.b.p2p', 'p2p'].map(node.canonicalName),
      ['alice', 'alice', 'alice.com', 'a.b.p2p', 'p2p'],
    );
  });

  test('a PayMail that this wallet cannot decrypt has no text', () async {
    final mail = (await _Node([]).listPaymail()).single;
    expect((mail.outpoint, mail.to, mail.sats, mail.height, mail.text), ('ab:1', '1739-0129', 700, 16, null));
  });

  test('coins read their owner, and a reservation that is a bare string', () {
    BitnamesUTXO coin(Object owner, Object content) => BitnamesUTXO.fromJson({
      'outpoint': {
        'Regular': {'txid': 'ab', 'vout': 0},
      },
      'output': {'owner': owner, 'content': content, 'memo': ''},
    });
    final paid = coin({'Address': 'mine'}, {'BitcoinSats': 750});
    expect((paid.address, paid.valueSats), ('mine', 750));
    final named = coin(
      {
        'Name': {'id': '1739-0129', 'version': 'Spending'},
      },
      {'BitcoinSats': 5},
    );
    expect(named.address, '1739-0129');
    final reserved = coin({'Address': 'mine'}, 'BitNameReservation');
    expect((reserved.type, reserved.valueSats), (OutpointType.bitnameReservation, 0));
  });
}
