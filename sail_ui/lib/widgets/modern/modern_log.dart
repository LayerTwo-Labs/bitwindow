import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

const Duration _refresh = Duration(milliseconds: 500);

/// One line of a log file: the source and the time that stand in front of its message.
class LogLine {
  static const _color = r'(?:\x1B\[[0-9;]*m)*';
  static final _head = RegExp(
    '^$_color(?:\\[([\\w.-]+)\\]\\s+)?$_color'
    r'((?:\d{4}-\d{2}-\d{2}[T ])?\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?)?'
    '$_color\\s*',
  );

  final String source;
  final String time;

  /// The message, with its ANSI colours.
  final String message;

  const LogLine({this.source = '', this.time = '', required this.message});

  static final _escape = RegExp(r'\x1B\[([0-9;]*)m');

  factory LogLine.parse(String line) {
    final head = _head.firstMatch(line)!;
    var open = '';
    for (final escape in _escape.allMatches(head[0]!)) {
      open = switch (escape[1]) {
        '' || '0' => '',
        _ => open + escape[0]!,
      };
    }
    return LogLine(source: head[1] ?? '', time: head[2] ?? '', message: open + line.substring(head.end));
  }
}

/// Reads the last lines of a log file, and the lines that come after them.
class LogTail extends ChangeNotifier {
  static const int maxLines = 1000;
  static const int _maxBytes = 1 << 20;

  final File file;

  /// The oldest line first.
  List<LogLine> lines = const [];
  bool missing = false;
  String? error;
  int _position = 0;

  LogTail(String path) : file = File(path);

  /// Reads the lines since the last call. A shorter file starts again.
  void read() {
    try {
      final gone = !file.existsSync();
      final length = gone ? 0 : file.lengthSync();
      final reset = length < _position;
      if (!reset && gone == missing && length == _position && error == null) {
        return;
      }
      if (reset) {
        _position = 0;
        lines = const [];
      }
      missing = gone;
      error = null;
      if (length > _position) {
        _append(length);
      }
    } on FileSystemException catch (e) {
      error = 'Could not read the log file. ${e.message}';
    }
    notifyListeners();
  }

  void _append(int length) {
    final start = max(_position, length - _maxBytes);
    final raf = file.openSync();
    final List<int> bytes;
    try {
      raf.setPositionSync(start);
      bytes = raf.readSync(length - start);
    } finally {
      raf.closeSync();
    }
    // The writer can be in the middle of the last line.
    final end = bytes.lastIndexOf(0x0A) + 1;
    final cut = start > _position ? bytes.indexOf(0x0A) + 1 : 0;
    _position = start + end;
    final added = [
      for (final line in utf8.decode(bytes.sublist(cut, end), allowMalformed: true).split('\n'))
        if (line.trim().isNotEmpty && !isSpam(line)) LogLine.parse(line.trim()),
    ];
    final all = [...lines, ...added];
    lines = all.sublist(max(0, all.length - maxLines));
  }
}

/// The Logs page: the lines of a log file, and the output of the processes. The newest line is on top.
class ModernLogs extends StatefulWidget {
  final String logPath;
  final String title;

  /// Null shows the output of every process.
  final BinaryType? binaryType;

  const ModernLogs({super.key, required this.logPath, required this.title, this.binaryType});

  @override
  State<ModernLogs> createState() => _ModernLogsState();
}

class _ModernLogsState extends State<ModernLogs> {
  static const double _top = 50;

  final LogProvider _provider = GetIt.I.get<LogProvider>();
  late final LogTail _tail = LogTail(widget.logPath);
  Timer? _tailTimer;
  Timer? _processTimer;
  bool _processTab = false;

  /// The lines on screen. They stay while the user reads older lines, so that new ones do not move them.
  List<LogLine> _lines = const [];
  late List<FullProcessLogEntry> _output = processLogs(widget.binaryType);
  bool _away = false;

