import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Font size slider with one snap point per [sailFontScales] entry. Runs on
/// the index rather than the scale itself so the unevenly spaced scales still
/// land on evenly spaced snap points.
class FontSizeSlider extends StatelessWidget {
  final SettingsProvider settingsProvider;

  const FontSizeSlider({super.key, required this.settingsProvider});

  @override
  Widget build(BuildContext context) {
    final modern = !context.sailTheme.isClassic;
    final index = sailFontScales.indexOf(nearestSailFontScale(settingsProvider.fontScale));

    final slider = SailSlider(
      trackColor: modern ? context.sailTheme.colors.background : null,
      value: index.toDouble(),
      min: 0,
      max: (sailFontScales.length - 1).toDouble(),
      divisions: sailFontScales.length - 1,
      onChanged: (double newIndex) async {
        final scale = sailFontScales[newIndex.round()];
        if (scale == settingsProvider.fontScale) {
          return;
        }

        // Apply before persisting: dragging queues a serialized write per
        // snap point, and the text must not wait on disk to rescale.
        await SailApp.of(context).loadFontScale(scale);
        await settingsProvider.updateFontScale(scale);
      },
    );
    final percent = '${(sailFontScales[index] * 100).round()}%';
    if (modern) {
      return Row(
        spacing: 12,
        children: [
          Expanded(child: slider),
          ModernText(percent, size: 14),
        ],
      );
    }

    return SailRow(
      spacing: SailStyleValues.padding16,
      children: [
        SizedBox(width: 220, child: slider),
        SailText.primary13(percent),
      ],
    );
  }
}
