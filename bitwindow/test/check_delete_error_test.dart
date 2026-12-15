import 'package:bitwindow/pages/wallet/check_detail_page.dart';
import 'package:bitwindow/providers/check_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

import 'test_utils.dart';

class _CheckProvider extends ChangeNotifier implements CheckProvider {
  @override
  String? modelError;

  @override
  Future<void> deleteCheck(int id) async => throw WalletException('cannot delete funded cheque');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(loadBundledFonts);

  setUp(() async {
    await GetIt.I.reset();
    GetIt.I.registerSingleton<CheckProvider>(_CheckProvider());
  });

  tearDown(() => GetIt.I.reset());

  testWidgets('a refused delete shows the reason', (tester) async {
    var deleted = false;
    final check = Cheque(id: Int64(1), address: 'bcrt1qcheck', expectedAmountSats: Int64(1000));
    await tester.pumpSailPage(
      Builder(
        builder: (context) => SailButton(
          label: 'Open',
          onPressed: () async => confirmDeleteCheck(context, check, onDeleted: () async => deleted = true),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(deleted, isFalse);
    expect(find.textContaining('Could not delete the check: cannot delete funded cheque'), findsOneWidget);
    expect(find.text('Check deleted successfully'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });
}
