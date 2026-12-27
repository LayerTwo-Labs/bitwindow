import 'dart:async';

import 'package:bitwindow/pages/settings/settings_soft_forks.dart';
import 'package:bitwindow/soft_forks/remote_enforcer_dialog.dart';
import 'package:connectrpc/connect.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import '../../sail_ui/test/modern_harness.dart';

const _published = 'https://enforcer.signet.example';
const _user = 'http://127.0.0.1:50051';

class _Binaries extends ChangeNotifier implements BinaryProvider {
  @override
  List<Binary> binaries = [Enforcer()];

  @override
  bool isConnected(Binary binary) => false;

  @override
  bool isInitializing(Binary binary) => false;

  @override
  bool isStopping(Binary binary) => false;

  @override
  String? connectionError(Binary binary) => null;

  @override
  String? startupError(Binary binary) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NodeMode extends ChangeNotifier implements NodeModeProvider {
  int loads = 0;

  @override
  wmpb.NodeMode mode = wmpb.NodeMode.NODE_MODE_LIGHT;

  @override
  bool remoteEnforcerAvailable = true;

  @override
  bool get isFull => mode == wmpb.NodeMode.NODE_MODE_FULL;

  @override
  Future<void> load() async {
    loads++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallet implements OrchestratorWalletRPC {
  String userUrl = '';
  final List<String> sets = [];
  Completer<void>? hold;

  @override
  Future<wmpb.GetRemoteEnforcerResponse> getRemoteEnforcer() async => wmpb.GetRemoteEnforcerResponse(
    url: userUrl.isEmpty ? _published : userUrl,
    isOverride: userUrl.isNotEmpty,
    defaultUrl: _published,
  );

  @override
  Future<wmpb.SetRemoteEnforcerResponse> setRemoteEnforcer(String url) async {
    sets.add(url);
    await hold?.future;
    if (url.isNotEmpty && !url.startsWith('http')) {
      throw ConnectException(Code.invalidArgument, 'invalid remote enforcer URL: start it with http:// or https://');
    }
    userUrl = url;
    return wmpb.SetRemoteEnforcerResponse(url: url.isEmpty ? _published : url);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator implements OrchestratorRPC {
  @override
  final OrchestratorWalletRPC wallet;

  _Orchestrator(this.wallet);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _NodeMode nodeMode;
  late _Wallet wallet;

  setUp(() async {
    await GetIt.I.reset();
    nodeMode = _NodeMode();
    wallet = _Wallet();
    GetIt.I.registerSingleton<BinaryProvider>(_Binaries());
    GetIt.I.registerSingleton<NodeModeProvider>(nodeMode);
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator(wallet));
  });

  tearDown(() => GetIt.I.reset());

  setUpAll(loadModernFonts);

  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: SailTheme(
          data: SailThemeData.lightTheme(
            SailColorScheme.orange,
            true,
            SailFontValues.inter,
            SailThemeStyle.classic,
          ),
          child: const Scaffold(body: SingleChildScrollView(child: SettingsSoftForks())),
        ),
      ),
    );
  }

  Future<void> openDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('sidechain_status_detail')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> press(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('the remote enforcer text opens a dialog that saves a URL and goes back to the default', (tester) async {
    await pumpSettings(tester);
    expect(find.text('Remote Enforcer'), findsOneWidget);

    await openDialog(tester);
    expect(find.byType(RemoteEnforcerDialog), findsOneWidget);
    expect(find.text(_published), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('remote_enforcer_url')).first, _user);
    await press(tester, 'remote_enforcer_save');
    expect(wallet.sets, [_user]);
    expect(nodeMode.loads, 1);
    expect(find.byType(RemoteEnforcerDialog), findsNothing);

    await openDialog(tester);
    expect(find.text(_user), findsOneWidget);
    await press(tester, 'remote_enforcer_default');
    expect(wallet.sets, [_user, '']);
    expect(nodeMode.loads, 2);
    expect(find.byType(RemoteEnforcerDialog), findsNothing);
  });

  testWidgets('the dialog shows a rejected URL inline and stays open', (tester) async {
    await pumpSettings(tester);
    await openDialog(tester);

    await tester.enterText(find.byKey(const ValueKey('remote_enforcer_url')).first, 'enforcer.example:50051');
    await press(tester, 'remote_enforcer_save');

    expect(find.byType(SailInlineError), findsOneWidget);
    expect(find.text('Invalid remote enforcer URL: start it with http:// or https://'), findsOneWidget);
    expect(find.byType(RemoteEnforcerDialog), findsOneWidget);
    expect(nodeMode.loads, 0);
  });

  testWidgets('a full node shows no remote enforcer link', (tester) async {
    nodeMode.mode = wmpb.NodeMode.NODE_MODE_FULL;
    await pumpSettings(tester);
    expect(find.byKey(const ValueKey('sidechain_status_detail')), findsNothing);
  });

  group('Modern', () {
    Future<void> openPanel(WidgetTester tester, {String window = 'desktop'}) async {
      final (:size, :phone, :dark) = modernWindows[window]!;
      await pumpModern(
        tester,
        ModernToolPage(
          title: 'Soft Forks',
          children: (context) => [
            ModernButton('Remote Enforcer', onPressed: () => showRemoteEnforcerDialog(context)),
          ],
        ),
        size: size,
        phone: phone,
        dark: dark,
        shell: true,
      );
      await tester.tap(find.text('Remote Enforcer'));
      await tester.pumpAndSettle();
    }

    for (final window in modernWindows.keys) {
      testWidgets('the remote enforcer panel fits $window', (tester) async {
        await openPanel(tester, window: window);
        expect(find.text(_published), findsOneWidget);
        expect(find.byType(SailDialog), findsNothing);
        expect(tester.takeException(), isNull);
        await modernShot('remote_enforcer_$window');
      });
    }

    testWidgets('it saves a URL, closes, and goes back to the default', (tester) async {
      await openPanel(tester);
      await tester.enterText(find.byKey(const ValueKey('remote_enforcer_url')), _user);
      await press(tester, 'remote_enforcer_save');
      expect(wallet.sets, [_user]);
      expect(nodeMode.loads, 1);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('remote_enforcer_panel')), findsNothing);

      await tester.tap(find.text('Remote Enforcer'));
      await tester.pumpAndSettle();
      expect(find.text(_user), findsOneWidget);
      await press(tester, 'remote_enforcer_default');
      expect(wallet.sets, [_user, '']);
    });

    testWidgets('a save that runs blocks the default', (tester) async {
      wallet.userUrl = _user;
      await openPanel(tester);
      wallet.hold = Completer<void>();
      tester.widget<ModernButton>(find.byKey(const ValueKey('remote_enforcer_save'))).onPressed!();
      await tester.pump();
      final useDefault = find.byKey(const ValueKey('remote_enforcer_default'));
      expect(tester.widget<ModernButton>(useDefault).onPressed, isNull);
      wallet.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('remote_enforcer_panel')), findsNothing);
    });

    testWidgets('a refused URL shows its error and stays open', (tester) async {
      await openPanel(tester);
      await tester.enterText(find.byKey(const ValueKey('remote_enforcer_url')), 'enforcer.example:50051');
      await press(tester, 'remote_enforcer_save');
      expect(find.text('Invalid remote enforcer URL: start it with http:// or https://'), findsOneWidget);
      expect(find.byKey(const ValueKey('remote_enforcer_panel')), findsOneWidget);
      await modernShot('remote_enforcer_error');
    });
  });
}
