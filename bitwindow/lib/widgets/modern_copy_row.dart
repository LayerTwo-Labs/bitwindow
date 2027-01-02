import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// A name over its value, with a copy button at the end. A tap runs [onTap], or copies the value. The button shows a
/// check for a moment after a copy.
class ModernCopyRow extends StatefulWidget {
  final String label;

  /// The text that the button copies. Null or empty dims the row.
  final String? value;

  /// Shows in place of [value], for a long value.
  final String? short;
  final int maxLines;
  final Future<void> Function()? onTap;

  const ModernCopyRow(this.label, this.value, {super.key, this.short, this.maxLines = 1, this.onTap});

  @override
  State<ModernCopyRow> createState() => _ModernCopyRowState();
}

class _ModernCopyRowState extends State<ModernCopyRow> with CopiedState {
  @override
  Widget build(BuildContext context) {
    final value = widget.value ?? '';
    final empty = value.isEmpty;
    Future<void> copyRow() => copy(() => copyValue(context, widget.label, value, toast: false));
    return SailTappable(
      onTap: empty ? null : widget.onTap ?? copyRow,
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
                  ModernText(widget.label),
                  ModernText(
                    empty ? '—' : widget.short ?? value,
                    size: 14,
                    maxLines: widget.maxLines,
                    color: SailTheme.of(context).colors.textSecondary,
                  ),
                ],
              ),
            ),
            Opacity(
              opacity: empty ? 0 : 1,
              child: ModernFieldButton(
                key: ValueKey('copy_${widget.label}'),
                icon: copied ? SailSVGAsset.check : SailSVGAsset.copy,
                tooltip: copied ? 'Copied' : 'Copy',
                onTap: empty ? null : copyRow,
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
