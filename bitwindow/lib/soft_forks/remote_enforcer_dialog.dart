import 'dart:async';

import 'package:bitwindow/utils/error_text.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens the dialog that sets the remote enforcer of the current network.
Future<void> showRemoteEnforcerDialog(BuildContext context) {
  return showSailDialog<void>(context: context, builder: (context) => const RemoteEnforcerDialog());
}

/// Shows the remote enforcer endpoint, and sets or clears the user URL.
class RemoteEnforcerDialog extends StatefulWidget {
  const RemoteEnforcerDialog({super.key});

  @override
  State<RemoteEnforcerDialog> createState() => _RemoteEnforcerDialogState();
}

class _RemoteEnforcerDialogState extends State<RemoteEnforcerDialog> {
  final _controller = TextEditingController();
  OrchestratorWalletRPC get _wallet => GetIt.I.get<OrchestratorRPC>().wallet;
  String? _url;
  bool _isOverride = false;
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
    setState(() => _error = null);
    try {
      await _wallet.setRemoteEnforcer(url);
      await GetIt.I.get<NodeModeProvider>().load();
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = _url;
    return SailDialog(
      title: 'Remote enforcer',
      maxWidth: 480,
      withCloseButton: true,
      actions: [
        SailButton(
          key: const ValueKey('remote_enforcer_default'),
          label: 'Use default',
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
