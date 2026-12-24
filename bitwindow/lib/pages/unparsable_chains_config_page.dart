import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:sidechain_core/config/chains_config_provider.dart';

/// Asks what to do about a chains_config.json that won't parse. Returns once it parses.
Future<void> resolveUnparsableChainsConfig(ChainsConfigProvider config) async {
  if (config.loadError == null) {
    return;
  }
  final resolved = Completer<void>();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: UnparsableChainsConfigPage(
        config: config,
        onResolved: () {
          if (!resolved.isCompleted) {
            resolved.complete();
          }
        },
      ),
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

class UnparsableChainsConfigPage extends StatefulWidget {
  final ChainsConfigProvider config;
  final VoidCallback onResolved;
  final Future<void> Function(File file) openEditor;

  const UnparsableChainsConfigPage({
    super.key,
    required this.config,
    required this.onResolved,
    this.openEditor = openInTextEditor,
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
                Text('Unparsable chains_config.json', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 16),
                const Text('BitWindow cannot read this file:'),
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
                  const Text('Fix and save the file. BitWindow continues once it parses.'),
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
