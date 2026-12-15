import 'package:bitwindow/widgets/chain_activity.dart';
import 'package:bitwindow/widgets/drivechain_activity.dart';
import 'package:bitwindow/widgets/soft_forks_widget.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'test_utils.dart';

/// The width of a modern Overview card at 1024x700, and at 1280x800.
const _narrowCard = 464.0;
const _wideCard = 592.0;

const _cardPadding = 2 * SailStyleValues.padding16;

final _entries = chainActivity(
  [
    Block(
      height: 102,
      hash: '13777845751f7ddb34167beb5fcc8f65fb4a9329f584dc51b1b3d8073707f5ce',
      blockTime: Timestamp(seconds: Int64(1797254880)),
      txCount: 4,
    ),
  ],
  [
    RecentTransaction(
      txid: '86881b72c5b0c2a1b8a7f3b0d0e3c1e4f8a2b6c4d9e7f1a3b5c7d9e1f8cff735b',
      time: Timestamp(seconds: Int64(1797254880)),
      feeSats: Int64(19740),
      virtualSize: 141,
      confirmedInBlock: 102,
    ),
  ],
);

final _drivechainEvents = [
  for (final (kind, amount) in [
    (DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_ACTIVATED, 0),
    (DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT, 1_234_567_890),
    (DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK, 0),
    (DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_VOTE, 0),
    (DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID, 1_234_567_890),
    (DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PROPOSED, 0),
    (DrivechainEventKind.DRIVECHAIN_EVENT_KIND_SIDECHAIN_PROPOSAL, 0),
  ])
    DrivechainEvent(
      kind: kind,
      slot: 9,
      sidechainName: 'Thunder',
      title: 'Thunder',
      blockHeight: 974_512,
      blockTime: Int64(1797254880),
      amountSatoshi: Int64(amount),
      address: kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT ? '2jGjkPVdqwu5LxrTL8SopcWB5iRa' : '',
      m6id: kind.name.contains('WITHDRAWAL') ? '5947c9cfe6a37e57a9e3d19d6b339441d43d67e0c8d6dabb3d2c95482ec5dba5' : '',
      acks: 13_149,
      ackThreshold: 13_150,
      blocksLeft: 26_299,
      payoutCount: 1_000,
      bmmCommitment: kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK ? '2c8839be91b1fc45' : '',
      bmmFeeSats: kind == DrivechainEventKind.DRIVECHAIN_EVENT_KIND_BMM_BLOCK ? Int64(1_234_567) : null,
    ),
];

/// The texts in [of] that the layout cuts or puts outside of [of].
List<String> _cutTexts(WidgetTester tester, Finder of) {
  final bounds = tester.getRect(of);
  return [
    for (final element in find.descendant(of: of, matching: find.byType(RichText)).evaluate())
      if (element.renderObject case final RenderParagraph p)
        if (p.didExceedMaxLines ||
            (TextPainter(text: p.text, textDirection: TextDirection.ltr, textScaler: p.textScaler)..layout()).width >
                p.size.width + 0.5 ||
            (p.localToGlobal(Offset.zero) & p.size).right > bounds.right + 0.5)
          p.text.toPlainText(),
  ];
}

