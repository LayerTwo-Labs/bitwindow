import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

const double modernNavWidth = 232;

/// Under this window width the modern look takes the phone layout.
const double modernPhoneMaxWidth = 700;

/// The side nav at the left of a window, with [child] to its right.
class ModernSideNav extends StatelessWidget {
  final List<Widget> items;

  /// Dims the nav and blocks its taps, while the user edits the home page.
  final bool locked;
  final Widget child;

  const ModernSideNav({super.key, required this.items, this.locked = false, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('modern_side_nav'),
          width: modernNavWidth,
          decoration: BoxDecoration(
            color: theme.colors.background,
            border: Border(right: BorderSide(color: theme.colors.divider)),
          ),
          child: IgnorePointer(
            ignoring: locked,
            child: Opacity(
              opacity: locked ? 0.4 : 1,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: modernGap, horizontal: 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items),
              ),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

/// The line between two groups of a side nav.
class ModernNavDivider extends StatelessWidget {
  const ModernNavDivider({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: SizedBox(
      height: 1,
      child: ColoredBox(color: SailTheme.of(context).colors.divider),
    ),
  );
}

/// One page in a side nav.
class ModernNavPage extends StatelessWidget {
  final String label;
  final SailSVGAsset icon;
  final bool selected;

  /// The space before the row, for a page under a chain.
  final double indent;

  /// Null dims the row.
  final VoidCallback? onTap;

  const ModernNavPage({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    this.indent = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final onTap = this.onTap;
    return SelectionContainer.disabled(
      child: Padding(
        padding: EdgeInsets.only(left: indent),
        child: Opacity(
          opacity: onTap == null ? 0.4 : 1,
          child: SailTappable(
            onTap: onTap == null ? null : () async => onTap(),
            borderRadius: BorderRadius.circular(22),
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: selected ? theme.colors.backgroundSecondary : null,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Row(
                children: [
                  SailSVG.fromAsset(icon, width: 16, height: 16, color: theme.colors.text),
                  const SizedBox(width: 14),
                  Expanded(child: ModernText(label, bold: selected)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The floating tab bar of a phone. [trailing] stands beside it.
class ModernTabRow extends StatelessWidget {
  final List<ModernTab> tabs;
  final Widget? trailing;

  const ModernTabRow({super.key, required this.tabs, this.trailing});

  static const double height = 60;

  /// The white pill behind the tabs, and behind a round button beside them.
  static BoxDecoration decoration(BuildContext context) => BoxDecoration(
    color: SailTheme.of(context).colors.backgroundSecondary,
    borderRadius: BorderRadius.circular(height / 2),
    boxShadow: [
      BoxShadow(color: SailColorScheme.black.withValues(alpha: 0.10), blurRadius: 24, offset: const Offset(0, 6)),
    ],
  );

  @override
  Widget build(BuildContext context) => SelectionContainer.disabled(
    child: Row(
      children: [
        Expanded(
          child: Container(
            height: height,
            padding: const EdgeInsets.all(4),
            decoration: decoration(context),
            child: Row(children: [for (final tab in tabs) Expanded(child: tab)]),
          ),
        ),
        if (trailing case final trailing?) ...[const SizedBox(width: 10), trailing],
      ],
    ),
  );
}

/// One tab of a [ModernTabRow].
class ModernTab extends StatelessWidget {
  final String label;
  final SailSVGAsset icon;
  final bool selected;
  final VoidCallback onTap;

  const ModernTab({super.key, required this.label, required this.icon, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: SailTappable(
        onTap: () async => onTap(),
        borderRadius: BorderRadius.circular(26),
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            color: selected ? theme.colors.background : null,
            borderRadius: BorderRadius.circular(26),
          ),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SailSVG.fromAsset(icon, width: 20, height: 20, color: theme.colors.text),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ModernText(label, size: 11, bold: selected),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A state as a dot and a word on a white pill.
class ModernStatusPill extends StatelessWidget {
  final String text;
  final SailStatusTone tone;
  final VoidCallback onTap;

  const ModernStatusPill({super.key, required this.text, required this.tone, required this.onTap});

  @override
  Widget build(BuildContext context) => SailTooltip(
    message: text,
    child: SelectionContainer.disabled(
      child: SailTappable(
        onTap: () async => onTap(),
        borderRadius: BorderRadius.circular(modernControlHeight / 2),
        child: Container(
          height: modernControlHeight,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: SailTheme.of(context).colors.backgroundSecondary,
            borderRadius: BorderRadius.circular(modernControlHeight / 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SailStatusDot(tone: tone),
              const SizedBox(width: 8),
              Flexible(child: ModernText(text)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The round notifications button.
class ModernBell extends StatelessWidget {
  const ModernBell({super.key});

  @override
  Widget build(BuildContext context) {
    if (!GetIt.I.isRegistered<NotificationProvider>()) {
      return const SizedBox.shrink();
    }
    return Builder(
      builder: (context) => ModernRoundButton(
        key: const ValueKey('top_bar_bell'),
        icon: SailSVGAsset.bell,
        tooltip: 'Notifications',
        onTap: () => showNotificationMenu(context, GetIt.I.get<NotificationProvider>()),
      ),
    );
  }
}

/// A phone page over the floating tab [bar]. The page fades out above the bar. A null [bar] shows the page alone.
class ModernTabPage extends StatelessWidget {
  final Widget? bar;
  final Widget child;

  const ModernTabPage({super.key, required this.bar, required this.child});

  @override
  Widget build(BuildContext context) {
    final background = SailTheme.of(context).colors.background;
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: child),
              if (bar != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: modernPhoneInsets.bottom + 24,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          stops: [modernPhoneInsets.bottom / (modernPhoneInsets.bottom + 24), 1],
                          colors: [background, background.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (bar case final bar?)
          SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 12),
            child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 0), child: bar),
          ),
      ],
    );
  }
}
