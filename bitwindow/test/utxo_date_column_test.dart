import 'package:bitwindow/pages/wallet/wallet_utxos.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sidechain_core/extensions/formatting.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

import 'test_utils.dart';

import 'package:bitwindow/providers/psbt_draft_provider.dart';

import 'fake_drafts.dart';
import 'fake_address_book.dart';

class _Transactions extends ChangeNotifier implements TransactionProvider {
  @override
  bool coinsRead = true;

  @override
  List<UnspentOutput> utxos = [];

  @override
  String? error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _confirmedAt = DateTime.utc(2026, 9, 11, 4, 10);

UnspentOutput _coin({required String output, required int confirmations, Timestamp? receivedAt}) {
  return UnspentOutput(
    output: output,
    address: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh',
    valueSats: Int64(100000),
    confirmations: confirmations,
    receivedAt: receivedAt,
  );
}

void main() {
  setUp(() async {
    await GetIt.I.reset();
    await registerTestDependencies();
    GetIt.I.registerSingleton<TransactionProvider>(_Transactions());
    GetIt.I.registerSingleton<CoinSelectionProvider>(CoinSelectionProvider());
    GetIt.I.registerSingleton<PsbtDraftProvider>(FakeDrafts());
    GetIt.I.registerSingleton<AddressBookProvider>(FakeAddressBook());
  });

  tearDown(() async {
    await GetIt.I.reset();
  });

  // A dash read as "no date on any coin", so the age of a coin was invisible.
  testWidgets('the date column shows a date for a confirmed coin and Pending for a mempool one', (tester) async {
    final entries = [
      _coin(
        output: 'aa11:0',
        confirmations: 6,
        receivedAt: Timestamp.fromDateTime(_confirmedAt),
      ),
      // A mempool coin can still carry a first-seen time, so the column must
      // read the confirmation count, not the timestamp.
      _coin(
        output: 'bb22:0',
        confirmations: 0,
        receivedAt: Timestamp.fromDateTime(DateTime.utc(2026, 9, 12, 4, 10)),
      ),
    ];

    await tester.pumpSailPage(
      UTXOTable(entries: entries, model: LatestUTXOsViewModel()),
    );
    await tester.pumpAndSettle();

    expect(find.text(formatDay(_confirmedAt.toLocal())), findsOneWidget);
    expect(find.text(formatClock(_confirmedAt.toLocal())), findsOneWidget);
    final dateColumn = tester.getRect(find.text('Date')).left;
    final pendingDates = find
        .text('Pending')
        .evaluate()
        .where((element) => (tester.getRect(find.byWidget(element.widget)).left - dateColumn).abs() < 16);
    expect(pendingDates, hasLength(1));
  });

  testWidgets('a 1050 px window shows the amount last, after the date, and cuts the address in the middle', (
    tester,
  ) async {
    final entries = [
      _coin(
        output: 'aa11:0',
        confirmations: 6,
        receivedAt: Timestamp.fromDateTime(_confirmedAt),
      ),
    ];
    final formattedAmount = walletAmountText(100000);

    await tester.pumpSailPage(
      UTXOTable(entries: entries, model: LatestUTXOsViewModel()),
    );
    await tester.binding.setSurfaceSize(const Size(1050, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();

    final headers = ['Output', 'Status', 'Address', 'Date', 'Amount'];
    final lefts = headers.map((name) => tester.getTopLeft(find.text(name)).dx).toList();
    for (var i = 1; i < lefts.length; i++) {
      expect(lefts[i], greaterThan(lefts[i - 1]), reason: '${headers[i]} comes after ${headers[i - 1]}');
    }

    expect(tester.getRect(find.text('Amount')).right, lessThanOrEqualTo(1050));
    expect(tester.getRect(find.text(formattedAmount)).right, lessThanOrEqualTo(1050));

    expect(find.text('bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh'), findsNothing);
    expect(find.text('bc1qxy2k…fjhx0wlh'), findsOneWidget);
  });
}