  @override
  void initState() {
    super.initState();
    _tail
      ..read()
      ..addListener(_update);
    _lines = _tail.lines;
    _tailTimer = Timer.periodic(_refresh, (_) => _tail.read());
    _provider.addListener(_onProcessLog);
  }

  @override
  void dispose() {
    _tailTimer?.cancel();
    _processTimer?.cancel();
    _provider.removeListener(_onProcessLog);
    _tail.dispose();
    super.dispose();
  }

  void _onProcessLog() => _processTimer ??= Timer(_refresh, () {
    _processTimer = null;
    _update();
  });

  void _update() {
    if (!_away) {
      setState(() {
        _lines = _tail.lines;
        _output = processLogs(widget.binaryType);
      });
    }
  }

  bool _onScroll(ScrollUpdateNotification scroll) {
    if (scroll.depth == 0 && scroll.metrics.axis == Axis.vertical) {
      final away = scroll.metrics.pixels > _top;
      if (away != _away) {
        _away = away;
        _update();
      }
    }
    return false;
  }

  void _showTab(int index) {
    _away = false;
    _processTab = index == 1;
    _update();
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollUpdateNotification>(
    onNotification: _onScroll,
    child: ModernToolPage(
      key: ValueKey(_processTab),
      title: 'Logs',
      actions: (context) => [
        if (!_processTab)
          ModernRoundButton(
            icon: SailSVGAsset.externalLink,
            tooltip: 'Open Log File',
            onTap: () => tryOrToast(context, 'Could not open the log file', () => openFile(_tail.file)),
          ),
      ],
      tabs: ModernPillTabs(
        labels: const ['File Logs', 'Process Output'],
        onCard: false,
        selected: _processTab ? 1 : 0,
        onChanged: _showTab,
      ),
      children: (context) => [
        if (_processTab)
          ModernListSliver(
            title: widget.title,
            emptyText: 'No process logs captured yet. Logs will appear here when binaries start.',
            itemCount: _output.length,
            itemBuilder: (context, i) => _OutputRow(_output[_output.length - 1 - i]),
          )
        else
          ModernListSliver(
            title: widget.title,
            error: _tail.error,
            emptyText: _tail.missing ? 'Log file not found.' : 'No log lines yet',
            itemCount: _lines.length,
            itemBuilder: (context, i) => _FileRow(_lines[_lines.length - 1 - i]),
          ),
      ],
    ),
  );
}

class _FileRow extends StatelessWidget {
  final LogLine line;

  const _FileRow(this.line);

  @override
  Widget build(BuildContext context) =>
      _Row(message: line.message, detail: [line.time, line.source].where((part) => part.isNotEmpty).join('  '));
}

class _OutputRow extends StatelessWidget {
  final FullProcessLogEntry entry;

  const _OutputRow(this.entry);

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    if (entry.isStartupMarker) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: ModernText(entry.message, size: 14, maxLines: 3, align: TextAlign.center, color: colors.textSecondary),
      );
    }
    final time = formatTime(entry.timestamp);
    return _Row(
      message: stripLogTimestamp(entry.message),
      detail: entry.isStderr ? '$time  ERR' : time,
      color: entry.isStderr ? colors.error : null,
    );
  }
}

/// A message over the grey line of its time and source.
class _Row extends StatelessWidget {
  final String message;
  final String detail;
  final Color? color;

  const _Row({required this.message, required this.detail, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final colors = theme.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [
          Text.rich(
            ansiSpan(
              message,
              TextStyle(fontSize: 16, height: 1.35, color: color ?? colors.text, fontFamily: theme.chrome.textFamily()),
              (code) => switch (code) {
                31 => colors.error,
                32 => colors.success,
                33 => colors.warning,
                34 || 36 => colors.info,
                _ => null,
              },
            ),
          ),
          if (detail.isNotEmpty) ModernText(detail, size: 14, color: colors.textSecondary),
        ],
      ),
    );
  }
}
