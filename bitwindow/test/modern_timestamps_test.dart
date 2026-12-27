import 'dart:io';

import 'package:bitwindow/providers/timestamp_provider.dart';
import 'package:bitwindow/widgets/modern_timestamps.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

import 'fake_file_picker.dart';
import 'modern_harness.dart';
import 'modern_page.dart';
import 'modern_panel_host.dart';
import 'test_utils.dart';

final _hash = '9f86${'0' * 56}0a08';
final _txid = '77d0${'0' * 56}a9e4';

FileTimestamp _timestamp(int id, String name, String status, {int? block, DateTime? at, int confirmations = 0}) =>
    FileTimestamp(
      id: Int64(id),
      filename: name,
      fileHash: _hash,
      status: status,
      txid: block == null ? null : _txid,
      blockHeight: block == null ? null : Int64(block),
      confirmations: confirmations,
      confirmedAt: at == null ? null : Timestamp.fromDateTime(at),
    );

class _Timestamps extends ChangeNotifier implements TimestampProvider {
  @override
  List<FileTimestamp> timestamps = [
    _timestamp(1, 'contract.pdf', 'pending'),
    _timestamp(2, 'photo.jpg', 'confirmed', block: 902118, at: DateTime.now(), confirmations: 6),
    _timestamp(3, 'report.docx', 'confirming', block: 901004, at: DateTime(2026, 12, 12, 9), confirmations: 2),
    _timestamp(4, 'broken.zip', 'failed'),
  ];

  @override
  String? modelError;

  final sent = <String>[];

  @override
  Future<void> fetch() async {}

  @override
  Future<FileTimestamp?> timestampFile(String filename, List<int> fileData) async {
    sent.add(filename);
    if (modelError != null) {
      return null;
    }
    final created = _timestamp(9, filename, 'pending');
    timestamps = [created, ...timestamps];
    notifyListeners();
    return created;
  }

  @override
  Future<VerifyTimestampResponse> verifyFile(List<int> fileData, String filename) async {
    if (filename.startsWith('unknown')) {
      throw 'no timestamp found for this file';
    }
    return VerifyTimestampResponse(
      timestamp: _timestamp(2, filename, 'confirmed', block: 902118, at: DateTime(2026, 12, 1, 9, 12)),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Timestamps timestamps;
  late Directory dir;

  setUpAll(loadBundledFonts);

  setUp(() async {
    final node = await registerModernFakes();
    addTearDown(node.sync.dispose);
    timestamps = _Timestamps();
    GetIt.I.registerSingleton<TimestampProvider>(timestamps);
    dir = Directory.systemTemp.createTempSync('modern-timestamps-');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  Finder row(int id) => find.byKey(ValueKey('timestamp_$id'));

  testWidgets('a row opens the timestamp beside the list', (tester) async {
    await pumpModernPage(tester, const TimestampsView());
    expect(tester.widget<ModernRow>(row(1)).accent, isTrue);
    expect(tester.widget<ModernRow>(row(1)).subtitle, 'Waits for a block');
    expect(tester.widget<ModernRow>(row(2)).subtitle, 'Block 902 118 · Today');
    expect(tester.widget<ModernRow>(row(3)).subtitle, startsWith('Confirming (2) · Block 901 004'));
    expect(tester.widget<ModernRow>(row(4)).subtitle, 'Failed');

    await tapModern(tester, row(2));
    expect(find.text('Timestamped'), findsOneWidget);
    expect(find.text('9f86…0a08'), findsOneWidget);
    expect(find.text('77d0…a9e4'), findsOneWidget);
    expect(find.text('View in Explorer'), findsOneWidget);

    await tapModern(tester, row(1));
    expect(find.text('View in Explorer'), findsNothing);
    expect(find.text('Confirmations'), findsNothing);
  });

  testWidgets('the page timestamps a file and opens it', (tester) async {
    final picker = FakeFilePicker.install()..pick = File('${dir.path}/proof.txt');
    picker.pick!.writeAsStringSync('proof');
    await pumpModernPage(tester, const TimestampsView());
    await tapModern(tester, find.widgetWithText(ModernAction, 'Timestamp File'));
    expect(tester.widget<ModernButton>(find.widgetWithText(ModernButton, 'Timestamp File')).onPressed, isNull);
    await modernShot('timestamps_create');

    await tapFile(tester, find.byKey(const ValueKey('timestamp_choose')), find.text('proof.txt'));
    expect(find.text('proof.txt'), findsOneWidget);

    timestamps.modelError = 'not enough coins';
    await tapFile(tester, find.widgetWithText(ModernButton, 'Timestamp File'), find.text('Not enough coins'));
    expect(find.text('Not enough coins'), findsWidgets);

    timestamps.modelError = null;
    await tapFile(tester, find.widgetWithText(ModernButton, 'Timestamp File'), row(9));
    expect(timestamps.sent, ['proof.txt', 'proof.txt']);
    expect(find.byKey(const ValueKey('timestamp_panel')), findsOneWidget);
    expect(row(9), findsOneWidget);
  });

  testWidgets('the page verifies a file, and shows why it could not', (tester) async {
    final picker = FakeFilePicker.install()..pick = File('${dir.path}/proof.txt');
    picker.pick!.writeAsStringSync('proof');
    await pumpModernPage(tester, const TimestampsView());
    await tapModern(tester, find.widgetWithText(ModernAction, 'Verify File'));
    await tapFile(tester, find.text('Choose File'), find.textContaining('Timestamped Dec 1'));
    expect(find.textContaining('Timestamped Dec 1'), findsOneWidget);
    expect(find.text('902 118'), findsOneWidget);
    await modernShot('timestamps_verify');

    picker.pick = File('${dir.path}/unknown.txt')..writeAsStringSync('unknown');
    await tapFile(tester, find.text('Choose File'), find.text('No timestamp found for this file'));
    expect(find.text('No timestamp found for this file'), findsOneWidget);
    expect(find.text('902 118'), findsNothing);
  });

  testWidgets('search selects the rows, and an empty list says so', (tester) async {
    await pumpModernPage(tester, const TimestampsView());
    await tapModern(tester, find.byKey(const ValueKey('tool_search')));
    await tester.enterText(find.byType(TextField), 'photo');
    await settleModern(tester);
    expect(row(2), findsOneWidget);
    expect(row(1), findsNothing);
    await tester.enterText(find.byType(TextField), 'nothing');
    await settleModern(tester);
    expect(find.text('No timestamps match'), findsOneWidget);

    await tapModern(tester, find.byKey(const ValueKey('tool_search')));
    timestamps
      ..timestamps = []
      ..modelError = 'no connection';
    timestamps.notifyListeners();
    await settleModern(tester);
    expect(find.text('No Timestamps Yet'), findsNothing);
    expect(find.text('No connection'), findsOneWidget);
  });

  for (final MapEntry(key: name, value: look) in modernLooks.entries) {
    testWidgets('the page fits $name', (tester) async {
      await pumpModernPage(tester, const TimestampsView(), size: look.size, phone: look.phone, dark: look.dark);
      await settleModern(tester);
      await modernShot('timestamps_${name}_list');
      await tapModern(tester, row(2));
      await modernShot('timestamps_$name');
      expect(tester.takeException(), isNull);
    });
  }
}
