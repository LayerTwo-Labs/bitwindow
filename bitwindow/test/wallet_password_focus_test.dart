import 'dart:io';

import 'package:bitwindow/dialogs/change_password_dialog.dart';
import 'package:bitwindow/dialogs/encrypt_wallet_dialog.dart';
import 'package:bitwindow/pages/remove_encryption_page.dart';
import 'package:connectrpc/connect.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'test_utils.dart';

/// Takes [password] as the right one, and answers each call after a short wait, as the backend does.
class _SlowWalletReader extends WalletReaderProvider {
  _SlowWalletReader(this.password) : super(Directory.systemTemp);

  final String password;
  int calls = 0;

  Future<void> _answer(String given) async {
    calls++;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (given != password) {
      throw ConnectException(Code.unauthenticated, 'incorrect password');
    }
  }

  @override
  Future<void> removeEncryption(String password) => _answer(password);

  @override
  Future<void> changePassword(String oldPassword, String newPassword) => _answer(oldPassword);

  @override
  Future<void> encryptWallet(String password) => _answer(password);
}

_SlowWalletReader _useReader(String password) {
  final reader = _SlowWalletReader(password);
  GetIt.I.registerSingleton<WalletReaderProvider>(reader);
  addTearDown(() => GetIt.I.unregister<WalletReaderProvider>());
  return reader;
}

Future<void> _submit(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
}

Future<void> _openDialog(WidgetTester tester, Future<bool?> Function(BuildContext) show) async {
  await tester.pumpSailPage(
    Builder(
      builder: (context) => TextButton(onPressed: () => show(context), child: const Text('open')),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Finder _fields(Type scope) => find.descendant(of: find.byType(scope), matching: find.byType(EditableText));

bool _hasFocus(WidgetTester tester, Finder field) => tester.widget<EditableText>(field).focusNode.hasFocus;

void main() {
  setUpAll(registerTestDependencies);

  testWidgets('Remove encryption: after a wrong password, Enter tries the next password', (tester) async {
    final reader = _useReader('right');
    await tester.pumpSailPage(const RemoveEncryptionPage());
    final field = find.byType(EditableText);

    await tester.enterText(field, 'wrong');
    await _submit(tester);
    expect(find.text('Incorrect password'), findsOneWidget);
    expect(_hasFocus(tester, field), isTrue);

    tester.testTextInput.enterText('right');
    await _submit(tester);
    expect(reader.calls, 2);
  });

  testWidgets('Change password: after a wrong current password, the current password field has the focus', (
    tester,
  ) async {
    _useReader('old');
    await _openDialog(tester, ChangePasswordDialog.show);
    final fields = _fields(ChangePasswordDialog);

    await tester.enterText(fields.at(0), 'wrong');
    await tester.enterText(fields.at(1), 'new');
    await tester.enterText(fields.at(2), 'new');
    await _submit(tester);

    expect(find.text('Incorrect current password'), findsOneWidget);
    expect(_hasFocus(tester, fields.at(0)), isTrue);
  });

  testWidgets('Encrypt: after a failure, the password field has the focus', (tester) async {
    _useReader('other');
    await _openDialog(tester, EncryptWalletDialog.show);
    final fields = _fields(EncryptWalletDialog);

    await tester.enterText(fields.at(0), 'pw');
    await tester.enterText(fields.at(1), 'pw');
    await _submit(tester);

    expect(find.text('Error encrypting wallet: incorrect password'), findsOneWidget);
    expect(_hasFocus(tester, fields.at(0)), isTrue);
  });

  testWidgets('Encrypt: Enter and a click at the same time send one request', (tester) async {
    final reader = _useReader('pw');
    await _openDialog(tester, EncryptWalletDialog.show);
    final fields = _fields(EncryptWalletDialog);

    await tester.enterText(fields.at(0), 'pw');
    await tester.enterText(fields.at(1), 'pw');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    final button = tester.widget<SailButton>(find.widgetWithText(SailButton, 'Encrypt Wallet').last);
    await tester.runAsync(() async => button.onPressed!());
    await tester.pumpAndSettle();

    expect(reader.calls, 1);
    expect(find.byType(EncryptWalletDialog), findsNothing);
  });
}
