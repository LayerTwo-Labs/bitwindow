import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// A name over its value, with a copy button at the end. A tap runs [onTap], or copies the value.
class ModernCopyRow extends StatelessWidget {
  final String label;

  /// The text that the button copies. Null or empty dims the row.
  final String? value;

  /// Shows in place of [value], for a long value.
  final String? short;
  final int maxLines;
  final Future<void> Function()? onTap;

  const ModernCopyRow(this.label, this.value, {super.key, this.short, this.maxLines = 1, this.onTap});

  @override
  Widget build(BuildContext context) {
    final value = this.value ?? '';
    final empty = value.isEmpty;
    Future<void> copy() => copyValue(context, label, value);
    return SailTappable(
      onTap: empty ? null : onTap ?? copy,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  ModernText(label),
                  ModernText(
                    empty ? '—' : short ?? value,
                    size: 14,
                    maxLines: maxLines,
                    color: SailTheme.of(context).colors.textSecondary,
                  ),
                ],
              ),
            ),
            Opacity(
              opacity: empty ? 0 : 1,
              child: ModernFieldButton(
                key: ValueKey('copy_$label'),
                icon: SailSVGAsset.copy,
                tooltip: 'Copy',
                onTap: empty ? null : copy,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Text in the mono font, for a diagram or a long value.
class ModernMono extends StatelessWidget {
  final String text;

  const ModernMono(this.text, {super.key});

  @override
  Widget build(BuildContext context) => SailSelectableText(
    text,
    style: TextStyle(
      fontFamily: SailFonts.mono,
      fontSize: 11,
      height: 1.5,
      color: SailTheme.of(context).colors.text,
    ),
  );
}
