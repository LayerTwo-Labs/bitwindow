import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/channel.dart';
import 'package:truthcoin/pages/tabs/channels_page.dart';

import '../mocks/mock_truthcoin_rpc.dart';
import '../../../sail_ui/test/modern_harness.dart' show FakeWalletReader;
import '../modern_fakes.dart';
import '../modern_harness.dart';
import '../test_utils.dart';

List<Map<String, dynamic>> _split(int mySats, int myNo, int myYes, int theirSats, int theirNo) => [
  {
    'sats': mySats,
    'shares': [myNo, myYes],
  },
  {
    'sats': theirSats,
    'shares': [theirNo, 0],
  },
];

Map<String, dynamic> _state(String id, int number, List<Map<String, dynamic>> balances, {String type = 'Update'}) => {
  'channel_id': id,
  'number': number,
  'type': type,
  'balances': balances,
};

final _balances = _split(62000, 0, 1200, 38000, 1200);

Map<String, dynamic> _channel(
  String id,
  String? market, {
  Map<String, dynamic>? pending,
  Map<String, dynamic> record = const {},
}) => {
  'channel_id': id,
  'party': firstAddress,
  'channel': market == null
      ? null
      : {
          'market_id': market,
          'parties': [firstAddress, 'tb1qotherparty51d2'],
          'window': 144,
          'step_fee_sats': 10,
          'reserve_sats': 1000,
          'opening': _balances,
          'pending': pending,
        },
  'record': {'signed': [], 'held': [], 'signed_close': false, 'posted': false, 'restored': false, ...record},
  'agreed': market == null ? null : _state(id, 29, _balances),
  'window_end': pending == null ? null : 500,
};

