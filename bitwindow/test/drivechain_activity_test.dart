import 'dart:async';

import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/widgets/chain_rail.dart';
import 'package:bitwindow/widgets/drivechain_activity.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'mocks/api_mock.dart';
import 'test_utils.dart';

DrivechainEvent _event(
  DrivechainEventKind kind, {
  int slot = 9,
  int height = 974512,
  int amount = 0,
  int? bmmFee,
}) => DrivechainEvent(
  kind: kind,
  slot: slot,
  sidechainName: slot == 9 ? 'Thunder' : 'BitNames',
  blockHeight: height,
  blockHash: 'hash$height',
  blockTime: Int64(1_765_460_000),
  amountSatoshi: Int64(amount),
  m6id: kind.name.contains('WITHDRAWAL') ? '2f9c0000000000000000000000000000a41e' : '',
  acks: 1412,
  ackThreshold: 13150,
  payoutCount: 6,
  bmmCommitment: kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK ? '4c1e00000000009a07' : '',
  title: 'Photon',
  bmmFeeSats: bmmFee == null ? null : Int64(bmmFee),
);

final _events = [
  _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT, amount: 50_000_000),
  _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK, height: 974510, bmmFee: 2012),
  _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE, slot: 2, height: 974509),
  _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID, height: 974507, amount: 210_000_000),
  _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL, slot: 14, height: 974500),
];

