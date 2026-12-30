import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:auto_route/auto_route.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/pages/unlock_wallet_page.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

import 'modern_harness.dart';

class _Writer extends WalletWriterProvider {
  _Writer({this.existing = false}) : super(bitwindowAppDir: Directory.systemTemp);

  final bool existing;
  Object? error;
  int calls = 0;

  /// Holds each new wallet until the test completes it.
  Completer<void>? hold;
  final created = <({String? words, String? passphrase, int account, String? path, bool electrum})>[];

  @override
  Future<bool> hasExistingWallet() async => existing;

  Future<void> _add(String? words, String? passphrase, int account, String? path, {required bool electrum}) async {
    calls++;
    await hold?.future;
    if (error case final error?) {
      throw error;
    }
    created.add((words: words, passphrase: passphrase, account: account, path: path, electrum: electrum));
  }

  @override
  Future<void> createElectrumWallet({
    required String name,
    required WalletGradient gradient,
    String? customMnemonic,
    String? passphrase,
    String? xpubOrDescriptor,
    String? scriptType,
    int account = 0,
    String? derivationPath,
    String? hardwareDeviceType,
    String? hardwareFingerprint,
    String? privateDescriptor,
  }) => _add(customMnemonic, passphrase, account, derivationPath, electrum: true);
}

class _Reader extends WalletReaderProvider {
  _Reader(this.password) : super(Directory.systemTemp) {
    applyWatchFrame(wmpb.WatchWalletDataResponse(state: wmpb.WalletState.WALLET_STATE_LOCKED, encrypted: true));
  }

  final String password;

  @override
  Future<bool> unlockWallet(String password) async => password == this.password;
}

class _WalletRPC extends Fake implements OrchestratorWalletRPC {
  List<wmpb.WalletBackup> backups = [
    wmpb.WalletBackup(
      backupId: 'a',
      sourceName: 'Local backup',
      valid: true,
      encrypted: true,
      latestKnownBalance: [
        wmpb.BalanceSnapshot(
          displayName: 'Bitcoin Core',
          confirmedSats: wmpb.BalanceSnapshot().confirmedSats + 150000000,
        ),
        wmpb.BalanceSnapshot(
          displayName: 'Thunder',
          confirmedSats: wmpb.BalanceSnapshot().confirmedSats + 2000000,
        ),
      ],
    ),
    wmpb.WalletBackup(backupId: 'b', sourceName: 'wallet-2026-12-01.zip', valid: true),
    wmpb.WalletBackup(backupId: 'c', sourceName: 'old.zip', errorMessage: 'The file has no wallet'),
  ];
  Object? listError;
  Completer<void>? hold;
  String? failure;
  final restored = <(String, String)>[];

  @override
  Future<wmpb.ListWalletBackupsResponse> listWalletBackups() async {
    if (listError case final error?) {
      throw error;
    }
    return wmpb.ListWalletBackupsResponse(backups: backups);
  }

  @override
  Stream<wmpb.RestoreWalletBackupProgressResponse> restoreWalletBackupStream({
    required String backupId,
    String password = '',
  }) async* {
    restored.add((backupId, password));
    yield wmpb.RestoreWalletBackupProgressResponse(
      steps: [
        wmpb.RestoreWalletBackupStep(stepId: 'check', name: 'Reading the backup'),
        wmpb.RestoreWalletBackupStep(stepId: 'write', name: 'Restoring wallet files'),
      ],
    );
    yield _status('check', wmpb.RestoreWalletBackupStepState.RESTORE_WALLET_BACKUP_STEP_STATE_COMPLETED);
    yield _status('write', wmpb.RestoreWalletBackupStepState.RESTORE_WALLET_BACKUP_STEP_STATE_STARTED);
    await hold?.future;
    if (failure case final failure?) {
      yield _status('write', wmpb.RestoreWalletBackupStepState.RESTORE_WALLET_BACKUP_STEP_STATE_FAILED, error: failure);
      return;
    }
    yield wmpb.RestoreWalletBackupProgressResponse(
      status: wmpb.RestoreWalletBackupProgressStatus(complete: true),
    );
  }

