import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// A status dot and its label, for a table cell.
class ExplorerStatus extends StatelessWidget {
  final String label;
  final SailStatusTone tone;

  const ExplorerStatus({super.key, required this.label, required this.tone});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SailStatusDot(tone: tone),
        const SizedBox(width: 6),
        Flexible(child: SailText.primary13(label)),
      ],
    );
  }
}