void main() {
  setUp(registerTestDependencies);
  tearDown(GetIt.I.reset);

  Future<void> pumpCard(WidgetTester tester) async {
    await loadBundledFonts();
    await tester.pumpSailPage(
      SizedBox(width: 1300, child: DrivechainActivityView(events: _events)),
      style: SailThemeStyle.bitwindowV2,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the Overview lists every kind of event, each with a chain icon', (tester) async {
    await pumpCard(tester);

    for (final tab in DrivechainActivityTab.values) {
      expect(find.text(tab.label), findsOneWidget);
    }
    for (final title in ['Deposit', 'BMM block', 'Withdrawal vote', 'Withdrawal paid', 'Sidechain proposal']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.byKey(const Key('drivechain_event_icon')), findsNWidgets(_events.length));

    final tableLeft = tester.getTopLeft(find.byType(DrivechainEventTable)).dx;
    final iconLeft = tester.getTopLeft(find.byKey(const Key('drivechain_event_icon')).first).dx;
    expect(iconLeft - tableLeft, lessThanOrEqualTo(SailStyleValues.padding12));
  });

  testWidgets('the tabs sit at the right of the title, on the same line', (tester) async {
    await pumpCard(tester);

    final title = tester.getRect(find.text('Drivechain Activity'));
    final firstTab = tester.getRect(find.text(DrivechainActivityTab.values.first.label));
    expect(firstTab.left, greaterThan(title.right));
    expect((firstTab.center.dy - title.center.dy).abs(), lessThan(4));
  });

  testWidgets('in a fixed height, a read error fits below the table', (tester) async {
    await loadBundledFonts();
    await tester.pumpSailPage(
      SizedBox(
        width: 700,
        height: 440,
        child: DrivechainActivityView(events: _events, error: 'Could not read the drivechain events'),
      ),
      style: SailThemeStyle.bitwindowV2,
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final card = tester.getRect(find.byKey(const Key('drivechain_activity')));
    final error = tester.getRect(find.text('Could not read the drivechain events'));
    expect(error.bottom, lessThanOrEqualTo(card.bottom));
  });

  testWidgets('a tab shows only its kind of event', (tester) async {
    await pumpCard(tester);

    await tester.tap(find.text('Withdrawals'));
    await tester.pumpAndSettle();

    expect(find.text('Withdrawal vote'), findsOneWidget);
    expect(find.text('Withdrawal paid'), findsOneWidget);
    expect(find.text('Deposit'), findsNothing);
    expect(find.text('BMM block'), findsNothing);
    expect(find.byKey(const Key('drivechain_event_icon')), findsNWidgets(2));
  });

  testWidgets('a click on a row opens the event in the side panel', (tester) async {
    await pumpCard(tester);

    await tester.tap(find.text('Withdrawal paid'));
    await tester.pumpAndSettle();

    final panel = find.byKey(const Key('drivechain_event_panel'));
    expect(panel, findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('Paid · block 974507')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('Payouts')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('Thunder · slot 9')), findsOneWidget);
  });

  testWidgets('a failed bundle with no known acks shows no ack count', (tester) async {
    await loadBundledFonts();
    final failed = _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_FAILED, height: 974505)
      ..acks = 0
      ..ackThreshold = 0;
    await tester.pumpSailPage(
      SizedBox(width: 1300, child: DrivechainActivityView(events: [failed])),
      style: SailThemeStyle.bitwindowV2,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Withdrawals'));
    await tester.pumpAndSettle();
    expect(find.textContaining('acks'), findsNothing);

    await tester.tap(find.text('Withdrawal failed'));
    await tester.pumpAndSettle();
    final panel = find.byKey(const Key('drivechain_event_panel'));
    expect(find.descendant(of: panel, matching: find.text('Failed · block 974505')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('Acks')), findsNothing);
  });

  test('each event goes to one tab', () {
    expect(drivechainEventsOf(_events, DrivechainActivityTab.overview), _events);
    expect(
      drivechainEventsOf(_events, DrivechainActivityTab.deposits).single.kind,
      DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT,
    );
    expect(drivechainEventsOf(_events, DrivechainActivityTab.withdrawals), hasLength(2));
    expect(drivechainEventsOf(_events, DrivechainActivityTab.bmm), hasLength(1));
    expect(drivechainEventsOf(_events, DrivechainActivityTab.proposals), hasLength(1));
  });

  test('the icon of an event is the icon of its chain in the rail', () {
    expect(drivechainEventIcon(_events[0]), SailSVGAsset.zap);
    expect(drivechainEventIcon(_events[2]), SailSVGAsset.atSign);
    expect(
      drivechainEventIcon(_event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT, slot: 77)),
      SailSVGAsset.layers,
    );
  });

  testWidgets('an event icon sits on a tile tinted in the chain colour', (tester) async {
    await pumpCard(tester);

    final tile = tester.widget<Container>(
      find.descendant(of: find.byKey(const Key('drivechain_event_icon')).first, matching: find.byType(Container)),
    );
    final thunder = chainColor(BinaryType.BINARY_TYPE_THUNDER)!;
    expect((tile.decoration! as BoxDecoration).color, thunder.withValues(alpha: 0.12));
  });

  test('the detail line gives the acks of a vote and the payouts of a paid bundle', () {
    final formatter = GetIt.I.get<FormatterProvider>();
    expect(drivechainEventDetail(_events[2], formatter), 'Bundle 2f9c…a41e · 1 412 / 13 150 acks');
    expect(drivechainEventDetail(_events[3], formatter), endsWith('· 6 payouts'));
  });

  test('a two-line row puts the main figure of each event first', () {
    final formatter = GetIt.I<FormatterProvider>();
    (String, String?) lines(DrivechainEvent e) => drivechainEventLines(e, formatter);

    final deposit = _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT, amount: 50_000_000)
      ..address = 'vGWxcVMyfJ3uL9yEgbMLeEkifZh';
    expect(lines(deposit), (drivechainAmount(deposit, formatter), walletShortId('vGWxcVMyfJ3uL9yEgbMLeEkifZh')));

    final vote = _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE)..blocksLeft = 1;
    expect(lines(vote), ('1 412 / 13 150 acks', '1 block left · Bundle ${walletShortId(vote.m6id)}'));

    final paid = _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID, amount: 210_000_000);
    expect(lines(paid), (drivechainAmount(paid, formatter), '6 payouts · Bundle ${walletShortId(paid.m6id)}'));
    final paidNoAmount = _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID);
    expect(lines(paidNoAmount), ('Bundle ${walletShortId(paid.m6id)}', '6 payouts'));

    final bmm = _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK, bmmFee: 2012);
    expect(lines(bmm), (drivechainBmmFee(bmm, formatter), 'fee · h* ${walletShortId(bmm.bmmCommitment)}'));
    expect(lines(_event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK)), (
      'h* ${walletShortId(bmm.bmmCommitment)}',
      null,
    ));

    final proposal = _event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL, slot: 14)..age = 3;
    expect(lines(proposal), ('Photon · slot 14', '1 412 / 13 150 acks · 3 blocks old'));
    expect(lines(_event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED, slot: 14)), (
      'Photon · slot 14',
      null,
    ));
  });

  test('a deposit and a paid bundle show the amount with no sign', () {
    final formatter = GetIt.I.get<FormatterProvider>();
    final deposit = formatter.formatSats(50_000_000);
    expect(drivechainEventDetail(_events[0], formatter), deposit);
    expect(drivechainEventDetail(_events[3], formatter), startsWith(formatter.formatSats(210_000_000)));
  });

  test('the detail line of a BMM block gives its fee only when the fee is known', () {
    final formatter = GetIt.I.get<FormatterProvider>();
    expect(drivechainEventDetail(_events[1], formatter), 'h* 4c1e…9a07 · fee ${formatter.formatSats(2012)}');
    expect(
      drivechainEventDetail(_event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK), formatter),
      'h* 4c1e…9a07',
    );
    expect(
      drivechainBmmFee(_event(DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK, bmmFee: 0), formatter),
      isNotNull,
    );
  });

  testWidgets('the BMM tab and the side panel show the fee of a BMM block', (tester) async {
    await pumpCard(tester);
    final fee = GetIt.I.get<FormatterProvider>().formatSats(2012);

    await tester.tap(find.text('BMM'));
    await tester.pumpAndSettle();
    expect(find.text('Fee'), findsOneWidget);
    expect(find.text(fee), findsOneWidget);

    await tester.tap(find.text(fee));
    await tester.pumpAndSettle();
    final panel = find.byKey(const Key('drivechain_event_panel'));
    expect(find.descendant(of: panel, matching: find.text('Fee')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text(fee)), findsOneWidget);
  });

  test('a failed fee read keeps the events and shows the cause', () async {
    final drivechain = GetIt.I.get<BitwindowRPC>().drivechain as MockDrivechainAPI;
    drivechain.activity = ListDrivechainActivityResponse(events: _events, bmmFeeError: 'index down');
    final model = DrivechainActivityViewModel();
    addTearDown(model.dispose);

    await model.fetch();

    expect(model.events, hasLength(_events.length));
    expect(model.readError, 'Could not read the BMM fees: index down');
  });

  test('a new mainchain block reads the events at once', () async {
    final drivechain = GetIt.I.get<BitwindowRPC>().drivechain as MockDrivechainAPI;
    final model = DrivechainActivityViewModel();
    addTearDown(model.dispose);
    await pumpEventQueue();
    expect(model.events, isEmpty);

    drivechain.activity = ListDrivechainActivityResponse(events: _events);
    GetIt.I.get<SyncProvider>().maybeFireNewBlock(974512, hash: 'hash974512');
    await pumpEventQueue();

    expect(model.events, hasLength(_events.length));
  });

  test('an older read that ends last does not replace the events of a newer read', () async {
    final drivechain = GetIt.I.get<BitwindowRPC>().drivechain as MockDrivechainAPI;
    var serverEvents = <DrivechainEvent>[];
    final open = <(Completer<ListDrivechainActivityResponse>, List<DrivechainEvent>)>[];
    drivechain.readActivity = () {
      final read = Completer<ListDrivechainActivityResponse>();
      open.add((read, serverEvents));
      return read.future;
    };
    final model = DrivechainActivityViewModel();
    addTearDown(model.dispose);

    serverEvents = _events;
    unawaited(model.fetch());
    while (open.isNotEmpty) {
      final (read, events) = open.removeLast();
      read.complete(ListDrivechainActivityResponse(events: events));
      await pumpEventQueue();
    }

    expect(model.events, hasLength(_events.length));
  });
}
