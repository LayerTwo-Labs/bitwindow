import 'dart:convert';
import 'dart:io';

import 'package:bitwindow/pages/wallet/bitdrive_page.dart';
import 'package:bitwindow/providers/bitdrive_provider.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/share_file.dart';

import 'fake_file_picker.dart';
import 'mocks/api_mock.dart';
import 'modern_harness.dart';
import 'modern_page.dart';
import 'modern_panel_host.dart';
import 'test_utils.dart';

class _Drive extends MockBitDriveAPI {
  final stored = <({String text, String? name, bool encrypt, int? feeRate})>[];
  List<BitDriveFile> files = [
    BitDriveFile(
      txid: '77d0${'0' * 56}a9e4',
      filename: 'note.txt',
      fileType: 'txt',
      sizeBytes: Int64(1229),
      createdAt: Timestamp.fromDateTime(DateTime.now()),
    ),
    BitDriveFile(
      txid: '3f9a${'0' * 56}21bc',
      filename: 'keys.zip',
      fileType: 'zip',
      encrypted: true,
      sizeBytes: Int64(49152),
      createdAt: Timestamp.fromDateTime(DateTime(2026, 12, 12, 9)),
    ),
  ];
  String? failure;
  int downloads = 0;
  int opened = 0;

  void _check() {
    if (failure case final failure?) {
      throw failure;
    }
  }

  @override
  Future<StoreFileResponse> storeFile({
    required List<int> content,
    String? filename,
    String? mimeType,
    bool encrypt = false,
    int? feeSatPerVbyte,
  }) async {
    _check();
    stored.add((text: utf8.decode(content), name: filename, encrypt: encrypt, feeRate: feeSatPerVbyte));
    return StoreFileResponse();
  }

  @override
  Future<ScanForFilesResponse> scanForFiles() async {
    _check();
    return ScanForFilesResponse(
      pendingFiles: [PendingFile(txid: 'c' * 64, filename: 'picture.png', fileType: 'png')],
    );
  }

  @override
  Future<DownloadPendingFilesResponse> downloadPendingFiles() async {
    downloads++;
    return DownloadPendingFilesResponse(downloadedCount: 1);
  }

  @override
  Future<List<BitDriveFile>> listFiles() async => [...files];

  @override
  Future<void> openBitdriveDir() async {
    _check();
    opened++;
  }
}

class _Api extends MockAPI {
  _Api() : super(binaryType: BinaryType.BINARY_TYPE_BITWINDOWD);

  final drive = _Drive();

  @override
  BitDriveAPI get bitdrive => drive;
}

class _Blocks extends FakeBlockchain {
  @override
  SyncProvider get syncProvider => GetIt.I.get<SyncProvider>();
}

