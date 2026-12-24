import 'package:bitwindow/models/multisig_group.dart';
import 'package:bitwindow/providers/multisig_provider.dart';
import 'package:bitwindow/widgets/psbt_coordinator_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/sidechain_core.dart';

import 'test_utils.dart';

const _regtestAddress = 'bcrt1qct8a8wlqkn3d5dq969h9pnsp6a4995pr4pevaz';
const _testnetAddress = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

MultisigGroup _group() => MultisigGroup(
  id: 'group',
  name: 'Multisig group',
  n: 2,
  m: 2,
  created: 0,
  keys: const [],
  balance: 1,
  utxos: 1,
);

class _RegtestConf extends ChangeNotifier implements BitcoinConfProvider {
  @override
  BitcoinNetwork get network => BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CreateTransactionViewModel _viewModel(String address, String amount) {
  return CreateTransactionViewModel(
      group: _group(),
      addressNetwork: BitcoinNetwork.BITCOIN_NETWORK_REGTEST,
      coins: const SpendableCoins(freeSats: 100000000, freeCount: 1, heldSats: 0, held: []),
    )
    ..destinationController.text = address
    ..amountController.text = amount;
}

void main() {
  setUpAll(loadBundledFonts);

  tearDown(() => GetIt.I.reset());

  group('CreateTransactionViewModel', () {
    test('takes a regtest address with spaces around it', () {
      final viewModel = _viewModel(' $_regtestAddress ', '0.1');
      expect(viewModel.destination, _regtestAddress);
      expect(viewModel.addressError, isNull);
      expect(viewModel.amountError, isNull);
      expect(viewModel.canCreateTransaction, isTrue);
    });

    test('refuses an address of another network', () {
      final viewModel = _viewModel(_testnetAddress, '0.1');
      expect(viewModel.addressError, '$_testnetAddress is not a Regtest address');
      expect(viewModel.canCreateTransaction, isFalse);
    });

    test('refuses text that is not an address', () {
      final viewModel = _viewModel('notanaddress', '0.1');
      expect(viewModel.addressError, 'Invalid address');
      expect(viewModel.canCreateTransaction, isFalse);
    });

    test('refuses an amount of zero or less', () {
      for (final amount in ['0', '-1', '0.00000000']) {
        final viewModel = _viewModel(_regtestAddress, amount);
        expect(viewModel.amountError, 'The amount must be more than zero.', reason: amount);
        expect(viewModel.canCreateTransaction, isFalse, reason: amount);
      }
    });

    test('refuses one satoshi more than the balance and takes the full balance', () {
      expect(_viewModel(_regtestAddress, '1.00000001').amountError, 'The amount is more than the available balance.');
      expect(_viewModel(_regtestAddress, '1.00000000').amountError, isNull);
      expect(_viewModel(_regtestAddress, '9' * 309).amountError, 'The amount is more than the available balance.');
    });
  });

  testWidgets('shows both field errors under their fields', (tester) async {
    GetIt.I.registerSingleton<BitcoinConfProvider>(_RegtestConf());
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpSailPage(PSBTCoordinatorModal(group: _group()));
    await tester.binding.setSurfaceSize(const Size(1024, 700));
    await tester.pump();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), _testnetAddress);
    await tester.enterText(fields.at(1), '1.5');
    await tester.pump();

    expect(find.text('$_testnetAddress is not a Regtest address').hitTestable(), findsOneWidget);
    expect(find.text('The amount is more than the available balance.').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
