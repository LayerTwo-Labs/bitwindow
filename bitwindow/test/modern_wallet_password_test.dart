import 'dart:async';
import 'dart:io';

import 'package:bitwindow/widgets/lock_wallet_action.dart';
import 'package:connectrpc/connect.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

import 'modern_harness.dart';
import 'modern_tool_harness.dart';
import 'test_utils.dart';

class _Wallets extends WalletReaderProvider {
  _Wallets() : super(Directory.systemTemp);

  final List<List<String>> calls = [];
  late Completer<void> answer;

  Future<void> _call(List<String> values) {
    calls.add(values);
    answer = Completer();
    return answer.future;
  }

  @override
  Future<void> encryptWallet(String password) => _call([password]);

  @override
  Future<void> changePassword(String oldPassword, String newPassword) => _call([oldPassword, newPassword]);
}

void main() {
  late _Wallets wallets;

  setUp(() async {
    await registerTestDependencies();
    wallets = _Wallets();
    if (GetIt.I.isRegistered<WalletReaderProvider>()) {
      GetIt.I.unregister<WalletReaderProvider>();
    }
    GetIt.I.registerSingleton<WalletReaderProvider>(wallets);
  });

  Widget page({bool inPanel = false}) {
    List<Widget> rows(BuildContext context) => [
      ModernRow(icon: SailSVGAsset.lock, title: 'open encrypt', onTap: () => encryptWallet(context)),
      ModernRow(icon: SailSVGAsset.key, title: 'open change', onTap: () => changeWalletPassword(context)),
    ];
    return ModernToolPage(
      title: 'Page',
      children: (context) => inPanel
          ? [
              ModernPanelStack(
                home: (context) => ModernPanel(
                  title: 'Wallet',
                  close: () async {},
                  children: [Builder(builder: (context) => Column(children: rows(context)))],
                ),
              ),
            ]
          : rows(context),
    );
  }

  Finder field(String label) => find.descendant(
    of: find.byWidgetPredicate((widget) => widget is ModernField && widget.label == label),
    matching: find.byType(EditableText),
  );
  EditableText editable(WidgetTester tester, String label) => tester.widget(field(label));
  final openPanel = find.text('Confirm Password');
  final encrypt = find.widgetWithText(ModernButton, 'Encrypt Wallet');
  final change = find.widgetWithText(ModernButton, 'Change Password');

  Future<void> fill(WidgetTester tester, Map<String, String> values) async {
    for (final MapEntry(key: label, value: text) in values.entries) {
      await tester.enterText(field(label), text);
    }
  }

  Map<String, String> passwords(String old, String next, String confirm) => {
    'Current Encryption Password': old,
    'New Encryption Password': next,
    'Confirm New Encryption Password': confirm,
  };

  for (final MapEntry(key: name, value: (size, phone, dark)) in modernSizes.entries) {
    testWidgets('the panels fit $name', (tester) async {
      await loadBundledFonts();
      for (final part in ['encrypt', 'change']) {
        await tester.pumpWidget(const SizedBox());
        await pumpTool(tester, page(), size: size, phone: phone, dark: dark);
        await tapTool(tester, find.text('open $part'));
        await tester.tap(part == 'encrypt' ? encrypt : change);
        await settleTool(tester);
        expect(tester.takeException(), isNull);
        await modernShot('password-$part-$name');
      }
    });
  }

  testWidgets('Encrypt checks both passwords, then sends one request', (tester) async {
    await pumpTool(tester, page());
    await tapTool(tester, find.text('open encrypt'));
    expect(find.text('You will need to enter this password every time you start BitWindow.'), findsOneWidget);
    expect(find.textContaining('WARNING: If you lose your password'), findsOneWidget);
    expect(editable(tester, 'Password').focusNode.hasFocus, isTrue);
    await tester.tap(encrypt);
    await settleTool(tester);
    expect(find.text('Please enter a password'), findsOneWidget);
    await fill(tester, {'Password': 'pw', 'Confirm Password': 'other'});
    await tester.tap(encrypt);
    await settleTool(tester);
    expect(find.text('Passwords do not match'), findsOneWidget);
    expect(wallets.calls, isEmpty);

    await fill(tester, {'Confirm Password': 'pw'});
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.byType(ModernButton)));
    await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('modern_panel_close'))));
    await settleTool(tester);
    expect(wallets.calls, [
      ['pw'],
    ]);
    expect(openPanel, findsOneWidget, reason: 'the panel stays while the request runs');

    wallets.answer.complete();
    await settleTool(tester);
    expect(find.text('Wallet encrypted'), findsOneWidget);
    expect(openPanel, findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Encrypt keeps the panel after a failure, with the focus in the password', (tester) async {
    await pumpTool(tester, page());
    await tapTool(tester, find.text('open encrypt'));
    await fill(tester, {'Password': 'pw', 'Confirm Password': 'pw'});
    await tester.tap(encrypt);
    await tester.pump();
    wallets.answer.completeError(ConnectException(Code.internal, 'disk full'));
    await settleTool(tester);
    expect(find.text('Error encrypting wallet: disk full'), findsOneWidget);
    expect(editable(tester, 'Password').focusNode.hasFocus, isTrue);
    expect(find.text('Wallet encrypted'), findsNothing);
  });

  testWidgets('the eye shows one password at a time', (tester) async {
    await pumpTool(tester, page());
    await tapTool(tester, find.text('open encrypt'));
    expect(editable(tester, 'Password').obscureText, isTrue);
    await tester.tap(find.bySemanticsLabel('Show the password').first);
    await settleTool(tester);
    expect(editable(tester, 'Password').obscureText, isFalse);
    expect(editable(tester, 'Confirm Password').obscureText, isTrue);
  });

  testWidgets('Change password has each check', (tester) async {
    await pumpTool(tester, page());
    await tapTool(tester, find.text('open change'));
    for (final (values, error) in [
      (passwords('', '', ''), 'Please enter your current password'),
      (passwords('a', '', ''), 'Please enter a new password'),
      (passwords('a', 'b', 'c'), 'New passwords do not match'),
      (passwords('a', 'a', 'a'), 'New password must be different from old password'),
    ]) {
      await fill(tester, values);
      await tester.tap(change);
      await settleTool(tester);
      expect(find.text(error), findsOneWidget);
    }
    expect(wallets.calls, isEmpty);

    await fill(tester, passwords('a', 'b', 'b'));
    await tester.tap(change);
    await tester.pump();
    wallets.answer.completeError(ConnectException(Code.unauthenticated, 'incorrect password'));
    await settleTool(tester);
    expect(find.text('Incorrect current password'), findsOneWidget);
    expect(editable(tester, 'Current Encryption Password').focusNode.hasFocus, isTrue);
  });

  testWidgets('a panel over another one goes back to it when it is done', (tester) async {
    await pumpTool(tester, page(inPanel: true));
    await tapTool(tester, find.text('open change'));
    expect(find.byKey(const ValueKey('modern_panel_back')), findsOneWidget);
    await fill(tester, passwords('a', 'b', 'b'));
    await tester.tap(change);
    await tester.pump();
    wallets.answer.complete();
    await settleTool(tester);
    expect(wallets.calls, [
      ['a', 'b'],
    ]);
    expect(find.text('Password changed'), findsOneWidget);
    expect(find.text('open change'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });
}
