import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// One input per option label, so a label can hold a comma.
class OptionLabelFields extends StatelessWidget {
  final List<TextEditingController> controllers;
  final VoidCallback onAdd;
  final ValueChanged<TextEditingController> onRemove;
  final VoidCallback? onChanged;

  const OptionLabelFields({
    super.key,
    required this.controllers,
    required this.onAdd,
    required this.onRemove,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding08,
      children: [
        for (final (index, controller) in controllers.indexed)
          Row(
            key: ObjectKey(controller),
            spacing: SailStyleValues.padding08,
            children: [
              Expanded(
                child: SailTextField(
                  controller: controller,
                  hintText: 'Option ${index + 1}',
                  maxLines: 1,
                  onChanged: (_) => onChanged?.call(),
                ),
              ),
              if (controllers.length > 2)
                SailButton(
                  key: ValueKey('remove_option_${index + 1}'),
                  variant: ButtonVariant.icon,
                  icon: SailSVGAsset.x,
                  small: true,
                  skipLoading: true,
                  onPressed: () async => onRemove(controller),
                ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: SailButton(
            plainLabel: true,
            label: 'Add option',
            icon: SailSVGAsset.plus,
            variant: ButtonVariant.outline,
            small: true,
            onPressed: () async => onAdd(),
          ),
        ),
      ],
    );
  }
}

/// The labels the author wrote, without the empty inputs.
List<String> optionLabelsOf(List<TextEditingController> controllers) => [
  for (final controller in controllers)
    if (controller.text.trim().isNotEmpty) controller.text.trim(),
];
