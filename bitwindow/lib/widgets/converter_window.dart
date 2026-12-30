import 'dart:async';

import 'package:bitwindow/utils/converter.dart';
import 'package:bitwindow/widgets/modern_converter.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// One input, every representation of it, updating as you type. bitwindowd
/// does the conversion on the network of the node.
class ConverterWindow extends StatefulWidget {
  const ConverterWindow({super.key});

  @override
  State<ConverterWindow> createState() => _ConverterWindowState();
}

class _ConverterWindowState extends State<ConverterWindow> {
  final TextEditingController _input = TextEditingController();
  Timer? _debounce;

  ConverterFormat _format = ConverterFormat.auto;
  ConverterResult _result = const ConverterResult(detected: ConverterFormat.ascii);
  bool _revealPassphrase = false;

  BitcoinConfProvider get _conf => GetIt.I.get<BitcoinConfProvider>();

  @override
  void initState() {
    super.initState();
    _input.addListener(_scheduleConvert);
    _conf.addListener(_convert);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _conf.removeListener(_convert);
    _input.dispose();
    super.dispose();
  }

  void _scheduleConvert() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), _convert);
  }

  // An answer for an older input must not replace the answer for a newer one.
  int _run = 0;

  Future<void> _convert() async {
    if (!mounted) {
      return;
    }
    final run = ++_run;
    final result = await convert(_input.text, _format);
    if (!mounted || run != _run) {
      return;
    }
    setState(() => _result = result);
  }

  bool get _isPassphrase => _format == ConverterFormat.passphrase;

  void _setFormat(ConverterFormat format) {
    setState(() => _format = format);
    _convert();
  }

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return ModernConverter(
        input: _input,
        format: _format,
        onFormat: _setFormat,
        result: _result,
        groups: _groups,
        showPassphrase: _revealPassphrase,
        onShowPassphrase: (value) => setState(() => _revealPassphrase = value),
      );
    }
    return QtPage(
      child: SingleChildScrollView(
        child: SailColumn(
          spacing: SailStyleValues.padding12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SailCard(
              title: 'Input',
              subtitle: 'Anything Bitcoin-shaped: an address, a key, a hash, or plain text.',
              child: SailColumn(
                spacing: SailStyleValues.padding12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SailRow(
                    spacing: SailStyleValues.padding08,
                    children: [
                      SailDropdownButton<ConverterFormat>(
                        value: _format,
                        items: ConverterFormat.values
                            .map(
                              (f) => SailDropdownItem<ConverterFormat>(value: f, label: f.label),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value == null) {
                            return;
                          }
                          _setFormat(value);
                        },
                      ),
                      if (_format == ConverterFormat.auto && _input.text.isNotEmpty)
                        SailText.secondary12('read as ${_result.detected.label}'),
                    ],
                  ),
                  SailTextField(
                    controller: _input,
                    hintText: 'Paste an address, key, hash or text',
                    obscureText: _isPassphrase && !_revealPassphrase,
                    maxLines: _isPassphrase ? 1 : 3,
                  ),
                  if (_isPassphrase)
                    SailColumn(
                      spacing: SailStyleValues.padding04,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SailCheckbox(
                          value: _revealPassphrase,
                          label: 'Show Passphrase',
                          onChanged: (value) => setState(() => _revealPassphrase = value),
                        ),
                        SailText.secondary12(
                          'Passphrase-derived keys are swept within seconds of funding. '
                          'This mode is for inspecting keys that are already compromised.',
                        ),
                      ],
                    ),
                  if (_result.error != null) SailText.secondary13(_result.error!),
                ],
              ),
            ),
            if (_groups.isNotEmpty)
              SailCard(
                child: SailColumn(
                  spacing: SailStyleValues.padding12,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (title, rows) in _groups) ...[
                      SailDetailHeading(title),
                      SailDetailGroup(fill: SailDetailFill.canvas, children: rows.map(_row).toList()),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<(String, List<ConverterRow>)> get _groups => [
    ('Encodings', _result.encodings),
    ('Hashes', _result.hashes),
    ('Keys & Addresses', _result.keys),
  ].where((group) => group.$2.isNotEmpty).toList();

  Widget _row(ConverterRow row) {
    return SailDetailLine(
      wrap: true,
      label: row.label,
      value: row.value,
      trailing: CopyButton(text: row.value),
    );
  }
}
