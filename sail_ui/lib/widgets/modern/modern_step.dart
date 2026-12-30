import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens the [ModernStep] of [builder] over the whole app. Classic shows [builder] as a dialog.
Future<T?> showModernStep<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) => SailTheme.of(context).isClassic
    ? showThemedDialog<T>(context: context, builder: builder, barrierDismissible: barrierDismissible)
    : Navigator.of(context, rootNavigator: true).push<T>(sailRoute(builder: builder));

/// One step of a setup: a card in the middle of the page, or the whole screen of a phone. The buttons stay at the foot.
class ModernStep extends StatelessWidget {
  static const double cardWidth = 480;
  static const double _lowCard = 420;

  final String title;

  /// Shows under the title.
  final String? text;

  /// Shows a green check over the title.
  final bool done;

  /// Null leaves out the back button.
  final Future<void> Function()? onBack;

  /// Round buttons at the right of the back button.
  final List<Widget> actions;

  /// The step takes no input, while an action of it runs.
  final bool locked;

  /// Shows above [buttons].
  final String? error;
  final List<Widget> buttons;
  final List<Widget> children;

  const ModernStep({
    super.key,
    required this.title,
    this.text,
    this.done = false,
    this.onBack,
    this.actions = const [],
    this.locked = false,
    this.error,
    this.buttons = const [],
    this.children = const [],
  });

  /// Closes the step that holds [context].
  static Future<void> Function() closer(BuildContext context) =>
      () async => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final phone = SailStyleValues.phoneLayout(context);
    final side = phone ? 20.0 : 24.0;
    final foot = buttons.isEmpty && error == null
        ? null
        : Padding(
            padding: EdgeInsets.fromLTRB(side, 12, side, side),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [if (error case final error?) ModernFormError(error), ...buttons],
            ),
          );
    final content = LayoutBuilder(
      builder: (context, constraints) {
        // On a low screen the buttons scroll with the children, so that they keep some height.
        final low = constraints.maxHeight < _lowCard;
        return Column(
          mainAxisSize: phone ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (onBack != null || actions.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(side, phone ? 8 : side, side, 0),
                child: Row(
                  spacing: 8,
                  children: [
                    if (onBack != null)
                      ModernRoundButton(
                        key: const ValueKey('modern_step_back'),
                        icon: SailSVGAsset.arrowLeft,
                        tooltip: 'Back',
                        onCard: true,
                        onTap: locked ? null : onBack,
                      ),
                    const Spacer(),
                    ...actions,
                  ],
                ),
              )
            else
              SizedBox(height: side - 8),
            Flexible(
              fit: phone ? FlexFit.tight : FlexFit.loose,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(side, 8, side, foot == null ? side : 8),
                      child: ExcludeFocus(
                        excluding: locked,
                        child: IgnorePointer(
                          ignoring: locked,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (done) ...[
                                const SizedBox(height: 16),
                                const Align(alignment: Alignment.centerLeft, child: ModernDoneMark()),
                                const SizedBox(height: 20),
                              ],
                              ModernText(title, size: 28, maxLines: 3),
                              if (text case final text?) ...[
                                const SizedBox(height: 8),
                                ModernText(text, size: 14, maxLines: 12, color: colors.textSecondary),
                              ],
                              const SizedBox(height: 16),
                              ...children,
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (low) ?foot,
                  ],
                ),
              ),
            ),
            if (!low) ?foot,
          ],
        );
      },
    );
    return Scaffold(
      backgroundColor: phone ? colors.backgroundSecondary : colors.background,
      body: SafeArea(
        child: SailSelectionArea(
          child: phone
              ? content
              : Padding(
                  padding: const EdgeInsets.all(modernGap),
                  child: ModernColumns(
                    reserveSide: false,
                    ofRoute: true,
                    child: Center(
                      child: Container(
                        width: cardWidth,
                        decoration: BoxDecoration(
                          color: colors.backgroundSecondary,
                          borderRadius: BorderRadius.circular(modernCardRadius),
                        ),
                        child: content,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
