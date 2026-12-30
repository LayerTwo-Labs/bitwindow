import 'dart:async';

import 'package:bitwindow/utils/error_text.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens the remote enforcer of the current network, in a panel or in a Classic dialog.
Future<void> showRemoteEnforcerDialog(BuildContext context) => context.sailTheme.isClassic
    ? showSailDialog<void>(context: context, builder: (context) => const RemoteEnforcerDialog())
    : ModernColumns.step(
        context,
        id: 'remote_enforcer',
        (context, close) => RemoteEnforcerDialog(close: close),
      );

/// Shows the remote enforcer endpoint, and sets or clears the user URL.
class RemoteEnforcerDialog extends StatefulWidget {
  /// Closes the Modern panel. Null for the Classic dialog.
  final Future<void> Function()? close;

  const RemoteEnforcerDialog({super.key, this.close});

  @override
  State<RemoteEnforcerDialog> createState() => _RemoteEnforcerDialogState();
}

class _RemoteEnforcerDialogState extends State<RemoteEnforcerDialog> {
  final _controller = TextEditingController();
  OrchestratorWalletRPC get _wallet => GetIt.I.get<OrchestratorRPC>().wallet;
  String? _url;
  bool _isOverride = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final resp = await _wallet.getRemoteEnforcer();
      if (!mounted) {
        return;
      }
      setState(() {
        _url = resp.url;
        _isOverride = resp.isOverride;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e));
      }
    }
  }

  Future<void> _set(String url) async {
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await _wallet.setRemoteEnforcer(url);
      await GetIt.I.get<NodeModeProvider>().load();
      if (mounted) {
        await (widget.close ?? () async => Navigator.of(context).pop())();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Widget _panel(Future<void> Function() close) => ModernPanel(
    key: const ValueKey('remote_enforcer_panel'),
    title: 'Remote Enforcer',
    close: close,
    busy: _saving,
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error case final error?) ModernFormError(error),
        ModernFieldPair(
          children: [
            ModernButton(
              'Use Default',
              key: const ValueKey('remote_enforcer_default'),
              secondary: true,
              onPressed: _isOverride && !_saving ? () => _set('') : null,
            ),
            ModernButton(
              'Save',
              key: const ValueKey('remote_enforcer_save'),
              loading: _saving,
              onPressed: () => _set(_controller.text),
            ),
          ],
        ),
      ],
    ),
    children: [
      ModernValueRow(
        'Endpoint',
        switch (_url) {
          null || '' => 'None',
          final url => url,
        },
      ),
      const SizedBox(height: 8),
      ModernField(
        key: const ValueKey('remote_enforcer_url'),
        controller: _controller,
        label: 'New URL',
        hint: 'https://host:port',
        onSubmitted: (value) => unawaited(_set(value)),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (widget.close case final close?) {
      return _panel(close);
    }
    final url = _url;
    return SailDialog(
      title: 'Remote Enforcer',
      maxWidth: 480,
      withCloseButton: true,
      actions: [
        SailButton(
          key: const ValueKey('remote_enforcer_default'),
          label: 'Use Default',
          variant: ButtonVariant.outline,
          disabled: !_isOverride,
          onPressed: () => _set(''),
        ),
        SailButton(
          key: const ValueKey('remote_enforcer_save'),
          label: 'Save',
          onPressed: () => _set(_controller.text),
        ),
      ],
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SailDetailLine(label: 'Endpoint', value: url == null || url.isEmpty ? 'None' : url, monospace: true),
          SailTextField(
            key: const ValueKey('remote_enforcer_url'),
            controller: _controller,
            label: 'New URL',
            hintText: 'https://host:port',
            onSubmitted: (value) => unawaited(_set(value)),
          ),
          if (_error case final error?) SailInlineError(error),
        ],
      ),
    );
  }
}