void main() {
  setUp(registerTestDependencies);
  tearDown(GetIt.I.reset);

  Future<void> pump(
    WidgetTester tester,
    double width,
    Widget child, {
    double height = 440,
    SailThemeStyle style = SailThemeStyle.bitwindowV2,
  }) async {
    await loadBundledFonts();
    await tester.pumpSailPage(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
      style: style,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a narrow Latest Chain Activity table drops the Time column and shows each hash and fee in full', (
    tester,
  ) async {
    await pump(tester, _narrowCard - _cardPadding, ChainActivityTable(entries: _entries));

    expect(find.text('Time'), findsNothing);
    expect(find.text('13777845...3707f5ce'), findsOneWidget);
    expect(find.text('140 sat/vB'), findsOneWidget);
    expect(_cutTexts(tester, find.byType(ChainActivityTable)), isEmpty);
  });

  testWidgets('a wide Latest Chain Activity table keeps the Time column with nothing cut', (tester) async {
    await pump(tester, _wideCard - _cardPadding, ChainActivityTable(entries: _entries));

    expect(find.text('Time'), findsOneWidget);
    expect(_cutTexts(tester, find.byType(ChainActivityTable)), isEmpty);
  });

  for (final width in [_narrowCard, _wideCard]) {
    testWidgets('a $width px Drivechain Activity card shows every tab inside the card, under the title', (
      tester,
    ) async {
      await pump(tester, width, const DrivechainActivityView(events: []));

      final card = tester.getRect(find.byKey(const Key('drivechain_activity')));
      final title = tester.getRect(find.text('Drivechain Activity'));
      for (final tab in DrivechainActivityTab.values) {
        final label = tester.getRect(find.text(tab.label));
        expect(label.right, lessThanOrEqualTo(card.right), reason: '${tab.label} shows');
        expect(label.top, greaterThan(title.bottom), reason: '${tab.label} is under the title');
      }
    });
  }

  testWidgets('a Drivechain Activity card at the inline width shows every tab on the title line', (tester) async {
    await pump(
      tester,
      DrivechainActivityView.inlineTabsMinWidth + _cardPadding,
      const DrivechainActivityView(events: []),
    );

    final card = tester.getRect(find.byKey(const Key('drivechain_activity')));
    final title = tester.getRect(find.text('Drivechain Activity'));
    for (final tab in DrivechainActivityTab.values) {
      final label = tester.getRect(find.text(tab.label));
      expect(label.right, lessThanOrEqualTo(card.right), reason: '${tab.label} shows');
      expect((label.center.dy - title.center.dy).abs(), lessThan(4), reason: '${tab.label} is on the title line');
    }
  });

  for (final width in [_narrowCard, _wideCard, 940.0]) {
    testWidgets(
      'a $width px Drivechain Activity card shows the event, main figure and block of each row in every tab',
      (
        tester,
      ) async {
        await pump(tester, width, DrivechainActivityView(events: _drivechainEvents));
        final formatter = GetIt.I<FormatterProvider>();

        for (final tab in DrivechainActivityTab.values) {
          await tester.tap(find.text(tab.label));
          await tester.pumpAndSettle();

          final table = find.byType(DrivechainEventTable);
          expect(
            find.descendant(of: table, matching: find.text('Detail')),
            findsOneWidget,
            reason: tab.label,
          );
          final secondLines = {for (final e in _drivechainEvents) drivechainEventLines(e, formatter).$2};
          expect(
            _cutTexts(tester, table).where((t) => !secondLines.contains(t)),
            isEmpty,
            reason: '${tab.label}: only a second line may end in an ellipsis',
          );
          for (final e in drivechainEventsOf(_drivechainEvents, tab)) {
            expect(
              find.descendant(of: table, matching: find.text(drivechainEventLines(e, formatter).$1)),
              findsWidgets,
              reason: '${tab.label}: ${e.kind.name}',
            );
          }
          expect(
            find.descendant(of: table, matching: find.text('974 512')),
            findsNWidgets(drivechainEventsOf(_drivechainEvents, tab).length),
            reason: '${tab.label}: block of each row',
          );
        }
      },
    );
  }

  testWidgets('a narrow Drivechain Activity card in the Classic look keeps the one-line tab tables', (tester) async {
    await pump(tester, 1000, DrivechainActivityView(events: _drivechainEvents), style: SailThemeStyle.classic);

    await tester.tap(find.text('Withdrawals'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final table = find.byType(DrivechainEventTable);
    for (final column in ['Time', 'Event', 'Amount', 'Payouts', 'Blocks left', 'Block']) {
      expect(
        find.descendant(of: table, matching: find.text(column)),
        findsOneWidget,
        reason: column,
      );
    }
    expect(find.descendant(of: table, matching: find.text('Detail')), findsNothing);
  });

  testWidgets('a Drivechain Activity table at the wide width keeps the columns of each tab with nothing cut', (
    tester,
  ) async {
    await pump(
      tester,
      DrivechainEventTable.wideMinWidth + _cardPadding,
      DrivechainActivityView(events: _drivechainEvents),
    );

    await tester.tap(find.text('Withdrawals'));
    await tester.pumpAndSettle();

    final table = find.byType(DrivechainEventTable);
    for (final column in ['Time', 'Bundle', 'Acks', 'Amount', 'Payouts', 'Blocks left', 'Block']) {
      expect(
        find.descendant(of: table, matching: find.text(column)),
        findsOneWidget,
        reason: column,
      );
    }
    expect(_cutTexts(tester, table), isEmpty);
  });

  testWidgets('the Soft forks card on a phone shows each enforcer name in full', (tester) async {
    GetIt.I.registerSingleton<NodeModeProvider>(NodeModeProvider()..mode = wmpb.NodeMode.NODE_MODE_FULL);
    await pump(tester, 406, const SoftForksWidget(), height: 300);

    expect(find.text('bip300301_enforcer'), findsOneWidget);
    expect(_cutTexts(tester, find.byType(SoftForksWidget)), isEmpty);
  });

  testWidgets('a Drivechain Activity card keeps the selected tab when a resize moves the tabs', (
    tester,
  ) async {
    final width = ValueNotifier(DrivechainActivityView.inlineTabsMinWidth + _cardPadding);
    final events = [
      DrivechainEvent(kind: DrivechainEventKind.DRIVECHAIN_EVENT_KIND_DEPOSIT, slot: 9, blockHeight: 2),
      DrivechainEvent(kind: DrivechainEventKind.DRIVECHAIN_EVENT_KIND_WITHDRAWAL_PAID, slot: 9, blockHeight: 1),
    ];
    final card = DrivechainActivityView(events: events);
    await pump(
      tester,
      double.infinity,
      ValueListenableBuilder<double>(
        valueListenable: width,
        builder: (context, w, _) => Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: w, height: 440, child: card),
        ),
      ),
      height: double.infinity,
    );

    await tester.tap(find.text('Withdrawals'));
    await tester.pumpAndSettle();
    expect(find.text('Deposit'), findsNothing);

    width.value = _narrowCard;
    await tester.pumpAndSettle();
    expect(find.text('Withdrawal paid'), findsOneWidget);
    expect(find.text('Deposit'), findsNothing, reason: 'Withdrawals stays selected');
  });
}