void main() {
  late _Drive drive;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    final api = _Api();
    drive = api.drive;
    GetIt.I
      ..unregister<BitwindowRPC>()
      ..registerSingleton<BitwindowRPC>(api)
      ..unregister<BlockchainProvider>()
      ..registerSingleton<BlockchainProvider>(_Blocks());
    GetIt.I.registerSingleton<BitDriveProvider>(BitDriveProvider());
  });

  tearDown(() => BitDriveViewModel.share = shareFile);

  Finder action(String label) => find.widgetWithText(ModernAction, label);
  Finder main_(String label) => find.widgetWithText(ModernButton, label);
  Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));

  Future<void> show(WidgetTester tester, {Size size = modernDesktop, bool phone = false, bool dark = false}) async {
    await pumpModernPage(tester, const BitDriveTab(), size: size, phone: phone, dark: dark);
    await settleModern(tester);
  }

  testWidgets('the page stores a text with its fee rate and encryption', (tester) async {
    await show(tester);
    await tapModern(tester, action('Store'));
    final store = main_('Store on eCash');
    expect(tester.widget<ModernButton>(store).onPressed, isNull);

    await tester.enterText(field('bitdrive_text'), 'hello');
    await tester.enterText(field('bitdrive_fee_rate'), '0');
    await settleModern(tester);
    expect(tester.widget<ModernButton>(store).onPressed, isNull);
    await tester.enterText(field('bitdrive_fee_rate'), '3');
    await settleModern(tester);
    await tapModern(tester, find.bySemanticsLabel('Raise the Fee Rate').first);
    await tapModern(tester, find.text('Encrypt'));

    drive.failure = 'not enough coins';
    await tapModern(tester, store);
    expect(find.textContaining('not enough coins'), findsOneWidget);
    expect(drive.stored, isEmpty);

    drive.failure = null;
    await tapModern(tester, store);
    expect(drive.stored, [(text: 'hello', name: 'text.txt', encrypt: false, feeRate: 4)]);
    expect(find.text('hello'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the File tab stores the chosen file, not the text', (tester) async {
    final dir = Directory.systemTemp.createTempSync('modern-bitdrive-');
    addTearDown(() => dir.deleteSync(recursive: true));
    FakeFilePicker.install().pick = File('${dir.path}/plan.md')..writeAsStringSync('a plan');
    await show(tester);
    await tapModern(tester, action('Store'));
    await tester.enterText(field('bitdrive_text'), 'hello');
    await tapModern(tester, find.byKey(const ValueKey('pill_File')));
    final store = main_('Store on eCash');
    expect(tester.widget<ModernButton>(store).onPressed, isNull);

    await tapFile(tester, find.byKey(const ValueKey('bitdrive_choose')), find.text('plan.md'));
    await modernShot('bitdrive_file');
    await tapModern(tester, store);
    expect(drive.stored.single, (text: 'a plan', name: 'plan.md', encrypt: true, feeRate: 1));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('an oversize text shows the size error', (tester) async {
    await show(tester);
    await tapModern(tester, action('Store'));
    await tester.enterText(field('bitdrive_text'), 'a' * (BitDriveProvider.maxContentBytes + 1));
    await settleModern(tester);
    expect(find.text(BitDriveProvider.textSizeError), findsOneWidget);
    expect(tester.widget<ModernButton>(main_('Store on eCash')).onPressed, isNull);
  });

  testWidgets('a scan shows the files to download, and its error', (tester) async {
    await show(tester);
    expect(tester.widget<ModernAction>(action('Download All')).onTap, isNull);
    final before = drive.downloads;
    await tapModern(tester, action('Scan'));
    expect(find.text('picture.png'), findsOneWidget);
    await modernShot('bitdrive_pending');

    await tapModern(tester, find.text('Download'));
    expect(drive.downloads, before + 1);
    expect(find.text('picture.png'), findsNothing);

    drive.failure = 'no peers';
    await tapModern(tester, action('Scan'));
    expect(find.text('No peers'), findsOneWidget);
  });

  testWidgets('a file opens its details', (tester) async {
    await show(tester);
    await tapModern(tester, find.text('keys.zip'));
    expect(find.text('3f9a…21bc'), findsOneWidget);
    expect(find.text('Yes'), findsOneWidget);
    await modernShot('bitdrive_details');
    await tapModern(tester, main_('Open Folder'));
    expect(drive.opened, 1);
  });

  testWidgets('the next open of the folder clears the error of the last one', (tester) async {
    await show(tester);
    drive.failure = 'no such folder';
    await tapModern(tester, action('Open Folder'));
    expect(find.textContaining('no such folder'), findsOneWidget);

    drive.failure = null;
    await tapModern(tester, action('Open Folder'));
    expect(find.textContaining('no such folder'), findsNothing);
  });

  testWidgets('a phone shares a file, and shows why it could not', (tester) async {
    final shared = <String>[];
    BitDriveViewModel.share = (path) async => shared.add(path);
    await show(tester, size: const Size(390, 844), phone: true);
    expect(action('Open Folder'), findsNothing);
    await tapModern(tester, find.text('note.txt'));
    await tapModern(tester, main_('Share'));
    expect(shared, ['/tmp/mock-bitdrive/note.txt']);

    BitDriveViewModel.share = (path) async => throw const ShareFileException('no app can take this file');
    await tapModern(tester, main_('Share'));
    expect(find.textContaining('no app can take this file'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('an empty page says so', (tester) async {
    drive.files = [];
    await show(tester);
    expect(find.text('No files downloaded yet'), findsOneWidget);
  });

  for (final MapEntry(key: name, value: look) in modernLooks.entries) {
    testWidgets('the page fits $name', (tester) async {
      await show(tester, size: look.size, phone: look.phone, dark: look.dark);
      await modernShot('bitdrive_${name}_list');
      await tapModern(tester, action('Store'));
      await modernShot('bitdrive_$name');
      expect(tester.takeException(), isNull);
    });
  }
}
