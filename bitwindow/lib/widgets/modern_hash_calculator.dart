import 'dart:async';

import 'package:bitwindow/widgets/hash_calculator_modal.dart';
import 'package:bitwindow/widgets/modern_copy_row.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Hash Calculator page: the input, then its hashes.
class ModernHashCalculator extends StatelessWidget {
  final HashCalculatorModel model;

  const ModernHashCalculator({super.key, required this.model});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => ModernToolPage(
      title: 'Hash Calculator',
      actions: (context) => [
        ModernRoundButton(
          key: const ValueKey('hash_help'),
          icon: SailSVGAsset.info,
          tooltip: 'Help',
          onTap: () => ModernColumns.show(
            context,
            id: 'help',
            phonePage: true,
            (context, close) => ModernPanel(
              title: 'Hash Calculator Help',
              close: close,
              children: [
                for (final line in hashCalculatorHelp)
                  if (line.split(': ') case [final name, ...final text]) ...[
                    ModernGroupTitle(name),
                    ModernText(text.join(': '), size: 14, maxLines: 8),
                  ],
              ],
            ),
          ),
        ),
        Builder(
          builder: (context) => ModernRoundButton(
            key: const ValueKey('hash_menu'),
            icon: SailSVGAsset.ellipsis,
            tooltip: 'More Actions',
            onTap: () => openRowMenu(context, [
              SailMenuItem(onSelected: model.clear, child: SailText.primary12('Clear')),
              SailMenuItem(onSelected: model.paste, child: SailText.primary12('Paste')),
              if (model.hexMode) SailMenuItem(onSelected: model.flipBytes, child: SailText.primary12('Flip Bytes')),
            ]),
          ),
        ),
      ],
      children: (context) => [
        _Input(model: model),
        ModernCard(
          title: 'Hashes',
          child: Column(
            children: [
              for (final result in model.useHmac ? model.hmacResults() : model.hashResults()) _HashRow(model, result),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Input extends StatelessWidget {
  final HashCalculatorModel model;

  const _Input({required this.model});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'Input',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        ModernPillTabs(
          labels: const ['Text', 'Hex'],
          selected: model.hexMode ? 1 : 0,
          onChanged: (i) => model.setHexMode(i == 1),
        ),
        ModernField(
          key: const ValueKey('hash_input'),
          controller: model.input,
          hint: model.hexMode ? 'Enter hex without spaces or 0x prefix' : 'Enter text to hash',
        ),
        SailTappable(
          key: const ValueKey('hash_hmac'),
          onTap: () async => model.setUseHmac(!model.useHmac),
          borderRadius: BorderRadius.circular(12),
          child: Semantics(
            toggled: model.useHmac,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Expanded(child: ModernText('HMAC')),
                  IgnorePointer(
                    child: ExcludeFocus(
                      child: SailToggle(value: model.useHmac, onChanged: (_) {}),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (model.useHmac)
          ModernField(
            key: const ValueKey('hash_key'),
            controller: model.hmacKey,
            hint: model.hexMode ? 'Enter key hex' : 'Enter key text',
          ),
        if (model.hexMode && model.error.isNotEmpty) ModernCardError(model.error),
      ],
    ),
  );
}

/// One result. A tap opens the whole value and its binary beside the page.
class _HashRow extends StatelessWidget {
  final HashCalculatorModel model;
  final HashResult result;

  const _HashRow(this.model, this.result);

  @override
  Widget build(BuildContext context) {
    final value = result.value ?? '';
    final name = result.label.split(' - ').first;
    return ModernCopyRow(
      name,
      value,
      short: result.label == 'Decode' ? null : shortId(value, keep: 12),
      onTap: () => ModernColumns.show(
        context,
        id: name,
        phonePage: true,
        (context, close) => _HashPanel(model: model, label: result.label, close: close),
      ),
    );
  }
}

/// The whole value of one result, which follows the input. It closes when the result goes from the list.
class _HashPanel extends StatefulWidget {
  final HashCalculatorModel model;
  final String label;
  final Future<void> Function() close;

  const _HashPanel({required this.model, required this.label, required this.close});

  @override
  State<_HashPanel> createState() => _HashPanelState();
}

class _HashPanelState extends State<_HashPanel> {
  HashResult? get _result => (widget.model.useHmac ? widget.model.hmacResults() : widget.model.hashResults())
      .where((result) => result.label == widget.label)
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    widget.model.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.model.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (_result == null) {
      unawaited(widget.close());
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final value = result?.value ?? '';
    final name = widget.label.split(' - ').first;
    return ModernPanel(
      key: const ValueKey('hash_panel'),
      title: name,
      close: widget.close,
      children: [
        const ModernGroupTitle('Value'),
        ModernMono(value),
        if (result?.binary case final binary?) ...[const ModernGroupTitle('Bin'), ModernMono(binary)],
        const ModernGroupTitle('Other Actions'),
        ModernRow(icon: SailSVGAsset.copy, title: 'Copy', onTap: () => copyValue(context, name, value)),
      ],
    );
  }
}
