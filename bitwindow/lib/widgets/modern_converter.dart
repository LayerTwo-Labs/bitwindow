import 'package:bitwindow/utils/converter.dart';
import 'package:bitwindow/widgets/modern_copy_row.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Converter page: the input and its format, then a card for each group of results.
class ModernConverter extends StatelessWidget {
  final TextEditingController input;
  final ConverterFormat format;
  final ValueChanged<ConverterFormat> onFormat;
  final ConverterResult result;
  final List<(String, List<ConverterRow>)> groups;
  final bool showPassphrase;
  final ValueChanged<bool> onShowPassphrase;

  const ModernConverter({
    super.key,
    required this.input,
    required this.format,
    required this.onFormat,
    required this.result,
    required this.groups,
    required this.showPassphrase,
    required this.onShowPassphrase,
  });

  @override
  Widget build(BuildContext context) {
    final passphrase = format == ConverterFormat.passphrase;
    return ModernToolPage(
      title: 'Converter',
      children: (context) => [
        ModernCard(
          title: 'Input',
          trailing: format == ConverterFormat.auto && input.text.isNotEmpty
              ? ModernText(
                  'Read as ${result.detected.label}',
                  size: 14,
                  color: SailTheme.of(context).colors.textSecondary,
                )
              : null,
          child: ModernFields(
            children: [
              ModernSelect<ConverterFormat>(
                key: const ValueKey('converter_format'),
                options: {for (final format in ConverterFormat.values) format: format.label},
                selected: format,
                onChanged: onFormat,
              ),
              ModernField(
                key: const ValueKey('converter_input'),
                controller: input,
                hint: 'Paste an address, key, hash or text',
                obscure: passphrase && !showPassphrase,
                lines: passphrase ? 1 : 3,
                detail: passphrase
                    ? 'Passphrase-derived keys are swept within seconds of funding. '
                          'This mode is for inspecting keys that are already compromised.'
                    : 'Anything Bitcoin-shaped: an address, a key, a hash, or plain text.',
                trailing: passphrase
                    ? ModernFieldButton(
                        key: const ValueKey('converter_show'),
                        icon: showPassphrase ? SailSVGAsset.eyeOff : SailSVGAsset.eye,
                        tooltip: showPassphrase ? 'Hide passphrase' : 'Show passphrase',
                        onTap: () async => onShowPassphrase(!showPassphrase),
                      )
                    : null,
              ),
              if (result.error case final error?) ModernCardError(error),
            ],
          ),
        ),
        for (final (title, rows) in groups)
          ModernCard(
            title: title,
            child: Column(children: [for (final row in rows) ModernCopyRow(row.label, row.value, maxLines: 8)]),
          ),
      ],
    );
  }
}