void main() {
  late TestTruthcoinRPC rpc;
  String? copied;

  setUpAll(loadSailFonts);
  setUp(() async {
    copied = null;
    rpc = (await registerTruthcoinFakes()).rpc
      ..channelListMineResponse = {
        'channels': [_channel('channelone', 'market_001'), _channel('channeltwo', null)],
        'pending_opens': [],
      }
      ..channelProposeResponse = {
        'update': _state('channelone', 30, _split(61380, 0, 2200, 38620, 1200)),
        'lock_in': _state('channelone', 31, _split(61380, 0, 2200, 38620, 1200)),
      };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      },
    );
  });
  tearDown(() => GetIt.I.reset());

  void only(Map<String, dynamic> channel, {bool pendingOpen = false}) => rpc.channelListMineResponse = {
    'channels': [channel],
    'pending_opens': [if (pendingOpen) channel['channel_id']],
  };

  const page = ChannelsPage();
  Finder key(String name) => find.byKey(ValueKey(name));
  Finder button(String label) => find.widgetWithText(ModernButton, label);
  Finder field(String name) => find.descendant(of: key(name), matching: find.byType(EditableText));
  bool enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(button(label)).onPressed != null;
  Future<void> leaveToast(WidgetTester tester) => tester.pump(const Duration(seconds: 10));

  testWidgets('a channel shows its terms, and a trade goes out as a message', (tester) async {
    await pumpModern(tester, page);
    expect(find.text('Open · 14 trades · with tb1qothe…\u206051d2'), findsOneWidget);
    expect(find.text('Waits for its block'), findsOneWidget);
    expect(find.text('You hold · 1,200 Yes'), findsOneWidget);
    expect(find.text('38,000 sats · 1,200 No'), findsOneWidget);
    await modernShot('channels');

    await tapModern(tester, button('Propose Trade'));
    expect(enabled(tester, 'Propose Trade'), isFalse);
    await tapModern(tester, key('channel_outcome'));
    await tapModern(tester, find.text('Yes').last);
    await typeModern(tester, field('channel_shares'), '1000');
    await typeModern(tester, field('channel_sats'), '1200');
    expect(find.text('This pays more than the shares can ever be worth.'), findsOneWidget);
    await typeModern(tester, field('channel_sats'), '620');
    expect(find.text('62%'), findsOneWidget);
    await modernShot('channels_trade');

    await tapModern(tester, button('Propose Trade'));
    expect(find.text('Buy 1,000 Yes'), findsOneWidget);
    await modernShot('channels_confirm');
    await tapModern(tester, button('Confirm Propose'));
    expect(key('channel_panel'), findsOneWidget);
    expect(find.textContaining('Trade offer ready'), findsOneWidget);
    await modernShot('channels_outbox');
    await tapModern(tester, key('channel_copy'));
    expect(ChannelMessage.decode(copied!)!.kind, ChannelMessageKind.propose);
    await tapModern(tester, key('channel_channeltwo'));
    expect(key('channel_copy'), findsNothing);
    await tapModern(tester, key('channel_channelone'));
    expect(key('channel_copy'), findsOneWidget);
    await tapModern(tester, find.text('Done'));
    expect(key('channels_outbox'), findsNothing);
    await leaveToast(tester);
  });

  testWidgets('a channel panel closes when the wallet changes', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, key('channel_channeltwo'));
    expect(key('channel_panel'), findsOneWidget);
    (GetIt.I.get<WalletReaderProvider>() as FakeWalletReader).select('w2');
    await settleModern(tester);
    expect(key('channel_panel'), findsNothing);
  });

  testWidgets('a close alone asks first, and a close together writes its message', (tester) async {
    rpc.channelListMineResponse['channels'][0]['record']['held'] = [
      {'state': _state('channelone', 29, _balances)},
    ];
    await pumpModern(tester, page);
    await tapModern(tester, key('channel_close_alone'));
    expect(find.text('150 blocks'), findsOneWidget);
    await tapModern(tester, key('modern_panel_back'));
    expect(rpc.lastChannelClose, isNull);
    await tapModern(tester, key('channel_close_alone'));
    await tapModern(tester, button('Confirm Close'));
    expect(rpc.lastChannelClose!['channel_id'], 'channelone');

    await tapModern(tester, key('channel_close_together'));
    expect(find.textContaining('Signed close ready'), findsOneWidget);
    await leaveToast(tester);
  });

  testWidgets('a close alone stops when the channel changes behind its confirm panel', (tester) async {
    rpc.channelListMineResponse['channels'][0]['record']['held'] = [
      {'state': _state('channelone', 29, _balances)},
    ];
    await pumpModern(tester, page);
    await tapModern(tester, key('channel_close_alone'));
    expect(button('Confirm Close'), findsOneWidget);

    final close = ChannelMessage(ChannelMessageKind.close, 'channelone', {
      'state': {'state': _state('channelone', 30, _balances, type: 'Close')},
    });
    await typeModern(tester, field('channels_inbox'), close.encode());
    rpc.channelListMineResponse['channels'][0]['agreed'] = _state('channelone', 30, _balances);
    await tapModern(tester, button('Close and Pay Out'));
    expect(rpc.lastChannelClose, isNotNull);
    rpc.lastChannelClose = null;

    await tapModern(tester, button('Confirm Close'));
    expect(rpc.lastChannelClose, isNull);
    expect(find.text('The channel changed. Check it again.'), findsOneWidget);
    await leaveToast(tester);
  });

  testWidgets('a trade offer stops when the channel changes behind its confirm panel', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, button('Propose Trade'));
    await typeModern(tester, field('channel_shares'), '1000');
    await typeModern(tester, field('channel_sats'), '620');
    await tapModern(tester, button('Propose Trade'));
    expect(button('Confirm Propose'), findsOneWidget);

    final close = ChannelMessage(ChannelMessageKind.close, 'channelone', {
      'state': {'state': _state('channelone', 30, _balances, type: 'Close')},
    });
    await typeModern(tester, field('channels_inbox'), close.encode());
    rpc.channelListMineResponse['channels'][0]['agreed'] = _state('channelone', 30, _balances);
    await tapModern(tester, button('Close and Pay Out'));

    await tapModern(tester, button('Confirm Propose'));
    expect(find.textContaining('Trade offer ready'), findsNothing);
    expect(find.text('The channel changed. Check it again.'), findsOneWidget);
    await leaveToast(tester);
  });

  testWidgets('an open trade panel follows a new state of its channel', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, button('Propose Trade'));
    final close = ChannelMessage(ChannelMessageKind.close, 'channelone', {
      'state': {'state': _state('channelone', 30, _balances, type: 'Close')},
    });
    await typeModern(tester, field('channels_inbox'), close.encode());
    rpc.channelListMineResponse['channels'][0]['agreed'] = _state('channelone', 30, _balances);
    await tapModern(tester, button('Close and Pay Out'));

    await typeModern(tester, field('channel_shares'), '1000');
    await typeModern(tester, field('channel_sats'), '620');
    await tapModern(tester, button('Propose Trade'));
    await tapModern(tester, button('Confirm Propose'));
    expect(find.text('The channel changed. Check it again.'), findsNothing);
    expect(find.textContaining('Trade offer ready'), findsOneWidget);
    await leaveToast(tester);
  });

  testWidgets('a close with no state of the other party shows why it stops', (tester) async {
    await pumpModern(tester, page);
    await tapModern(tester, key('channel_close_alone'));
    expect(find.textContaining('The wallet holds no state the other party signed'), findsOneWidget);
    expect(rpc.lastChannelClose, isNull);
  });

  testWidgets('an old state of the other party warns before the accept', (tester) async {
    only(
      _channel('channelone', 'market_001', pending: {'number': 3, 'balances': _balances, 'poster': 'One'}),
    );
    await pumpModern(tester, page);
    expect(find.text('The Other Party Closed Alone'), findsOneWidget);
    await modernShot('channels_closing');
    await tapModern(tester, button('Accept and Pay Out Now'));
    expect(find.textContaining('They posted an old state. Do not accept it.'), findsOneWidget);
    await modernShot('channels_warning');
  });

  testWidgets('evidence hides the accept, and a restored record offers no trade', (tester) async {
    only(
      _channel(
        'channelone',
        'market_001',
        pending: {'number': 3, 'balances': _balances, 'poster': 'One'},
        record: {'evidence': {}, 'restored': true},
      ),
    );
    await pumpModern(tester, page);
    expect(find.text('The Other Party Broke the Rules'), findsOneWidget);
    expect(find.text('Restored Record'), findsOneWidget);
    expect(button('Accept and Pay Out Now'), findsNothing);
    expect(button('Propose Trade'), findsNothing);
  });

  testWidgets('an opening that waits can be forgotten', (tester) async {
    only(_channel('channeltwo', null), pendingOpen: true);
    await pumpModern(tester, page);
    expect(find.textContaining('so they sign the opening'), findsOneWidget);
    await tapModern(tester, button('Forget This Opening'));
    expect(rpc.lastChannelForgotten, 'channeltwo');
  });

  testWidgets('a pasted message is read, and a damaged one shows its error', (tester) async {
    await pumpModern(tester, page);
    await typeModern(tester, field('channels_inbox'), 'hello');
    expect(find.text('This is no channel message.'), findsOneWidget);

    final close = ChannelMessage(ChannelMessageKind.close, 'channelone', {
      'state': {'state': _state('channelone', 5, _balances, type: 'Close')},
    });
    await typeModern(tester, field('channels_inbox'), close.encode());
    expect(find.text('They Ask to Close the Channel'), findsOneWidget);
    expect(find.text('This close is older than your last trade.'), findsOneWidget);
    await modernShot('channels_review');
    await tapModern(tester, button('Close and Pay Out'));
    expect(rpc.lastChannelClose!['channel_id'], 'channelone');
    await leaveToast(tester);
  });

  testWidgets('an open asks first, and leaves a message when the other party must sign', (tester) async {
    rpc.channelOpenResponse = {'channel_id': 'newchannel', 'transaction': <String, dynamic>{}};
    await pumpModern(tester, page);
    await tapModern(tester, key('channels_open'));
    expect(enabled(tester, 'Open Channel'), isFalse);
    await tapModern(tester, key('open_channel_market'));
    await tapModern(tester, find.text('Will the coin close above 200,000 in 2027?').last);
    await typeModern(tester, field('open_channel_other'), 'tb1qotherparty51d2');
    final sats = find.widgetWithText(ModernField, 'Sats');
    await typeModern(tester, find.descendant(of: sats, matching: find.byType(EditableText)), '50000');
    await tapModern(tester, key('open_channel_they'));
    expect(find.textContaining('so they sign first'), findsOneWidget);
    await modernShot('channels_open');

    await tapModern(tester, button('Open Channel'));
    expect(find.text('50,000 sats'), findsWidgets);
    await tapModern(tester, button('Confirm Open'));
    expect(key('open_channel_panel'), findsNothing);
    expect(find.textContaining('Send this for their signature'), findsOneWidget);
  });

  testWidgets('no channel leads to the open form, and a failed read shows its error', (tester) async {
    rpc.channelListMineResponse = {'channels': [], 'pending_opens': []};
    await pumpModern(tester, page);
    await modernShot('channels_empty');
    await tapModern(tester, find.text('Open Channel'));
    expect(key('open_channel_panel'), findsOneWidget);

    rpc.shouldThrowOnChannel = true;
    await tapModern(tester, key('channels_menu'));
    await tapModern(tester, find.text('Refresh'));
    expect(find.textContaining('Failed to load the channels'), findsOneWidget);
  });

  testWidgets('the menu copies the records', (tester) async {
    rpc.channelExportResponse = [{}];
    await pumpModern(tester, page);
    await tapModern(tester, key('channels_menu'));
    await tapModern(tester, find.text('Back Up Records'));
    expect(find.textContaining('Copied 1 channel records'), findsOneWidget);
    await leaveToast(tester);
  });

  testWidgets('a phone shows the full market question of a channel', (tester) async {
    await pumpModern(tester, page, size: phoneSize, phone: true);
    final title = find.descendant(
      of: key('channel_channelone'),
      matching: find.text('Will the coin close above 200,000 in 2027?'),
    );
    expect(textLinesModern(tester, title).$2, isFalse);
  });

  testWidgets('a phone gives the market question of a channel the full row', (tester) async {
    await pumpModern(tester, page, size: phoneSize, phone: true);
    final title = find.descendant(
      of: key('channel_channelone'),
      matching: find.text('Will the coin close above 200,000 in 2027?'),
    );
    expect(textLinesModern(tester, title).$1, lessThanOrEqualTo(2));
    final subtitle = find.descendant(of: key('channel_channelone'), matching: find.textContaining('14 trades'));
    expect(textLinesModern(tester, subtitle).$2, isFalse);
    final paragraph = tester.renderObject<RenderParagraph>(subtitle);
    final text = paragraph.text.toPlainText();
    final start = text.indexOf('tb1q');
    final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: text.length));
    expect({for (final box in boxes) box.top}, hasLength(1));
  });

  testWidgets('pictures', (tester) async {
    await modernShots(
      tester,
      'channels_page',
      () => page,
      open: () async {
        if (key('channel_panel').evaluate().isEmpty) await tapModern(tester, key('channel_channelone'));
      },
    );
  });
}
