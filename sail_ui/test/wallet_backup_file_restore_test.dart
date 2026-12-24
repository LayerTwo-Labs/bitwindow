import 'dart:io';

import 'package:connectrpc/connect.dart' show Code;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

class _WalletApi extends Fake implements WalletAPI {
  bool encrypted = false;
  String? refusal;
  String? rightPassword;
  final List<String> restores = [];

  @override
  Future<ValidateBackupResponse> validateBackup(List<int> backupData, String filename) async =>
      ValidateBackupResponse(valid: true, encrypted: encrypted);

  @override
  Future<void> restoreBackup(List<int> backupData, String filename, {String password = ''}) async {
    restores.add(password);
    if (refusal != null) {
      throw WalletException(refusal!);
    }
    if (rightPassword != null && password != rightPassword) {
      throw WalletException('incorrect password', code: Code.unauthenticated);
    }
  }
}

class _Api extends Fake implements BitwindowRPC {
  @override
  final _WalletApi wallet = _WalletApi();
}

class _OrchestratorWallet extends Fake implements OrchestratorWalletRPC {
  @override
  Future<wmpb.ListWalletBackupsResponse> listWalletBackups() async => wmpb.ListWalletBackupsResponse();
}

class _Orchestrator extends Fake implements OrchestratorRPC {
  @override
  final OrchestratorWalletRPC wallet = _OrchestratorWallet();
}

class _WalletReader extends ChangeNotifier implements WalletReaderProvider {
  _WalletReader({required this.hasNoWallet});

  @override
  final bool hasNoWallet;

  int reloads = 0;

  @override
  Future<void> init() async => reloads++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WalletWriter extends Fake implements WalletWriterProvider {
  _WalletWriter(this.bitwindowAppDir);

  @override
  final Directory bitwindowAppDir;
}

class _Binaries extends Fake implements BinaryProvider {
  final List<String> stopped = [];

  @override
  Future<void> stop(Binary binary, {bool skipDownstream = false}) async => stopped.add(binary.name);
}

final class _PickedFile extends PlatformFile {
  _PickedFile(this.file);

  final File file;

  @override
  String get name => file.uri.pathSegments.last;

  @override
  String? get path => file.path;

  @override
  Uri get uri => file.uri;

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => file.lengthSync();

  @override
  Future<int?> length() => file.length();

  @override
  Future<Uint8List> readAsBytes() => file.readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() => throw UnimplementedError();
}

class _Picker extends FilePickerPlatform {
  _Picker(this.file);

  final File file;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => _PickedFile(file);
}

File _backupFile() {
  final dir = Directory.systemTemp.createTempSync('restore_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  return File('${dir.path}/backup.zip')..writeAsBytesSync([1, 2, 3]);
}

void main() {
  late _Api api;

  setUp(() async {
    await GetIt.I.reset();
    api = _Api();
    GetIt.I.registerSingleton<BitwindowRPC>(api);
    GetIt.I.registerSingleton<Logger>(Logger(level: Level.off));
  });

  tearDown(() => GetIt.I.reset());

  group('restoreWalletBackupFile', () {
    test('writes the backup when the install has no wallet', () async {
      GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader(hasNoWallet: true));

      expect(await restoreWalletBackupFile(_backupFile()), BackupFileRestore.replaced);
      expect(api.wallet.restores, ['']);
    });

    test('adds the wallets when the install has a wallet', () async {
      final reader = _WalletReader(hasNoWallet: false);
      GetIt.I.registerSingleton<WalletReaderProvider>(reader);

      expect(await restoreWalletBackupFile(_backupFile()), BackupFileRestore.added);
      expect(api.wallet.restores, ['']);
      expect(reader.reloads, 1);
    });

    test('sends the password of an encrypted backup', () async {
      GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader(hasNoWallet: false));
      api.wallet.encrypted = true;
      String? asked;

      final result = await restoreWalletBackupFile(
        _backupFile(),
        askPassword: (filename, _) async {
          asked = filename;
          return 'backup horse';
        },
      );

      expect(result, BackupFileRestore.added);
      expect(asked, 'backup.zip');
      expect(api.wallet.restores, ['backup horse']);
    });

    test('asks again with the error after a wrong password', () async {
      GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader(hasNoWallet: false));
      api.wallet
        ..encrypted = true
        ..rightPassword = 'right horse';
      final answers = ['wrong horse', 'right horse'];
      final errors = <String?>[];

      final result = await restoreWalletBackupFile(
        _backupFile(),
        askPassword: (_, error) async {
          errors.add(error);
          return answers.removeAt(0);
        },
      );

      expect(result, BackupFileRestore.added);
      expect(errors, [null, wrongBackupPassword]);
      expect(api.wallet.restores, ['wrong horse', 'right horse']);
    });

    test('gives other refusals of an encrypted backup to the caller', () async {
      GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader(hasNoWallet: false));
      api.wallet
        ..encrypted = true
        ..refusal = 'every wallet of the backup is here already';

      await expectLater(
        restoreWalletBackupFile(_backupFile(), askPassword: (_, _) async => 'pw'),
        throwsA(isA<WalletException>()),
      );
      expect(api.wallet.restores, ['pw']);
    });

