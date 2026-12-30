import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/sidechains/chain_menu_bar.dart';
import 'package:bitwindow/widgets/address_list.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import '../../sail_ui/test/modern_harness.dart';

const _addresses = ['bc1qjyeu20wv7yrwj6q96h5k7ewcc5v474n7yqv023', 'bc1qcq7hfsfal7alfyfhe04jcy3avyt2j8e988zdh0'];

class _Book extends ChangeNotifier implements AddressBookProvider {
  final calls = <String>[];
  final created = <Direction>[];
  String? failure;

  @override
  String? error;

  @override
  List<AddressBookEntry> sendEntries = [
    for (final (i, label) in ['Shop', 'Accountant'].indexed)
      AddressBookEntry(id: Int64(i + 1), label: label, address: _addresses[i], direction: Direction.DIRECTION_SEND),
  ];

  @override
  List<AddressBookEntry> receiveEntries = [];

  Future<void> _do(String call) async {
    calls.add(call);
    if (failure case final failure?) {
      throw Exception(failure);
    }
  }

  @override
  Future<void> createEntry(String label, String address, Direction direction) {
    created.add(direction);
    return _do('create $label $address');
  }

  @override
  Future<void> updateLabel(Int64 id, String newLabel) => _do('update $id $newLabel');

  @override
  Future<void> deleteEntry(Int64 id) => _do('delete $id');

  @override
  Future<String> exportLabels() async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallets extends ChangeNotifier implements WalletReaderProvider {
  @override
  String? activeWalletId = 'w1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Book book;

  setUpAll(loadModernFonts);

  setUp(() async {
    await GetIt.I.reset();
    book = _Book();
    GetIt.I
      ..registerSingleton<AddressBookProvider>(book)
      ..registerSingleton<WalletReaderProvider>(_Wallets());
  });

  tearDown(() => GetIt.I.reset());

  Future<void> pump(WidgetTester tester, [String window = 'desktop']) async {
    final (:size, :phone, :dark) = modernWindows[window]!;
    await pumpModern(
      tester,
      const AddressBookTable(),
      size: size,
      phone: phone,
      dark: dark,
      shell: true,
      onBack: () async {},
    );
    await tester.pumpAndSettle();
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final window in modernWindows.keys) {
    testWidgets('the address book on $window', (tester) async {
      await pump(tester, window);
      await modernShot('address-book-$window');
      expect(tester.takeException(), isNull);
      expect(find.text('Sending Addresses'), findsOneWidget);
      expect(find.byType(SailTable), findsNothing);
      expect(
        tester.getTopLeft(find.text('Accountant')).dy,
        lessThan(tester.getTopLeft(find.text('Shop')).dy),
        reason: 'the labels are in order',
      );
      await tap(tester, find.text('Shop'));
      await modernShot('address-book-entry-$window');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Receive has its own addresses and no add', (tester) async {
    await pump(tester);
    await tap(tester, find.text('Receive'));
    await modernShot('address-book-empty');
    expect(find.text('Receiving Addresses'), findsOneWidget);
    expect(find.text('No addresses yet'), findsOneWidget);
    expect(key('address_book_add'), findsNothing);
  });

  testWidgets('the menu sorts, imports and exports', (tester) async {
    await pump(tester);
    await tap(tester, key('tool_filter'));
    expect(find.text('Import'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    await tap(tester, find.text('Sort by Label ↑'));
    expect(tester.getTopLeft(find.text('Shop')).dy, lessThan(tester.getTopLeft(find.text('Accountant')).dy));
    await tap(tester, key('tool_filter'));
    await tester.tap(find.text('Export'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('No labels to export'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a new address needs both texts, shows its error, then closes', (tester) async {
    await pump(tester);
    await tap(tester, key('address_book_add'));
    expect(find.text('New Sending Address'), findsOneWidget);
    await tester.enterText(find.byType(EditableText).at(0), 'not-an-address');
    await tester.pump();
    expect(tester.widget<ModernButton>(find.byType(ModernButton)).onPressed, isNull);
    await tester.enterText(find.byType(EditableText).at(1), 'Friend');
    await tester.pump();

    book.failure = 'invalid address';
    await tap(tester, find.text('Create'));
    await modernShot('address-book-add-error');
    expect(find.textContaining('Invalid address'), findsOneWidget);

    await tap(tester, key('modern_panel_close'));
    await tap(tester, key('address_book_add'));
    expect(find.textContaining('Invalid address'), findsNothing);

    book.failure = null;
    await tap(tester, find.text('Create'));
    expect(book.calls, ['create Friend not-an-address', 'create Friend not-an-address']);
    expect(find.text('New Sending Address'), findsNothing);
  });

  testWidgets('a new sending address stays one when the user opens the Receive tab', (tester) async {
    await pump(tester);
    await tap(tester, key('address_book_add'));
    await tester.enterText(find.byType(EditableText).at(0), 'bc1qfriend');
    await tester.enterText(find.byType(EditableText).at(1), 'Friend');
    await tap(tester, find.text('Receive'));
    await tap(tester, find.text('Create'));
    expect(book.created, [Direction.DIRECTION_SEND]);
  });

  testWidgets('an entry copies its address and changes its label', (tester) async {
    final copied = watchClipboard(tester);
    await pump(tester);
    await tap(tester, find.text('Shop'));
    await tester.tap(find.text('Copy Address'));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(copied, [_addresses.first]);

    await tap(tester, find.text('Edit Label'));
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, 'Shop');
    await tester.enterText(find.byType(EditableText), 'Market');
    await tester.pump();
    await tap(tester, find.text('Update'));
    expect(book.calls, ['update 1 Market']);
    expect(find.text('Edit Label'), findsNothing);
  });

  testWidgets('Delete asks first and shows its error', (tester) async {
    await pump(tester, 'phone');
    await tap(tester, find.text('Shop'));
    await tap(tester, find.text('Delete'));
    await modernShot('address-book-delete');
    expect(find.text('Are you sure you want to delete "Shop"?'), findsOneWidget);
    expect(book.calls, isEmpty);
    book.failure = 'entry is locked';
    await tap(tester, find.widgetWithText(ModernButton, 'Delete'));
    expect(find.textContaining('Entry is locked'), findsOneWidget);
    book.failure = null;
    await tap(tester, find.widgetWithText(ModernButton, 'Delete'));
    expect(book.calls, ['delete 1', 'delete 1']);
    expect(find.text('Delete Address'), findsNothing);
  });

  testWidgets('a failed read shows why', (tester) async {
    book
      ..error = 'bitwindowd is down'
      ..sendEntries = [];
    await pump(tester);
    expect(find.text('Bitwindowd is down'), findsOneWidget);
  });

  for (final window in modernWindows.keys) {
    testWidgets('About a chain on $window', (tester) async {
      final (:size, :phone, :dark) = modernWindows[window]!;
      await pumpModern(
        tester,
        ModernColumns(
          child: Builder(builder: (context) => ModernLink('about', onTap: () => showChainAbout(context, Thunder()))),
        ),
        size: size,
        phone: phone,
        dark: dark,
        shell: true,
      );
      await tap(tester, find.text('about'));
      await modernShot('chain-about-$window');
      expect(tester.takeException(), isNull);
      expect(find.text('About Thunder'), findsOneWidget);
      expect(find.text('View Source Code'), findsOneWidget);
      expect(find.text('${Thunder().slot}'), findsOneWidget);
    });
  }
}
