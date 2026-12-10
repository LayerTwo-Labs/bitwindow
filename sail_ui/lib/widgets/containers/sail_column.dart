import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

class SailColumn extends StatelessWidget {
  final List<Widget> children;
  final bool leadingSpacing;
  final bool trailingSpacing;
  final CrossAxisAlignment crossAxisAlignment;
  final MainAxisAlignment mainAxisAlignment;
  final MainAxisSize mainAxisSize;
  final bool withDivider;
  final double spacing;

  const SailColumn({
    super.key,
    required this.children,
    this.spacing = 0,
    this.leadingSpacing = false,
    this.trailingSpacing = false,
    this.crossAxisAlignment = CrossAxisAlignment.start,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.mainAxisSize = MainAxisSize.max,
    this.withDivider = false,
  });

  bool notLastOrFirst(int i) => i >= 0 && i < (children.length - 1);
  bool isNotOptional(int i) => children[i] is! SailOptional;
  bool isOptionalWithValue(int i) {
    final child = children[i];
    if (child is SailOptional) {
      return (child).value != null;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final spacing = this.spacing * theme.chrome.density.spacingScale;

    return Column(
      mainAxisAlignment: mainAxisAlignment,
      crossAxisAlignment: crossAxisAlignment,
      mainAxisSize: mainAxisSize,
      children: [
        for (int i = 0; i < children.length; i++) ...[
          if (i == 0 && leadingSpacing) SizedBox.square(dimension: spacing),
          children[i],
          if (notLastOrFirst(i) && (isNotOptional(i) || isOptionalWithValue(i))) SizedBox.square(dimension: spacing),
          if (notLastOrFirst(i) && withDivider) Divider(height: 1, thickness: 0.5, color: theme.colors.divider),
          // add spacing before and after divider
          if (notLastOrFirst(i) && withDivider) SizedBox.square(dimension: spacing),
          if (i == (children.length - 1) && trailingSpacing) SizedBox.square(dimension: spacing),
        ],
      ],
    );
  }
}

class SailRow extends StatelessWidget {
  final List<Widget> children;
  final bool leadingSpacing;
  final bool trailingSpacing;
  final CrossAxisAlignment crossAxisAlignment;
  final MainAxisAlignment mainAxisAlignment;
  final MainAxisSize mainAxisSize;
  final double spacing;

  const SailRow({
    super.key,
    required this.children,
    this.spacing = 0,
    this.leadingSpacing = false,
    this.trailingSpacing = false,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.mainAxisAlignment = MainAxisAlignment.center,
    this.mainAxisSize = MainAxisSize.min,
  });

  @override
  Widget build(BuildContext context) {
    final spacing = this.spacing * SailTheme.of(context).chrome.density.spacingScale;
    return Row(
      mainAxisAlignment: mainAxisAlignment,
      crossAxisAlignment: crossAxisAlignment,
      mainAxisSize: mainAxisSize,
      children: [
        for (int i = 0; i < children.length; i++) ...[
          if (i == 0 && leadingSpacing) SizedBox(width: spacing),
          children[i],
          if (i >= 0 && i < (children.length - 1)) SizedBox(width: spacing),
          if (i == (children.length - 1) && trailingSpacing) SizedBox(width: spacing),
        ],
      ],
    );
  }
}