    test('restores nothing when the user gives no password', () async {
      GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader(hasNoWallet: false));
      api.wallet.encrypted = true;

      final result = await restoreWalletBackupFile(_backupFile(), askPassword: (_, _) async => null);

      expect(result, BackupFileRestore.cancelled);
      expect(api.wallet.restores, isEmpty);
    });
  });

  Future<void> openAndRestore(WidgetTester tester, Size size, {bool hasNoWallet = false}) async {
    GetIt.I.registerSingleton<OrchestratorRPC>(_Orchestrator());
    GetIt.I.registerSingleton<WalletReaderProvider>(_WalletReader(hasNoWallet: hasNoWallet));
    final file = await tester.runAsync(() async => _backupFile());
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _Picker(file!);
    addTearDown(() => FilePickerPlatform.instance = previous);
    SailStyleValues.phoneLayoutOverride = false;
    addTearDown(() => SailStyleValues.phoneLayoutOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => SailTheme(
          data: SailThemeData.lightTheme(SailColorScheme.orange, true, SailFontValues.inter),
          child: child!,
        ),
        home: const WalletBackupRestoreOptions(showScaffold: true),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Click to choose backup file...'));
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Restore selected backup'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  List<String> stepNames(WidgetTester tester) =>
      tester.widgetList<ProgressStepTile>(find.byType(ProgressStepTile)).map((t) => t.name).toList();

  group('Restore from backup into an empty install', () {
    for (final size in const [Size(1200, 800), Size(1024, 700)]) {
      testWidgets('leaves the restart to the backend at ${size.width.toInt()}', (tester) async {
        final appDir = (await tester.runAsync(() async => Directory.systemTemp.createTempSync('restore_empty')))!;
        addTearDown(() => appDir.deleteSync(recursive: true));
        GetIt.I.registerSingleton<WalletWriterProvider>(_WalletWriter(appDir));
        final binaries = _Binaries();
        GetIt.I.registerSingleton<BinaryProvider>(binaries);

        await openAndRestore(tester, size, hasNoWallet: true);

        expect(api.wallet.restores, ['']);
        expect(binaries.stopped, isEmpty);
        expect(stepNames(tester), ['Validating backup file', 'Restoring wallet files', 'Restore complete']);
        expect(
          tester.widgetList<ProgressStepTile>(find.byType(ProgressStepTile)).every((t) => t.isCompleted),
          isTrue,
        );
        expect(find.text('Wallet restored successfully!'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Restore from backup with a wallet in the install', () {
    for (final size in const [Size(1200, 800), Size(1024, 700)]) {
      testWidgets('adds the wallets of the backup at ${size.width.toInt()}', (tester) async {
        await openAndRestore(tester, size);

        expect(api.wallet.restores, ['']);
        expect(stepNames(tester), ['Validating backup file', 'Adding the wallets of the backup', 'Restore complete']);
        expect(
          tester.widgetList<ProgressStepTile>(find.byType(ProgressStepTile)).every((t) => t.isCompleted),
          isTrue,
        );
        expect(find.text('Restored the backup. Your other wallets stay.'), findsOneWidget);
        expect(find.textContaining('Previous wallet backed up to'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('asks again in the dialog after a wrong password', (tester) async {
      api.wallet
        ..encrypted = true
        ..rightPassword = 'right horse';
      await openAndRestore(tester, const Size(1024, 700));

      Finder restoreButton() => find.descendant(
        of: find.byType(Dialog),
        matching: find.byWidgetPredicate((w) => w is SailButton && w.label == 'Restore'),
      );
      expect(find.text('Encrypted wallet backup'), findsOneWidget);
      expect(tester.widget<SailButton>(restoreButton()).disabled, isTrue);

      await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), 'wrong horse');
      await tester.pump();
      expect(tester.widget<SailButton>(restoreButton()).disabled, isFalse);
      await tester.tap(restoreButton());
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Encrypted wallet backup'), findsOneWidget);
      expect(find.text(wrongBackupPassword), findsOneWidget);
      expect(find.textContaining('Restore failed'), findsNothing);

      await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), 'right horse');
      await tester.pump();
      await tester.tap(restoreButton());
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(api.wallet.restores, ['wrong horse', 'right horse']);
      expect(find.text('Restored the backup. Your other wallets stay.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the refusal on the step that failed', (tester) async {
      api.wallet.refusal = 'every wallet of the backup is here already';
      await openAndRestore(tester, const Size(1024, 700));

      final failed = tester.widget<ProgressStepTile>(
        find.byWidgetPredicate((w) => w is ProgressStepTile && w.name == 'Adding the wallets of the backup'),
      );
      expect(failed.isFailed, isTrue);
      expect(find.text('Restore failed: every wallet of the backup is here already'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is SailButton && w.label == 'Close'), findsOneWidget);
    });
  });
}
