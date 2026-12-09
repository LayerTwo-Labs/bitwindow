import 'dart:async';

import 'package:bitwindow/pages/welcome/multisig_config_step.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixnum/fixnum.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

String _descriptor(int keys) {
  final xpubs = List.generate(
    keys,
    (i) =>
        'xpub6BhcZ6e2B4xn98Joc61f6XUdhzJK5Jfzm8H1eiMuU17VGPQcnrZQJfbE9t2C5uRYBujDir9ZKKECakVT3HJSQD9jdxzwgciw3qLYKMwbYSp$i',
  ).join(',');
  return 'wsh(sortedmulti(3,$xpubs/0/*))#hcnr7ydd';
}

void main() {
  testWidgets('the export dialog fits five keys without overflow', (tester) async {
    tester.view.physicalSize = const Size(1280, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
          child: const SizedBox.expand(),
        ),
      ),
    );

    unawaited(
      showMultisigExportDialog(
        tester.element(find.byType(SizedBox).first),
        export: wmpb.CreateMultisigWalletResponse(receiveDescriptor: _descriptor(5), changeDescriptor: _descriptor(5)),
        coldcardConfig: 'Name: w\nPolicy: 3 of 5\nFormat: P2WSH\n${_descriptor(5)}',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Multisig wallet created'), findsOneWidget);
  });

  test('the Core import command rescans from the wallet start', () {
    final fromGenesis = multisigCoreImportCommand(
      wmpb.CreateMultisigWalletResponse(receiveDescriptor: 'wsh(r)#aaaaaaaa', changeDescriptor: 'wsh(c)#bbbbbbbb'),
    );
    expect(fromGenesis, contains('{"desc":"wsh(r)#aaaaaaaa","active":true,"internal":false,"timestamp":0,'));
    expect(fromGenesis, contains('{"desc":"wsh(c)#bbbbbbbb","active":true,"internal":true,"timestamp":0,'));
    expect(fromGenesis, isNot(contains('now')));

    final fromBirth = multisigCoreImportCommand(
      wmpb.CreateMultisigWalletResponse(
        receiveDescriptor: 'wsh(r)#aaaaaaaa',
        changeDescriptor: 'wsh(c)#bbbbbbbb',
        rescanFrom: Int64(1796794017),
      ),
    );
    expect('"timestamp":1796794017'.allMatches(fromBirth).length, 2);
  });
}
