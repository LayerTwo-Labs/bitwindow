import 'package:bitwindow/providers/regtest_scripts_provider.dart';
import 'package:bitwindow/widgets/modern_regtest_scripts.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'modern_harness.dart';
import 'modern_tool_harness.dart';
import 'test_utils.dart';

class _Scripts extends ChangeNotifier implements RegtestScriptsProvider {
  final List<RegtestScript> runs = [];
  int cancels = 0;

  @override
  List<RegtestLogLine> log = [];

  @override
  RegtestScript? running;

  @override
  bool get busy => running != null;

  @override
  bool cancelling = false;

  @override
  double progress = 0;

  @override
  Map<RegtestScript, ScriptStatus> status = {for (final s in RegtestScript.values) s: ScriptStatus.idle};

  @override
  Future<void> run(RegtestScript script) async => runs.add(script);

  @override
  void cancel() => cancels++;

  void start(RegtestScript script) {
    running = script;
    status[script] = ScriptStatus.running;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Scripts scripts;

  setUp(() async {
    await registerTestDependencies();
    scripts = _Scripts();
    if (GetIt.I.isRegistered<RegtestScriptsProvider>()) {
      GetIt.I.unregister<RegtestScriptsProvider>();
    }
    GetIt.I.registerSingleton<RegtestScriptsProvider>(scripts);
  });

  Finder row(RegtestScript script) => find.byKey(ValueKey('script_${script.name}'));

  for (final MapEntry(key: name, value: (size, phone, dark)) in modernSizes.entries) {
    testWidgets('the scripts fit $name', (tester) async {
      await loadBundledFonts();
      scripts
        ..log = [
          RegtestLogLine(DateTime(2026, 1, 1, 9, 12, 4), 'Hop 1 of 3'),
          RegtestLogLine(DateTime(2026, 1, 1, 9, 12, 14), 'Mined block 222'),
          RegtestLogLine(
            DateTime(2026, 1, 1, 9, 12, 15),
            'The enforcer did not answer: connection refused at 127.0.0.1:50051',
            error: true,
          ),
        ]
        ..status[RegtestScript.mine5000] = ScriptStatus.done
        ..status[RegtestScript.bitDrive] = ScriptStatus.failed
        ..start(RegtestScript.deniability);
      await pumpTool(tester, const ModernRegtestScripts(), size: size, phone: phone, dark: dark);
      expect(tester.takeException(), isNull);
      await modernShot('regtest-$name');
    });
  }

  testWidgets('a tap runs the script of the open tab', (tester) async {
    await pumpTool(tester, const ModernRegtestScripts());
    expect(find.text('Run a script to see its steps here.'), findsOneWidget);
    expect(find.textContaining('Turn on the switch'), findsOneWidget);
    expect(row(RegtestScript.activateThunder), findsNothing);
    await tapTool(tester, row(RegtestScript.mine5000));
    await tapTool(tester, find.byKey(const ValueKey('pill_Thunder')));
    expect(find.text('Thunder Scripts'), findsOneWidget);
    await tapTool(tester, row(RegtestScript.activateThunder));
    expect(scripts.runs, [RegtestScript.mine5000, RegtestScript.activateThunder]);
  });

  testWidgets('a reset asks first', (tester) async {
    await pumpTool(tester, const ModernRegtestScripts());
    await tapTool(tester, row(RegtestScript.resetEnvironment));
    expect(find.text('Reset the Regtest Environment?'), findsOneWidget);
    expect(scripts.runs, isEmpty);
    await tapTool(tester, find.byKey(const ValueKey('modern_panel_close')));
    expect(find.text('Reset the Regtest Environment?'), findsNothing);
    expect(scripts.runs, isEmpty);
    await tapTool(tester, row(RegtestScript.resetEnvironment));
    await tapTool(tester, find.text('Reset'));
    expect(scripts.runs, [RegtestScript.resetEnvironment]);
  });

  testWidgets('the running script shows its share and a tap cancels it', (tester) async {
    await pumpTool(tester, const ModernRegtestScripts());
    scripts
      ..progress = 0.429
      ..start(RegtestScript.mine5000);
    await tester.pump();
    expect(find.text('Running · 42%'), findsOneWidget);
    await tapTool(tester, row(RegtestScript.deniability));
    expect(scripts.runs, isEmpty);
    await tapTool(tester, row(RegtestScript.mine5000));
    expect(scripts.cancels, 1);

    scripts
      ..cancelling = true
      ..start(RegtestScript.mine5000);
    await tester.pump();
    expect(find.text('Cancelling'), findsOneWidget);
    await tapTool(tester, row(RegtestScript.mine5000));
    expect(scripts.cancels, 1);
  });

  testWidgets('a long log shows its newest line and builds lazily', (tester) async {
    scripts.log = [for (var i = 0; i < 500; i++) RegtestLogLine(DateTime(2026), 'line $i')];
    await pumpTool(tester, const ModernRegtestScripts());
    expect(find.text('line 499'), findsOneWidget);
    expect(find.text('line 0'), findsNothing);
  });
}
