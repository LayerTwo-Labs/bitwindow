import 'package:bitnames/providers/bitnames_chain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a BitNames II block gives its reservations, registrations, changes and PayMail', () {
    final events = blockEvents(16, null, {
      'body': {
        'transactions': [
          {
            'data': {
              'BitNameReservation': {'commitment': 'c' * 64},
            },
            'outputs': <dynamic>[],
          },
          {
            'data': {
              'BitName': {
                'Register': {
                  'name': {'name_hash': 'a' * 64, 'nonce': 'b' * 64},
                },
              },
            },
            'outputs': <dynamic>[],
          },
          {
            'data': {
              'BitName': {
                'SetFirstFriends': {'id': '1739-0129'},
              },
            },
            'outputs': <dynamic>[],
          },
          {
            'data': null,
            'outputs': [
              {
                'owner': {
                  'Name': {'id': '1739-0129', 'version': 'Spending'},
                },
                'content': {'BitcoinSats': 700},
                'memo': '6869',
              },
            ],
          },
        ],
      },
    });

    expect(events.map((e) => e.kind), [
      BitNameEventKind.reserved,
      BitNameEventKind.registered,
      BitNameEventKind.updated,
      BitNameEventKind.paymail,
    ]);
    expect(events[1].nameHash, 'a' * 64);
    expect((events[2].nameId, events[2].change), ('1739-0129', 'set first friends'));
    expect((events[3].address, events[3].sats, events[3].memo), ('1739-0129', 700, '6869'));
  });
}