  wmpb.RestoreWalletBackupProgressResponse _status(
    String step,
    wmpb.RestoreWalletBackupStepState state, {
    String error = '',
  }) => wmpb.RestoreWalletBackupProgressResponse(
    status: wmpb.RestoreWalletBackupProgressStatus(stepId: step, state: state, error: error),
  );

  @override
  Future<wmpb.GetWalletStatusResponse> getWalletStatus() async => wmpb.GetWalletStatusResponse();
}

class _Picker extends FilePickerPlatform {
  @override
  Future<Uri?> pickDirectory({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => Directory.systemTemp.uri;
}

class _DataConf extends ChangeNotifier implements BitcoinConfProvider {
  int saves = 0;
  final commit = Completer<void>();

  @override
  Future<void> updateDataDir(String? dataDir, {required BitcoinNetwork forNetwork}) async => saves++;

  @override
  bool hasDataDirFor(BitcoinNetwork network) => true;

  @override
  Future<void> commitNetworkChange(BitcoinNetwork network) => commit.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orchestrator extends Fake implements OrchestratorRPC {
  _Orchestrator(this.wallet);

  @override
  final OrchestratorWalletRPC wallet;
}

final _words = List.filled(12, 'abandon').join(' ');

Finder _button(String label) => find.widgetWithText(ModernButton, label);

Finder _field(String label) =>
    find.descendant(of: find.widgetWithText(ModernLabelled, label), matching: find.byType(EditableText));

bool _enabled(WidgetTester tester, String label) => tester.widget<ModernButton>(_button(label)).onPressed != null;

void main() {
  late _Writer writer;
  late _WalletRPC rpc;

  setUpAll(loadModernFonts);

  setUp(() {
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
    writer = _Writer();
    rpc = _WalletRPC();
    GetIt.I
      ..registerSingleton<WalletReaderProvider>(WalletReaderProvider(Directory.systemTemp))
      ..registerSingleton<WalletWriterProvider>(writer)
      ..registerSingleton<OrchestratorRPC>(_Orchestrator(rpc))
      ..registerSingleton<NodeModeProvider>(NodeModeProvider()..mode = wmpb.NodeMode.NODE_MODE_FULL);
  });
  tearDown(() => GetIt.I.reset());

  void useWriter(_Writer next) {
    GetIt.I.unregister<WalletWriterProvider>();
    GetIt.I.registerSingleton<WalletWriterProvider>(writer = next);
  }

  Widget page({WelcomeScreen screen = WelcomeScreen.initial, VoidCallback? onBack}) => SailCreateWalletPage(
    homeRoute: const PageRouteInfo<void>('TestHome'),
    initialScreen: screen,
    onBack: onBack,
    additionalRestoreOptionsBuilder: (_) => const WalletBackupRestoreOptions(),
  );

  /// Pictures [child] in each window. [open] brings the page to its state.
  void pictures(String name, Widget Function() child, [Future<void> Function(WidgetTester tester)? open]) {
    for (final MapEntry(key: window, value: (:size, :phone, :dark)) in modernWindows.entries) {
      testWidgets('$name fits $window', (tester) async {
        await pumpModern(tester, child(), size: size, phone: phone, dark: dark);
        await tester.pumpAndSettle();
        await open?.call(tester);
        expect(tester.takeException(), isNull);
        await modernShot('sail_${name}_$window');
      });
    }
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  group('create wallet', () {
    pictures('setup', page);
    pictures('setup_create', page, (tester) => tapText(tester, 'Create a Wallet'));
    pictures('setup_paste', page, (tester) => tapText(tester, 'Paste a Seed Phrase'));

    testWidgets('makes a wallet of the selected type', (tester) async {
      await pumpModern(tester, page());
      await tapText(tester, 'Create a Wallet');
      await tester.enterText(_field('Account Index'), '2');
      await tapText(tester, 'Create a New Wallet');

      expect(writer.created.single.electrum, isTrue);
      expect(writer.created.single.account, 2);
      expect(find.text('Wallet Created'), findsOneWidget);
      expect(_button('Continue'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('sail_setup_success');
    });

    testWidgets('shows why the backend made no wallet', (tester) async {
      writer.error = WalletException('the disk is full');
      await pumpModern(tester, page());
      await tapText(tester, 'Create a Wallet');
      await tapText(tester, 'Create a New Wallet');

      expect(find.textContaining('the disk is full'), findsOneWidget);
      expect(_enabled(tester, 'Create a New Wallet'), isTrue);
    });

    testWidgets('restores the words with each option', (tester) async {
      await pumpModern(tester, page());
      await tapText(tester, 'Paste a Seed Phrase');
      await tester.enterText(_field('Seed Phrase'), _words);
      await tester.enterText(_field('Passphrase'), 'extra');
      await tester.enterText(_field('Full Account Path'), "m/84'/1'/3'");
      await tapText(tester, 'Restore');

      final wallet = writer.created.single;
      expect((wallet.words, wallet.passphrase, wallet.path), (_words, 'extra', "m/84'/1'/3'"));
    });

    testWidgets('a second Restore tap during a restore makes one wallet, and the step is locked', (tester) async {
      writer.hold = Completer<void>();
      await pumpModern(tester, page());
      await tapText(tester, 'Paste a Seed Phrase');
      await tester.enterText(_field('Seed Phrase'), _words);
      await tester.ensureVisible(_button('Restore'));
      await tester.tap(_button('Restore'));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<ModernStep>(find.byType(ModernStep)).locked, isTrue);
      await tester.tap(
        find.byWidgetPredicate((w) => w is ModernButton && w.label == 'Restore'),
        warnIfMissed: false,
      );
      await tester.pump();
      writer.hold!.complete();
      await tester.pumpAndSettle();
      expect(writer.calls, 1);
      expect(writer.created, hasLength(1));
    });

    testWidgets('the system back waits for a restore', (tester) async {
      writer.hold = Completer<void>();
      await pumpModern(tester, page());
      await tapText(tester, 'Paste a Seed Phrase');
      await tester.enterText(_field('Seed Phrase'), _words);
      await tester.ensureVisible(_button('Restore'));
      await tester.tap(_button('Restore'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_field('Seed Phrase'), findsOneWidget, reason: 'the restore step stays');
      writer.hold!.complete();
      await tester.pumpAndSettle();
      expect(writer.created, hasLength(1));
    });

    testWidgets('refuses a wrong word count', (tester) async {
      await pumpModern(tester, page());
      await tapText(tester, 'Paste a Seed Phrase');
      await tester.enterText(_field('Seed Phrase'), 'one two three');
      await tapText(tester, 'Restore');

      expect(writer.created, isEmpty);
      expect(find.byType(ModernFormError), findsOneWidget);
    });

    testWidgets('the back button walks one step back', (tester) async {
      await pumpModern(tester, page());
      expect(find.byKey(const ValueKey('modern_step_back')), findsNothing);
      await tapText(tester, 'Paste a Seed Phrase');
      await tester.tap(find.byKey(const ValueKey('modern_step_back')));
      await tester.pumpAndSettle();
      expect(find.text('Set Up Your Wallet'), findsOneWidget);

      await tapText(tester, 'Create a Wallet');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Set Up Your Wallet'), findsOneWidget);
    });

    testWidgets('with a wallet, the page adds one and can close', (tester) async {
      useWriter(_Writer(existing: true));
      var closed = false;
      await pumpModern(tester, page(onBack: () => closed = true));
      await tester.pumpAndSettle();
      expect(find.text('Add a Wallet'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('modern_step_back')));
      expect(closed, isTrue);
    });

    testWidgets('opens the backups from the restore page too', (tester) async {
      await pumpModern(tester, page(screen: WelcomeScreen.restore));
      await tapText(tester, 'Restore from Backup');
      expect(find.text('Local Wallet Backups'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('modern_step_back')));
      await tester.pumpAndSettle();
      expect(find.text('Paste Your Seed Phrase'), findsOneWidget);
    });
  });

  group('unlock', () {
    setUp(() {
      GetIt.I.unregister<WalletReaderProvider>();
      GetIt.I.registerSingleton<WalletReaderProvider>(_Reader('hunter2'));
    });
    pictures('unlock', UnlockWalletPage.new);

    testWidgets('a wrong password shows under the field', (tester) async {
      await pumpModern(tester, const UnlockWalletPage());
      await tester.enterText(find.byType(EditableText), 'wrong');
      await tapText(tester, 'Unlock');
      expect(find.byType(ModernPasswordField), findsOneWidget);
      expect(tester.widget<ModernPasswordField>(find.byType(ModernPasswordField)).error, isNotEmpty);
      expect(tester.takeException(), isNull);
      await modernShot('sail_unlock_wrong');
    });

    testWidgets('the eye shows the password', (tester) async {
      await pumpModern(tester, const UnlockWalletPage());
      expect(tester.widget<EditableText>(find.byType(EditableText)).obscureText, isTrue);
      await tester.tap(find.byType(ModernFieldButton));
      await tester.pump();
      expect(tester.widget<EditableText>(find.byType(EditableText)).obscureText, isFalse);
    });

    testWidgets('the unlock step keeps the error and closes with the right password', (tester) async {
      bool? unlocked;
      await pumpModern(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                unlocked = await showUnlockWalletDialog(context, message: 'Enter your password to sign'),
            child: const Text('open'),
          ),
        ),
      );
      await tapText(tester, 'open');
      await tester.enterText(find.byType(EditableText), 'wrong');
      await tapText(tester, 'Unlock');
      expect(tester.widget<ModernPasswordField>(find.byType(ModernPasswordField)).error, isNotEmpty);
      await modernShot('sail_unlock_step');

      await tester.enterText(find.byType(EditableText), 'hunter2');
      await tapText(tester, 'Unlock');
      expect(unlocked, isTrue);
      expect(find.byType(ModernStep), findsNothing);
    });
  });

  group('backups', () {
    pictures('backup', () => const BackupWalletPage(appName: 'BitWindow'));
    pictures('restore', () => const RestoreWalletPage(), (tester) => tapText(tester, 'Local backup'));

    testWidgets('a backup needs a folder on a desktop', (tester) async {
      await pumpModern(tester, const BackupWalletPage(appName: 'BitWindow'));
      expect(_enabled(tester, 'Create Backup'), isFalse);
      expect(find.text('Save Location'), findsOneWidget);
    });

    testWidgets('a phone shares the backup and has no folder', (tester) async {
      await pumpModern(tester, const BackupWalletPage(appName: 'BitWindow'), size: const Size(390, 844), phone: true);
      expect(_enabled(tester, 'Create Backup'), isTrue);
      expect(find.text('Save Location'), findsNothing);
    });

    testWidgets('a backup with coins on more chains puts one dot between the chains', (tester) async {
      await pumpModern(tester, const RestoreWalletPage());
      await tester.pumpAndSettle();
      expect(
        find.text('1.5200,0000 BTC · Bitcoin Core: 1.5000,0000 BTC · Thunder: 0.0200,0000 BTC'),
        findsOneWidget,
      );
    });

    testWidgets('a phone shows every chain of a backup', (tester) async {
      await pumpModern(tester, const RestoreWalletPage(), size: const Size(390, 844), phone: true);
      await tester.pumpAndSettle();
      final line = tester.renderObject<RenderParagraph>(
        find.text('1.5200,0000 BTC · Bitcoin Core: 1.5000,0000 BTC · Thunder: 0.0200,0000 BTC'),
      );
      expect(line.didExceedMaxLines, isFalse);
    });

    testWidgets('a backup with a password asks for it, then shows each step', (tester) async {
      rpc.hold = Completer();
      await pumpModern(tester, const RestoreWalletPage());
      await tester.pumpAndSettle();
      expect(_enabled(tester, 'Restore Selected Backup'), isFalse);
      await tapText(tester, 'Local backup');
      await tapText(tester, 'Restore Selected Backup');
      expect(find.text('Encrypted Wallet Backup'), findsOneWidget);
      expect(_enabled(tester, 'Restore'), isFalse);
      await tester.enterText(find.byType(EditableText), 'hunter2');
      await tester.pump();
      await modernShot('sail_restore_password');
      await tester.tap(_button('Restore'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(rpc.restored, [('a', 'hunter2')]);
      expect(find.text('Restoring Wallet'), findsOneWidget);
      expect(_button('Close'), findsNothing);
      await modernShot('sail_restore_progress');

      rpc.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Wallet restored successfully!'), findsOneWidget);
      expect(_button('Close'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a system back after a restore tells the caller that the wallet is here', (tester) async {
      Object? result = 'none';
      await pumpModern(
        tester,
        Builder(
          builder: (context) => ModernLink(
            'restore',
            onTap: () async => result = await Navigator.of(
              context,
            ).push<bool?>(MaterialPageRoute(builder: (_) => const RestoreWalletPage())),
          ),
        ),
      );
      await tapText(tester, 'restore');
      await tester.pumpAndSettle();
      await tapText(tester, 'wallet-2026-12-01.zip');
      await tapText(tester, 'Restore Selected Backup');
      await tester.pumpAndSettle();
      expect(find.text('Wallet restored successfully!'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('a running restore takes no back', (tester) async {
      rpc.hold = Completer();
      Object? result = 'none';
      await pumpModern(
        tester,
        Builder(
          builder: (context) => ModernLink(
            'restore',
            onTap: () async => result = await Navigator.of(
              context,
            ).push<bool?>(MaterialPageRoute(builder: (_) => const RestoreWalletPage())),
          ),
        ),
      );
      await tapText(tester, 'restore');
      await tester.pumpAndSettle();
      await tapText(tester, 'wallet-2026-12-01.zip');
      await tester.tap(find.text('Restore Selected Backup'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Restoring Wallet'), findsOneWidget);
      expect(find.byKey(const ValueKey('modern_step_back')), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Restoring Wallet'), findsOneWidget);
      expect(result, 'none');

      rpc.hold!.complete();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('a failed step stays on the page with its error', (tester) async {
      rpc.failure = 'the disk is full';
      await pumpModern(tester, const RestoreWalletPage());
      await tester.pumpAndSettle();
      await tapText(tester, 'wallet-2026-12-01.zip');
      await tapText(tester, 'Restore Selected Backup');
      expect(find.text('Restore failed: the disk is full'), findsOneWidget);
      expect(_button('Close'), findsOneWidget);
      await modernShot('sail_restore_failed');
    });

    testWidgets('a bad backup shows its error and takes no tap', (tester) async {
      await pumpModern(tester, const RestoreWalletPage());
      await tester.pumpAndSettle();
      expect(find.text('The file has no wallet'), findsOneWidget);
      await tapText(tester, 'old.zip');
      expect(_enabled(tester, 'Restore Selected Backup'), isFalse);
    });

    testWidgets('shows an empty list and a list that failed', (tester) async {
      rpc.backups = [];
      await pumpModern(tester, const RestoreWalletPage());
      await tester.pumpAndSettle();
      expect(find.text('No local wallet backups found'), findsOneWidget);

      rpc.listError = StateError('no backend');
      await pumpModern(tester, const RestoreWalletPage(key: ValueKey('again')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to load local wallet backups'), findsOneWidget);
    });
  });

  group('edit wallet', () {
    Widget host(ValueChanged<EditWalletResult?> onDone, {String? blocked, bool confirm = true}) => Builder(
      builder: (context) => TextButton(
        onPressed: () async => onDone(
          await showEditWalletDialog(
            context,
            currentName: 'Savings',
            gradient: WalletGradient.fromWalletId('w1'),
            onChangePicture: () async => _pixel,
            onConfirmDelete: (_) async => confirm,
            deleteBlockedReason: blocked,
          ),
        ),
        child: const Text('open'),
      ),
    );

    pictures(
      'edit_wallet',
      () => host((_) {}, blocked: 'A sidechain still uses this wallet.'),
      (tester) => tapText(tester, 'open'),
    );

    testWidgets('saves the name and the picture', (tester) async {
      EditWalletResult? result;
      await pumpModern(tester, host((r) => result = r));
      await tapText(tester, 'open');
      expect(tester.widget<ModernRow>(find.widgetWithText(ModernRow, 'Remove Picture')).onTap, isNull);
      await tapText(tester, 'Change Picture');
      expect(tester.widget<ModernRow>(find.widgetWithText(ModernRow, 'Remove Picture')).onTap, isNotNull);
      await tester.enterText(find.byType(EditableText), ' Coffee ');
      await tapText(tester, 'Save');
      expect((result!.name, result!.picture), ('Coffee', _pixel));
    });

    testWidgets('an empty name saves nothing, and a refused delete stays', (tester) async {
      EditWalletResult? result;
      await pumpModern(tester, host((r) => result = r, confirm: false));
      await tapText(tester, 'open');
      await tester.enterText(find.byType(EditableText), '  ');
      await tester.pump();
      expect(_enabled(tester, 'Save'), isFalse);
      await tapText(tester, 'Delete Wallet');
      expect(find.text('Edit Wallet'), findsOneWidget);
      expect(result, isNull);
    });
  });

  group('data directory', () {
    pictures('datadir', () => const DataDirSetupPage(network: BitcoinNetwork.BITCOIN_NETWORK_MAINNET));

    testWidgets('Continue waits for a folder', (tester) async {
      await pumpModern(tester, const DataDirSetupPage(network: BitcoinNetwork.BITCOIN_NETWORK_MAINNET));
      expect(find.text('No directory selected'), findsOneWidget);
      expect(_enabled(tester, 'Continue'), isFalse);
    });

    testWidgets('a second Continue tap during the save saves one time', (tester) async {
      final conf = _DataConf();
      GetIt.I.registerSingleton<BitcoinConfProvider>(conf);
      final previous = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _Picker();
      addTearDown(() => FilePickerPlatform.instance = previous);
      await pumpModern(tester, const DataDirSetupPage(network: BitcoinNetwork.BITCOIN_NETWORK_MAINNET));
      await tester.tap(find.text('Data Directory'));
      for (var i = 0; i < 100 && !_enabled(tester, 'Continue'); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      expect(_enabled(tester, 'Continue'), isTrue);

      await tester.tap(_button('Continue'));
      await tester.pump();
      await tester.tap(
        find.byWidgetPredicate((w) => w is ModernButton && w.label == 'Continue'),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(conf.saves, 1);
      conf.commit.completeError(Exception('the disk is full'));
      await tester.pumpAndSettle();
      expect(find.textContaining('the disk is full'), findsOneWidget);
    });
  });

  group('place picture', () {
    Widget host(File file, ValueChanged<Uint8List?> onDone) => Builder(
      builder: (context) => TextButton(
        onPressed: () async => onDone(await showPlacePictureDialog(context, file)),
        child: const Text('open'),
      ),
    );

    Future<void> openPicture(WidgetTester tester, File file, ValueChanged<Uint8List?> onDone) async {
      await pumpModern(tester, host(file, onDone));
      await tapText(tester, 'open');
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
    }

    testWidgets('gives the picture in the round window', (tester) async {
      Uint8List? picture;
      await openPicture(tester, File('assets/pngs/meltcastdiagram.png'), (p) => picture = p);
      expect(find.text('Drag the picture. Scroll to zoom.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await modernShot('sail_place_picture');
      await tester.runAsync(() async => tester.widget<ModernButton>(_button('Use the Picture')).onPressed!());
      await tester.pumpAndSettle();
      expect(picture, isNotEmpty);
    });

    testWidgets('a file that is no picture shows an error', (tester) async {
      await openPicture(tester, File('pubspec.yaml'), (_) {});
      expect(find.text('That file is not a picture this app can read.'), findsOneWidget);
      expect(_enabled(tester, 'Use the Picture'), isFalse);
    });
  });
}

final _pixel = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);
