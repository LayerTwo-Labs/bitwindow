import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// One entry in a settings side nav.
class SailSettingsSection {
  final String label;
  final WidgetBuilder builder;

  /// The icon and the current value, for a list that shows them.
  final SailSVGAsset? icon;
  final String Function(BuildContext context)? summary;

  const SailSettingsSection({required this.label, required this.builder, this.icon, this.summary});
}

/// Settings shell: page header, side nav, and the selected section.
class SailSettingsScaffold extends StatelessWidget {
  final String subtitle;
  final List<SailSettingsSection> sections;
  final int selectedIndex;
  final ValueChanged<int> onSectionSelected;

  /// On a phone, each new value opens the selected section in place of the section list. Zero opens nothing.
  final int phoneOpenRequest;

  const SailSettingsScaffold({
    super.key,
    required this.subtitle,
    required this.sections,
    required this.selectedIndex,
    required this.onSectionSelected,
    this.phoneOpenRequest = 0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final index = selectedIndex.clamp(0, sections.length - 1);

    if (SailStyleValues.phoneLayout(context)) {
      return _PhoneSettings(
        subtitle: subtitle,
        sections: sections,
        selectedIndex: index,
        onSectionSelected: onSectionSelected,
        openRequest: phoneOpenRequest,
      );
    }

    return Container(
      color: theme.colors.background,
      padding: EdgeInsets.all(SailStyleValues.padding12),
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SailRow(
              spacing: SailStyleValues.padding12,
              children: [
                SailText.primary20('Settings', bold: true),
                SailText.secondary13(subtitle),
              ],
            ),
            const SailSpacing(SailStyleValues.padding12),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SideNav(
                    width: 200,
                    items: sections.map((s) => SideNavItem(label: s.label)).toList(),
                    selectedIndex: index,
                    onItemSelected: onSectionSelected,
                  ),
                  SailSpacing(SailStyleValues.padding12),
                  Expanded(child: sections[index].builder(context)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The phone settings: a panel with a row per section. A row opens its section as a page with a back row.
class _PhoneSettings extends StatefulWidget {
  final String subtitle;
  final List<SailSettingsSection> sections;
  final int selectedIndex;
  final ValueChanged<int> onSectionSelected;
  final int openRequest;

  const _PhoneSettings({
    required this.subtitle,
    required this.sections,
    required this.selectedIndex,
    required this.onSectionSelected,
    required this.openRequest,
  });

  @override
  State<_PhoneSettings> createState() => _PhoneSettingsState();
}

class _PhoneSettingsState extends State<_PhoneSettings> {
  late bool _open = widget.openRequest > 0;

  @override
  void didUpdateWidget(_PhoneSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedIndex != oldWidget.selectedIndex || widget.openRequest != oldWidget.openRequest) {
      _open = true;
    }
  }

  void _select(int index) {
    widget.onSectionSelected(index);
    setState(() => _open = true);
  }

  void _back() => setState(() => _open = false);

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final section = widget.sections[widget.selectedIndex];

    if (_open) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            _back();
          }
        },
        child: ColoredBox(
          color: theme.colors.background,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SailTappable(
                key: const Key('settings-back'),
                onTap: () async => _back(),
                child: SizedBox(
                  height: 44,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding12),
                    child: Row(
                      children: [
                        SailSVG.fromAsset(SailSVGAsset.chevronLeft, color: theme.colors.text, width: 16),
                        const SailSpacing(SailStyleValues.padding08),
                        SailText.primary15(section.label, bold: true),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: SailStyleValues.padding12),
                  child: SelectionArea(child: section.builder(context)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ColoredBox(
      color: theme.colors.background,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SailStyleValues.padding12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SailText.primary18('Settings'),
            const SailSpacing(SailStyleValues.padding04),
            SailText.secondary13(widget.subtitle),
            const SailSpacing(SailStyleValues.padding12),
            SailStatList(
              children: [
                for (var i = 0; i < widget.sections.length; i++)
                  SailTappable(
                    onTap: () async => _select(i),
                    child: SizedBox(
                      height: 44,
                      child: Row(
                        children: [
                          Expanded(child: SailText.primary13(widget.sections[i].label)),
                          SailSVG.fromAsset(SailSVGAsset.chevronRight, color: theme.colors.textTertiary, width: 16),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Scrollable body of one settings section, holding [SailSettingsGroup]s.
class SailSettingsBody extends StatelessWidget {
  final List<Widget> children;

  /// Room for a [BottomActionBar] drawn over the body.
  final double bottomPadding;

  const SailSettingsBody({
    super.key,
    required this.children,
    this.bottomPadding = SailStyleValues.padding32,
  });

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    }
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 820),
        child: SailColumn(
          spacing: SailStyleValues.padding16,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}

/// Titled panel holding [SailSettingsRow]s, divided by 1px lines.
class SailSettingsGroup extends StatelessWidget {
  final String? title;
  final String? description;
  final List<Widget> children;

  const SailSettingsGroup({
    super.key,
    this.title,
    this.description,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (!theme.isClassic) {
      final panel = context.findAncestorWidgetOfExactType<ModernPanel>()?.title;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final heading? when heading != panel) ModernGroupTitle(heading),
          if (description case final description?)
            ModernText(description, size: 14, maxLines: 8, color: theme.colors.textSecondary),
          ...children,
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(Container(height: 1, color: theme.colors.divider));
      }
      rows.add(children[i]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          SailText.primary13(title!, bold: true),
          const SailSpacing(SailStyleValues.padding04),
        ],
        if (description != null) ...[
          SailText.secondary12(description!),
          const SailSpacing(SailStyleValues.padding08),
        ],
        ClipRRect(
          borderRadius: theme.chrome.radiusLarge,
          child: DecoratedBox(
            decoration: theme.chrome.panel(theme.colors),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
          ),
        ),
      ],
    );
  }
}

/// One setting: label and optional description on the left, control on the
/// right. [child] puts a wide control on its own line below.
class SailSettingsRow extends StatelessWidget {
  final String label;
  final String? description;
  final Color? descriptionColor;
  final Widget? leading;
  final Widget? trailing;

  /// Marks a [trailing] that a narrow panel puts below the label.
  final bool wideTrailing;
  final Widget? child;
  final bool destructive;
  final VoidCallback? onTap;

  const SailSettingsRow({
    super.key,
    required this.label,
    this.description,
    this.descriptionColor,
    this.leading,
    this.trailing,
    this.wideTrailing = false,
    this.child,
    this.destructive = false,
    this.onTap,
  });

  Widget _modern(SailColor colors) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 12,
            children: [
              ?leading,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    ModernText(label, maxLines: 2, color: destructive ? colors.error : null),
                    if (description case final description?)
                      ModernText(description, size: 14, maxLines: 12, color: descriptionColor ?? colors.textSecondary),
                  ],
                ),
              ),
              if (!wideTrailing) ?trailing,
            ],
          ),
          if (wideTrailing) ?trailing,
          ?child,
        ],
      ),
    );
    final onTap = this.onTap;
    return onTap == null
        ? content
        : SailTappable(onTap: () async => onTap(), borderRadius: BorderRadius.circular(12), child: content);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (!theme.isClassic) {
      return _modern(theme.colors);
    }

    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (leading != null) ...[leading!, const SailSpacing(SailStyleValues.padding12)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailText.primary13(label, color: destructive ? theme.colors.error : null),
              if (description != null) ...[
                const SailSpacing(2),
                SailText.secondary12(description!, color: descriptionColor),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SailSpacing(SailStyleValues.padding16), trailing!],
      ],
    );

    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: SailStyleValues.padding16,
        vertical: SailStyleValues.padding12,
      ),
      child: child == null
          ? head
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                head,
                const SailSpacing(SailStyleValues.padding08),
                child!,
              ],
            ),
    );

    if (onTap == null) {
      return content;
    }

    return InkWell(onTap: onTap, child: content);
  }
}
