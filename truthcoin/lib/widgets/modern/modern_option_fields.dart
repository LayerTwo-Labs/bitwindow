import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// One field for each option label, so that a label can hold a comma.
class ModernOptionFields extends StatelessWidget {
  final List<TextEditingController> controllers;
  final VoidCallback onAdd;
  final ValueChanged<TextEditingController> onRemove;
  final VoidCallback? onChanged;

  const ModernOptionFields({
    super.key,
    required this.controllers,
    required this.onAdd,
    required this.onRemove,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      for (final (i, controller) in controllers.indexed)
        ModernField(
          key: ObjectKey(controller),
          controller: controller,
          hint: 'Option ${i + 1}',
          onChanged: (_) => onChanged?.call(),
          trailing: controllers.length <= 2
              ? null
              : ModernFieldButton(
                  key: ValueKey('remove_option_${i + 1}'),
                  icon: SailSVGAsset.x,
                  tooltip: 'Remove Option',
                  onTap: () async => onRemove(controller),
                ),
        ),
      ModernLink('Add Option', onTap: () async => onAdd()),
    ],
  );
}
