import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/mocks/mocks.dart';

import 'modern_harness.dart';

const _start = [
  '[frontend]      00:15:18.501 waiting for local auth cookie',
  '[frontend]      00:15:18.504 local auth cookie loaded',
  '[orchestrator]  2026-12-26 00:15:18.505 waiting for drivechaind readiness',
  '[bitwindowd]    00:15:18.540 \x1B[31mcould not reach the enforcer\x1B[0m, next try in 5 s',
];

void main() {
  late Directory dir;
  late File file;
  late LogProvider logs;

  setUpAll(loadModernFonts);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('modern_log_test');
    file = File('${dir.path}/bitwindow.log')..writeAsStringSync('${_start.join('\n')}\n');
    GetIt.I.registerSingleton<LogProvider>(logs = LogProvider());
    GetIt.I.registerSingleton<BinaryProvider>(MockBinaryProvider());
    GetIt.I.registerSingleton<FormatterProvider>(BtcFormatter());
  });
  tearDown(() async {
    dir.deleteSync(recursive: true);
    await GetIt.I.reset();
  });

  void append(Iterable<String> lines) => file.writeAsStringSync('${lines.join('\n')}\n', mode: FileMode.append);

  void output(String message, {bool error = false, bool marker = false}) => logs.addLog(
    FullProcessLogEntry(
      timestamp: DateTime(2026, 12, 26, 9, 1),
      message: message,
      isStderr: error,
      isStartupMarker: marker,
      binaryType: BinaryType.BINARY_TYPE_BITCOIND,
    ),
  );

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1256, 900),
    bool phone = false,
    bool dark = false,
    String? path,
  }) => pumpModern(
    tester,
    QtPage(
      child: LogPage(logPath: path ?? file.path, title: 'BitWindow', binaryType: BinaryType.BINARY_TYPE_BITCOIND),
    ),
    size: size,
    phone: phone,
    dark: dark,
    shell: true,
    onBack: () async {},
  );

  double top(WidgetTester tester, String text) => tester.getTopLeft(find.textContaining(text)).dy;

  test('a line splits in its source, its time and its message', () {
    for (final (line, source, time, message) in [
      ('[frontend]      level=info msg=ready', 'frontend', '', 'level=info msg=ready'),
      ('[bitwindowd]    2026-12-26 00:15:18.540 INF ready', 'bitwindowd', '2026-12-26 00:15:18.540', 'INF ready'),
      ('\x1B[2m2026-12-26T00:15:18.540Z\x1B[0m ready', '', '2026-12-26T00:15:18.540Z', 'ready'),
      ('ready', '', '', 'ready'),
      ('[frontend]      \x1B[31mERROR failed\x1B[0m', 'frontend', '', '\x1B[31mERROR failed\x1B[0m'),
      ('\x1B[31m12:34:56 ERROR failed\x1B[0m', '', '12:34:56', '\x1B[31mERROR failed\x1B[0m'),
    ]) {
      final parsed = LogLine.parse(line);
      expect((parsed.source, parsed.time, parsed.message), (source, time, message));
    }
  });

  testWidgets('the newest line is on top, over its time and source', (tester) async {
    await show(tester);

    expect(top(tester, 'local auth cookie loaded'), lessThan(top(tester, 'waiting for local auth cookie')));
    expect(find.text('00:15:18.504  frontend'), findsOneWidget);
    final line = tester.widget<Text>(find.textContaining('could not reach the enforcer'));
    final colors = SailTheme.of(tester.element(find.byType(LogPage))).colors;
    expect([for (final span in (line.textSpan! as TextSpan).children!) span.style!.color], [colors.error, colors.text]);
    await modernShot('logs');
  });

  testWidgets('new lines show at once, and wait while the user reads older ones', (tester) async {
    append([for (var i = 0; i < 1500; i++) '[frontend]      line $i']);
    await show(tester);
    expect(find.text('line 1499', findRichText: true), findsOneWidget);
    expect(tester.widgetList(find.textContaining('line ')).length, lessThan(60), reason: 'rows build lazily');

    append(['[frontend]      a new line']);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('a new line', findRichText: true), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -600));
    await tester.pump();
    final before = top(tester, 'line 1485');
    append(['[frontend]      a later line']);
    await tester.pump(const Duration(milliseconds: 600));
    expect(top(tester, 'line 1485'), before);

    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 900));
    await tester.pump();
    expect(find.text('a later line', findRichText: true), findsOneWidget);
  });

  testWidgets('a line shows once it is complete, and a new file starts again', (tester) async {
    await show(tester);
    file.writeAsStringSync('half', mode: FileMode.append);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('half'), findsNothing);
    append([' a line']);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('half a line', findRichText: true), findsOneWidget);

    file.writeAsStringSync('fresh\n');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('fresh', findRichText: true), findsOneWidget);
    expect(find.textContaining('cookie'), findsNothing);
  });

  testWidgets('a missing file says so, until it is there', (tester) async {
    await show(tester, path: '${dir.path}/later.log');
    expect(find.text('Log file not found.'), findsOneWidget);
    expect(find.bySemanticsLabel('Open Log File'), findsOneWidget);
    await modernShot('logs-missing');

    File('${dir.path}/later.log').writeAsStringSync('here\n');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('here', findRichText: true), findsOneWidget);
  });

  testWidgets('Process Output shows errors in red and the start of a process', (tester) async {
    await show(tester);
    await tester.tap(find.text('Process Output'));
    await tester.pump();
    expect(find.textContaining('No process logs captured yet'), findsOneWidget);

    output('--- Starting Bitcoin Core ---', marker: true);
    output('2026-12-26T09:01:00Z UpdateTip height=958422');
    output('ZMQ address not reachable', error: true);
    await tester.pump(const Duration(milliseconds: 600));

    final colors = SailTheme.of(tester.element(find.byType(LogPage))).colors;
    Color? colorOf(String text) {
      Color? color;
      tester.widget<RichText>(find.text(text, findRichText: true)).text.visitChildren((span) {
        color = span.style?.color ?? color;
        return true;
      });
      return color;
    }

    expect(colorOf('ZMQ address not reachable'), colors.error);
    expect(find.textContaining('ERR'), findsOneWidget);
    expect(colorOf('UpdateTip height=958422'), colors.text);
    expect(find.text('--- Starting Bitcoin Core ---'), findsOneWidget);
    expect(find.bySemanticsLabel('Open Log File'), findsNothing);
    await modernShot('logs-output');
  });

  testWidgets('a window of its own has the page colour and margins', (tester) async {
    await tester.pumpWidget(
      SailTheme(
        data: SailThemeData.lightTheme(
          SailColorScheme.orange,
          true,
          SailFontValues.inter,
          SailThemeStyle.bitwindowV2,
        ),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: LogPage(logPath: file.path, title: 'BitWindow', binaryType: BinaryType.BINARY_TYPE_BITCOIND),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(find.text('Logs')).dx, greaterThanOrEqualTo(modernPageMargin));
    await modernShot('logs-window');
  });

  modernWindows.forEach((suffix, window) {
    testWidgets('fits: logs_$suffix', (tester) async {
      append(['[orchestrator]  00:15:19.000 ${'a long line ' * 30}']);
      await show(tester, size: window.size, phone: window.phone, dark: window.dark);
      expect(tester.takeException(), isNull);
      await modernShot('logs-fit_$suffix');
    });
  });
}
