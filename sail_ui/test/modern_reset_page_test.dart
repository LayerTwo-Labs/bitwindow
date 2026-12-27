import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/orchestrator/v1/orchestrator.pb.dart' as orch_pb;

import 'modern_harness.dart';

const _paths = ['/data/node/blocks/index.log', '/data/node/debug.log', '/data/wallet/wallet.dat'];

class _Orchestrator extends OrchestratorRPC {
  _Orchestrator() : super(host: '127.0.0.1', port: 1);

  List<String> paths = _paths;
  bool hasWallet = false;
  String? gatherError;
  int deletes = 0;
  StreamController<orch_pb.DeleteFilesResponse>? events;

  @override
  Future<orch_pb.GatherFilesToDeleteResponse> gatherFilesToDelete(List<orch_pb.SingleDeletion> items) async {
    if (gatherError case final error?) {
      throw error;
    }
    return orch_pb.GatherFilesToDeleteResponse(
      files: [
        for (final path in paths)
          orch_pb.ResetFileInfo(
            path: path,
            deletionType: hasWallet && path.endsWith('.dat')
                ? orch_pb.DeletionType.DELETION_TYPE_WALLET
                : orch_pb.DeletionType.DELETION_TYPE_LOGS,
          ),
      ],
    );
  }

  @override
  Stream<orch_pb.DeleteFilesResponse> deleteFiles(
    List<orch_pb.SingleDeletion> items, {
    List<String> except = const [],
  }) {
    deletes++;
    return (events = StreamController()).stream;
  }
}

void main() {
  late _Orchestrator orchestrator;

  setUpAll(loadModernFonts);
  setUp(() => GetIt.I.registerSingleton<OrchestratorRPC>(orchestrator = _Orchestrator()));
  tearDown(() => GetIt.I.reset());

  Widget page() => ResetConfirmationPage(
    request: const [],
    appDir: Directory.systemTemp,
    binaryProvider: BinaryProvider.test(appDir: Directory.systemTemp, binaries: [BitcoinCore()]),
    log: Logger(level: Level.off),
  );

  Future<void> settle(WidgetTester tester) async {
    // The file tree looks at the disk one time for each path.
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> report(WidgetTester tester, String path, {String error = ''}) async {
    orchestrator.events!.add(orch_pb.DeleteFilesResponse(path: path, error: error));
    await tester.pump();
    await tester.pump();
  }

  for (final MapEntry(key: window, value: (:size, :phone, :dark)) in modernWindows.entries) {
    testWidgets('Confirm Deletion on $window', (tester) async {
      await pumpModern(tester, page(), size: size, phone: phone, dark: dark);
      await settle(tester);
      await modernShot('reset-page-$window');
      expect(tester.takeException(), isNull);
      expect(find.text('Confirm Deletion'), findsOneWidget);
      expect(find.text('The following 3 items will be deleted:'), findsOneWidget);
      expect(find.textContaining('wallet.dat'), findsOneWidget);
      expect(find.textContaining('debug.log'), findsOneWidget);
      expect(find.text('└── /'), findsOneWidget, reason: 'the root shows one slash');
      expect(find.text('Cancel'), findsOneWidget);
    });
  }

  testWidgets('a wallet is reset, not deleted', (tester) async {
    orchestrator.hasWallet = true;
    await pumpModern(tester, page());
    await settle(tester);
    expect(find.text('The following 3 items will be deleted or moved:'), findsOneWidget);
    expect(find.text('Reset 3 Items'), findsOneWidget);
  });

  testWidgets('a deletion locks the page, shows each result and ends', (tester) async {
    bool? result;
    await pumpModern(
      tester,
      Builder(
        builder: (context) => ModernLink(
          'open',
          onTap: () async => result = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => page())),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await settle(tester);
    await tester.tap(find.text('Delete 3 Items'));
    await tester.pump();
    expect(find.text('Stopping binaries...'), findsOneWidget);
    await report(tester, _paths[0]);
    await report(tester, _paths[1], error: 'in use');
    await tester.pump(const Duration(milliseconds: 300));
    await modernShot('reset-page-run');
    expect(find.text('Deleting: 2 / 3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('modern_step_back')), warnIfMissed: false);
    await tester.tap(find.text('Cancel'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ResetConfirmationPage), findsOneWidget);
    expect(orchestrator.deletes, 1);

    await report(tester, _paths[2]);
    unawaited(orchestrator.events!.close());
    await tester.pump();
    await tester.pump();
    await modernShot('reset-page-partial');
    expect(find.text('Reset Partially Complete'), findsOneWidget);
    expect(find.text('Deleted 2 items, 1 failed'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ResetConfirmationPage), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('a clean deletion shows the check', (tester) async {
    await pumpModern(tester, page());
    await settle(tester);
    await tester.tap(find.text('Delete 3 Items'));
    await tester.pump();
    for (final path in _paths) {
      await report(tester, path);
    }
    unawaited(orchestrator.events!.close());
    await tester.pump();
    await tester.pump();
    await modernShot('reset-page-done');
    expect(find.text('Reset Complete'), findsOneWidget);
    expect(find.byType(ModernDoneMark), findsOneWidget);
  });

  testWidgets('an empty list and a gather error leave no delete button', (tester) async {
    orchestrator.paths = [];
    await pumpModern(tester, page());
    await settle(tester);
    expect(find.text('Nothing to delete.'), findsOneWidget);
    expect(find.byType(ModernButton), findsNothing);

    orchestrator.gatherError = 'offline';
    await pumpModern(tester, KeyedSubtree(key: UniqueKey(), child: page()));
    await settle(tester);
    await modernShot('reset-page-error');
    expect(find.text('Could not compute reset preview: offline'), findsOneWidget);
    expect(find.byType(ModernButton), findsNothing);
  });
}
