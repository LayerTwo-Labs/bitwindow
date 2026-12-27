import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';

/// Asks what to do about a chains_config.json that won't parse. Returns once it parses.
Future<void> resolveUnparsableChainsConfig(ChainsConfigProvider config) async {
  if (config.loadError == null) {
    return;
  }
  final resolved = Completer<void>();
  final look = await SailAppLook.load();
  final classic = look.style == SailThemeStyle.classic;
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(),
    builder: classic
        ? null
        : (context, child) => PhoneLayoutScope(
            phone: isMobile || MediaQuery.sizeOf(context).width < modernPhoneMaxWidth,
            child: child!,
          ),
    home: UnparsableChainsConfigPage(
      config: config,
      modern: !classic,
      onResolved: () {
        if (!resolved.isCompleted) {
          resolved.complete();
        }
      },
    ),
  );
  runApp(
    classic
        ? app
        : SailApp(
            look: look,
            dense: true,
            accentColor: SailColorScheme.orange,
            log: GetIt.I.get<Logger>(),
            builder: (_) => app,
          ),
  );
  await resolved.future;
}

/// Opens [file] in the system's text editor.
Future<void> openInTextEditor(File file) async {
  final (command, args) = switch (Platform.operatingSystem) {
    'windows' => ('notepad.exe', [file.path]),
    'macos' => ('open', ['-t', file.path]),
    _ => ('xdg-open', [file.path]),
  };
  await Process.start(command, args, mode: ProcessStartMode.detached);
}

const String _title = 'Unparsable chains_config.json';
const String _cannotRead = 'BitWindow cannot read this file:';
const String _editingText = 'Fix and save the file. BitWindow continues once it parses.';

class UnparsableChainsConfigPage extends StatefulWidget {
  final ChainsConfigProvider config;
  final VoidCallback onResolved;
  final Future<void> Function(File file) openEditor;

  /// The page runs before the app, so Classic has no theme here.
  final bool modern;

  const UnparsableChainsConfigPage({
    super.key,
    required this.config,
    required this.onResolved,
    this.openEditor = openInTextEditor,
    this.modern = false,
  });

  @override
  State<UnparsableChainsConfigPage> createState() => _UnparsableChainsConfigPageState();
}

class _UnparsableChainsConfigPageState extends State<UnparsableChainsConfigPage> {
  Timer? _recheck;
  bool _editing = false;
  bool _busy = false;
  String? _actionError;

  @override
  void dispose() {
    _recheck?.cancel();
    super.dispose();
  }

  Future<void> _restoreDefaults() async {
    setState(() => _busy = true);
    try {
      await widget.config.restoreDefaults();
    } catch (e) {
      setState(() => _actionError = 'Could not restore defaults: $e');
    }
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    if (widget.config.loadError == null) {
      widget.onResolved();
    }
  }

  Future<void> _manuallyEdit() async {
    try {
      await widget.openEditor(widget.config.configFile);
    } catch (e) {
      setState(() => _actionError = 'Could not open an editor: $e');
    }
    if (!mounted) {
      return;
    }
    setState(() => _editing = true);
    _recheck ??= Timer.periodic(const Duration(seconds: 1), (_) async {
      if (await widget.config.retryLoad()) {
        _recheck?.cancel();
        widget.onResolved();
      } else if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.modern) {
      return ModernStep(
        title: _title,
        text: _cannotRead,
        error: _actionError,
        buttons: [
          ModernButton('Restore Defaults', loading: _busy, onPressed: _restoreDefaults),
          ModernButton('Manually Edit', secondary: true, onPressed: _busy ? null : _manuallyEdit),
        ],
        children: [
          SelectionArea(child: ModernText(widget.config.configFile.path, size: 14, maxLines: 6)),
          _ParseError(widget.config.loadError ?? ''),
          if (_editing) const ModernNote(_editingText),
        ],
      );
    }
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_title, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 16),
                const Text(_cannotRead),
                const SizedBox(height: 4),
                SelectableText(widget.config.configFile.path, style: mono),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      widget.config.loadError ?? '',
                      style: mono.copyWith(color: Colors.redAccent),
                    ),
                  ),
                ),
                if (_editing) ...[
                  const SizedBox(height: 16),
                  const Text(_editingText),
                ],
                if (_actionError != null) ...[
                  const SizedBox(height: 16),
                  Text(_actionError!, style: const TextStyle(color: Colors.redAccent)),
                ],
                const SizedBox(height: 24),
                Row(
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : _restoreDefaults,
                      child: const Text('Restore Defaults'),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                      onPressed: _busy ? null : _manuallyEdit,
                      child: const Text('Manually Edit'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A parse error: its message, then the source line and the caret under the bad character in the mono font.
class _ParseError extends StatelessWidget {
  final String error;

  const _ParseError(this.error);

  @override
  Widget build(BuildContext context) {
    final [message, ...source] = error.trimRight().split('\n');
    final theme = SailTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ModernCardError(message),
        if (source.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              source.join('\n'),
              key: const ValueKey('parse_error_source'),
              softWrap: false,
              style: TextStyle(fontFamily: SailFonts.mono, fontSize: 13, height: 1.4, color: theme.colors.error),
            ),
          ),
      ],
    );
  }
}
