import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:sail_ui/sail_ui.dart';

class InlineTabBar extends StatefulWidget {
  final List<TabItem> tabs;
  final int initialIndex;
  final int? selectedIndex;
  final void Function(int)? onTabChanged;
  final Widget? endWidget;
  final bool secondary;

  /// Sits at the left of the tab strip and moves the strip to the right, as in a card head.
  final Widget? leading;

  const InlineTabBar({
    super.key,
    required this.tabs,
    this.initialIndex = 0,
    this.selectedIndex,
    this.onTabChanged,
    this.endWidget,
    this.secondary = false,
    this.leading,
  });

  @override
  State<InlineTabBar> createState() => InlineTabBarState();
}

class InlineTabBarState extends State<InlineTabBar> {
  late int _selectedIndex;
  String? _selectedSubItem;
  final Map<String, MenuController> _menuControllers = {};

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.selectedIndex ?? widget.initialIndex;
  }

  @override
  void didUpdateWidget(covariant InlineTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedIndex != null && widget.selectedIndex != _selectedIndex) {
      setState(() {
        _selectedIndex = widget.selectedIndex!;
        _selectedSubItem = null;
      });
    }
  }

  void setIndex(int index, String? label) {
    if (index >= 0 && index < widget.tabs.length) {
      setState(() {
        _selectedIndex = index;
        _selectedSubItem = label;
      });
      widget.onTabChanged?.call(index);
    } else {
      throw Exception(
        'Index out of bounds: index=$index, tabs.length=${widget.tabs.length}',
      );
    }
  }

  // Method to force rebuild when dropdown selection changes
  void refreshState() {
    setState(() {});
  }

  bool _isSelected(int index) =>
      index == _selectedIndex && (widget.tabs[index] is MultiSelectTabItem) == (_selectedSubItem != null);

  Widget _selectedChild() {
    final tab = widget.tabs[_selectedIndex];
    if (tab is MultiSelectTabItem && _selectedSubItem != null) {
      return tab.items.firstWhere((item) => item.label == _selectedSubItem).child;
    }
    return tab.child;
  }

  Widget _tab(BuildContext context, int index, {({bool left, bool right})? folder}) {
    final theme = SailTheme.of(context);
    final tab = widget.tabs[index];
    final isSelected = _isSelected(index);

    if (tab is MultiSelectTabItem) {
      final menu = _menuControllers[tab.title] ??= MenuController();
      return MenuAnchor(
        controller: menu,
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(theme.colors.backgroundSecondary),
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          shadowColor: const WidgetStatePropertyAll(Colors.black26),
          elevation: const WidgetStatePropertyAll(4),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: theme.chrome.radius,
              side: BorderSide(color: theme.colors.border),
            ),
          ),
        ),
        menuChildren: [
          SailMenu(
            items: tab.items
                .map(
                  (item) => SailMenuItem(
                    onSelected: () {
                      setIndex(index, item.label);
                      item.onTap?.call();
                      menu.close();
                    },
                    child: SailText.primary13(item.label),
                  ),
                )
                .toList(),
          ),
        ],
        builder: (context, controller, child) => SailTabItem(
          label: isSelected ? _selectedSubItem! : tab.label,
          isSelected: isSelected,
          icon: tab.icon,
          onIconTap: tab.onIconTap,
          secondary: widget.secondary,
          folder: folder,
          onTap: () => controller.isOpen ? controller.close() : controller.open(),
          withDropdown: true,
        ),
      );
    }

    return SailTabItem(
      label: tab.label,
      isSelected: isSelected,
      icon: tab.icon,
      onIconTap: tab.onIconTap,
      secondary: widget.secondary,
      onLabelChanged: tab.onLabelChanged,
      leading: tab.leading,
      folder: folder,
      onTap: () {
        setIndex(index, null);
        tab.onTap?.call();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (theme.chrome.folderTabs) {
      return _folder(context, theme);
    }
    final v2 = theme.isBitwindowV2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (widget.leading != null) ...[
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: widget.leading,
                ),
              ),
              const SizedBox(width: SailStyleValues.padding12),
            ],
            Flexible(
              child: Container(
                padding: v2 ? const EdgeInsets.all(3) : const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                decoration: BoxDecoration(
                  color: v2
                      ? theme.colors.formField
                      : widget.secondary
                      ? context.sailTheme.colors.background
                      : context.sailTheme.colors.backgroundSecondary,
                  borderRadius: theme.chrome.radius,
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SailRow(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: List.generate(widget.tabs.length, (index) => _tab(context, index)),
                  ),
                ),
              ),
            ),
            if (widget.endWidget != null) widget.endWidget!,
          ],
        ),
        SizedBox(
          height: v2 ? SailStyleValues.padding12 : SailStyleValues.padding16,
        ),
        Expanded(child: _selectedChild()),
      ],
    );
  }

  Widget _folder(BuildContext context, SailThemeData theme) => _FolderFrame(
    count: widget.tabs.length,
    selected: List.generate(widget.tabs.length, _isSelected).indexOf(true),
    tab: (index, edges) => _tab(context, index, folder: edges),
    leading: widget.leading,
    endWidget: widget.endWidget,
    child: _selectedChild(),
  );
}

/// Folder tabs on a framed pane that holds [child]; the caller keeps the selection.
class SailFolderTabs extends StatelessWidget {
  final List<String> labels;
  final int activeIndex;
  final ValueChanged<int> onSelect;
  final Widget? endWidget;

  /// True puts [endWidget] right after the tabs, false at the right edge.
  final bool endAfterTabs;
  final Widget child;

  const SailFolderTabs({
    super.key,
    required this.labels,
    required this.activeIndex,
    required this.onSelect,
    this.endWidget,
    this.endAfterTabs = false,
    required this.child,
  });

  /// True inside the pane of folder tabs, which already frames and pads its content.
  static bool inPane(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_FolderPane>() != null;

  @override
  Widget build(BuildContext context) => _FolderFrame(
    count: labels.length,
    selected: activeIndex,
    tab: (index, edges) => SailTabItem(
      label: labels[index],
      isSelected: index == activeIndex,
      onTap: () => onSelect(index),
      folder: edges,
    ),
    endWidget: endWidget,
    endAfterTabs: endAfterTabs,
    child: child,
  );
}

/// Marks the content of a folder pane.
class _FolderPane extends InheritedWidget {
  const _FolderPane({required super.child});

  @override
  bool updateShouldNotify(_FolderPane old) => false;
}

/// A row of folder tabs on the framed pane below; the selected tab opens into it.
class _FolderFrame extends StatelessWidget {
  final int count;
  final int selected;
  final Widget Function(int index, ({bool left, bool right}) edges) tab;
  final Widget? leading;
  final Widget? endWidget;
  final bool endAfterTabs;
  final Widget child;

  const _FolderFrame({
    required this.count,
    required this.selected,
    required this.tab,
    this.leading,
    this.endWidget,
    this.endAfterTabs = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final edge = _FolderEdge.of(theme);
    final last = count - 1;
    final cornerPadding = EdgeInsets.only(bottom: edge.width + _folderOverlap + 3);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The selected tab's foot hangs below this row, under the pane that paints over it.
        _PixelBox(
          trim: _folderOverlap,
          child: Stack(
            children: [
              // The pane's top line; the selected tab paints over it.
              Positioned(
                left: 0,
                right: 0,
                bottom: _folderOverlap,
                height: edge.width,
                child: ColoredBox(color: edge.light),
              ),
              LayoutBuilder(
                builder: (context, constraints) => Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // The leading widget takes its own whole-pixel width, up to half the row.
                    if (leading != null) ...[
                      Padding(
                        padding: cornerPadding,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
                          child: _PixelBox(child: IntrinsicWidth(child: leading)),
                        ),
                      ),
                      const SizedBox(width: SailStyleValues.padding12),
                    ],
                    Flexible(
                      fit: endAfterTabs ? FlexFit.loose : FlexFit.tight,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        widthFactor: endAfterTabs ? 1 : null,
                        child: _FolderStrip(
                          cornerPadding: cornerPadding,
                          tabs: [
                            for (var i = 0; i <= last; i++)
                              tab(i, (left: i != selected + 1 || selected < 0, right: i == selected || i == last)),
                          ],
                        ),
                      ),
                    ),
                    if (endWidget != null)
                      Padding(
                        padding: cornerPadding.copyWith(
                          left: endAfterTabs ? SailStyleValues.padding32 : SailStyleValues.padding08,
                        ),
                        child: endWidget,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            padding: EdgeInsets.all(theme.chrome.density.cardPadding),
            decoration: BoxDecoration(
              color: edge.pane,
              border: Border(
                left: BorderSide(color: edge.light, width: edge.width),
                right: BorderSide(color: edge.dark, width: edge.width),
                bottom: BorderSide(color: edge.dark, width: edge.width),
              ),
            ),
            child: _FolderPane(child: child),
          ),
        ),
      ],
    );
  }
}

/// The scrolling row of folder tabs, with scroll arrows when the tabs overflow.
class _FolderStrip extends StatefulWidget {
  final List<Widget> tabs;
  final EdgeInsets cornerPadding;

  const _FolderStrip({required this.tabs, required this.cornerPadding});

  @override
  State<_FolderStrip> createState() => _FolderStripState();
}

class _FolderStripState extends State<_FolderStrip> {
  final _scroll = ScrollController();
  bool _overflow = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _step(double direction) {
    final position = _scroll.position;
    final target = position.pixels + direction * position.viewportDimension * 0.6;
    _scroll.animateTo(
      target.clamp(0, position.maxScrollExtent),
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Flexible(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (n) {
              final overflow = n.metrics.maxScrollExtent > 0;
              if (overflow != _overflow) {
                setState(() => _overflow = overflow);
              }
              return false;
            },
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: widget.tabs,
              ),
            ),
          ),
        ),
        if (_overflow)
          Padding(
            padding: widget.cornerPadding.copyWith(left: SailStyleValues.padding04),
            child: ListenableBuilder(
              listenable: _scroll,
              builder: (context, _) {
                final p = _scroll.hasClients ? _scroll.position : null;
                final atStart = p == null || p.pixels <= 0;
                final atEnd = p == null || p.pixels >= p.maxScrollExtent;
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ScrollArrow(icon: SailSVGAsset.chevronLeft, onTap: atStart ? null : () => _step(-1)),
                    _ScrollArrow(icon: SailSVGAsset.chevronRight, onTap: atEnd ? null : () => _step(1)),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

/// A small raised button that scrolls the tab strip.
class _ScrollArrow extends StatelessWidget {
  final SailSVGAsset icon;
  final VoidCallback? onTap;

  const _ScrollArrow({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final edge = _FolderEdge.of(theme);
    final light = BorderSide(color: edge.light, width: edge.width);
    final dark = BorderSide(color: edge.dark, width: edge.width);
    return MouseRegion(
      cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: edge.tab,
            border: Border(top: light, left: light, right: dark, bottom: dark),
          ),
          alignment: Alignment.center,
          child: SailSVG.fromAsset(
            icon,
            width: 10,
            color: onTap == null ? theme.colors.textSecondary.withValues(alpha: 0.4) : theme.colors.text,
          ),
        ),
      ),
    );
  }
}

/// Sizes its child up to whole pixels, less [trim] at the bottom that the child overhangs.
class _PixelBox extends SingleChildRenderObjectWidget {
  final double trim;

  const _PixelBox({this.trim = 0, required super.child});

  @override
  _RenderPixelBox createRenderObject(BuildContext context) => _RenderPixelBox(trim);

  @override
  void updateRenderObject(BuildContext context, _RenderPixelBox renderObject) => renderObject.trim = trim;
}

class _RenderPixelBox extends RenderProxyBox {
  _RenderPixelBox(this._trim);

  double _trim;
  set trim(double value) {
    if (value != _trim) {
      _trim = value;
      markNeedsLayout();
    }
  }

  Size _round(Size child, BoxConstraints constraints) =>
      constraints.constrain(Size(child.width.ceilToDouble(), child.height.ceilToDouble() - _trim));

  @override
  Size computeDryLayout(BoxConstraints constraints) => _round(child!.getDryLayout(constraints.loosen()), constraints);

  @override
  void performLayout() {
    child!.layout(constraints.loosen(), parentUsesSize: true);
    size = _round(child!.size, constraints);
  }
}

/// How far the selected folder tab reaches below the pane's top line.
const double _folderOverlap = 1;

/// Colours and line width of a folder tab and its pane.
class _FolderEdge {
  final Color light;
  final Color dark;
  final double width;
  final Color pane;
  final Color tab;
  final Color hover;

  const _FolderEdge({
    required this.light,
    required this.dark,
    required this.width,
    required this.pane,
    required this.tab,
    required this.hover,
  });

  factory _FolderEdge.of(SailThemeData theme) {
    final colors = theme.colors;
    final bevel = theme.chrome.bevel;
    if (bevel != null) {
      return _FolderEdge(
        light: bevel.light,
        dark: bevel.dark,
        width: bevel.width,
        pane: colors.background,
        tab: colors.background,
        hover: colors.background,
      );
    }
    return _FolderEdge(
      light: colors.border,
      dark: colors.border,
      width: 1,
      pane: colors.backgroundSecondary,
      tab: Color.lerp(colors.background, colors.border, 0.2)!,
      hover: colors.primaryButtonHover,
    );
  }
}

/// One tab in a strip. Pass [onLabelChanged] to let the selected tab be renamed.
class SailTabItem extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final SailSVGAsset? icon;
  final VoidCallback? onIconTap;
  final bool isSelected;
  final bool withDropdown;
  final bool secondary;
  final ValueChanged<String>? onLabelChanged;
  final Widget? leading;
  final Widget? trailing;

  /// Draws a folder tab with the side edges set here.
  final ({bool left, bool right})? folder;

  const SailTabItem({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.icon,
    this.onIconTap,
    this.withDropdown = false,
    this.secondary = false,
    this.onLabelChanged,
    this.leading,
    this.trailing,
    this.folder,
  });

  Widget _content(BuildContext context, Color labelColor, {required bool bold}) {
    final theme = SailTheme.of(context);
    final v2 = theme.isBitwindowV2;
    final inFolder = folder != null;
    final textScaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2);
    // Set in full, so the rename field and the plain label lay out the same.
    final folderStyle = SailStyleValues.thirteen.copyWith(
      color: labelColor,
      fontFamily: theme.chrome.textFamily(),
      height: 1.3,
      letterSpacing: 0,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leading != null) ...[
          leading!,
          const SizedBox(width: SailStyleValues.padding04),
        ],
        // A folder tab keeps its renameable label when unselected, so its size never changes.
        if (onLabelChanged != null && (isSelected || inFolder))
          IgnorePointer(
            ignoring: !isSelected,
            child: SailEditableText(
              value: label,
              onSubmitted: onLabelChanged!,
              showPencil: false,
              editOnDoubleTap: true,
              style: inFolder
                  ? folderStyle
                  : SailStyleValues.thirteen.copyWith(
                      color: labelColor,
                      fontWeight: bold ? FontWeight.w600 : null,
                    ),
            ),
          )
        else if (inFolder)
          // The strut matches the rename field's line height.
          Text(
            label,
            maxLines: 1,
            textScaler: textScaler,
            strutStyle: StrutStyle.fromTextStyle(folderStyle, forceStrutHeight: true),
            style: folderStyle,
          )
        else if (v2)
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: textScaler,
            style: SailStyleValues.thirteen.copyWith(
              color: labelColor,
              fontWeight: bold && isSelected ? FontWeight.w600 : null,
              fontFamily: theme.chrome.textFamily(),
            ),
          )
        else
          SailText.primary13(label, color: labelColor, bold: false),
        if (trailing != null) ...[
          const SizedBox(width: SailStyleValues.padding08),
          trailing!,
        ],
        if (icon != null) const SizedBox(width: SailStyleValues.padding04),
        if (icon != null)
          GestureDetector(
            onTap: onIconTap,
            child: SailSVG.fromAsset(icon!, color: labelColor, height: 13),
          )
        else if (withDropdown)
          SailSVG.fromAsset(
            SailSVGAsset.chevronDown,
            color: labelColor,
            width: 18,
            // No taller than the label line, so a dropdown folder tab matches the others.
            height: inFolder ? 16 : 18,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final v2 = theme.isBitwindowV2;
    final labelColor = v2 || folder != null
        ? (isSelected ? theme.colors.text : theme.colors.textSecondary)
        : isSelected
        ? context.sailTheme.colors.activeNavText
        : context.sailTheme.colors.inactiveSubNavText;
    if (folder != null) {
      return _FolderTab(item: this, content: _content(context, labelColor, bold: false));
    }
    return InkWell(
      onTap: onTap,
      borderRadius: v2 ? theme.chrome.radiusSmall : null,
      child: Container(
        padding: EdgeInsets.symmetric(
          vertical: v2 ? 6 : SailStyleValues.padding04,
          horizontal: SailStyleValues.padding12,
        ),
        decoration: v2
            ? BoxDecoration(
                color: isSelected ? theme.colors.backgroundSecondary : Colors.transparent,
                borderRadius: theme.chrome.radiusSmall,
              )
            : theme.chrome.terminalStyle
            ? BoxDecoration(
                color: Colors.transparent,
                borderRadius: theme.chrome.radiusSmall,
                border: Border(
                  bottom: BorderSide(
                    color: isSelected ? context.sailTheme.colors.activeNavText : Colors.transparent,
                    width: 2.0,
                  ),
                ),
              )
            : BoxDecoration(
                color: isSelected
                    ? (secondary ? context.sailTheme.colors.backgroundSecondary : context.sailTheme.colors.background)
                    : Colors.transparent,
                borderRadius: theme.chrome.radius,
              ),
        child: _content(context, labelColor, bold: v2),
      ),
    );
  }
}

/// A folder tab: raised and open at the bottom when selected, lower and shaded when not.
class _FolderTab extends StatefulWidget {
  final SailTabItem item;
  final Widget content;

  const _FolderTab({required this.item, required this.content});

  @override
  State<_FolderTab> createState() => _FolderTabState();
}

class _FolderTabState extends State<_FolderTab> {
  bool _hovered = false;
  bool _focused = false;

  void _activate() => widget.item.onTap();

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final edge = _FolderEdge.of(theme);
    final selected = widget.item.isSelected;
    final edges = widget.item.folder!;
    final bevelled = theme.chrome.beveled;
    final w = edge.width;
    final sink = w + _folderOverlap;

    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hovered = v),
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _activate()),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(onInvoke: (_) => _activate()),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _activate,
        child: Padding(
          // The selected tab stands 2px taller and reaches down past the pane line.
          padding: selected ? EdgeInsets.zero : EdgeInsets.only(top: 2, bottom: sink),
          child: CustomPaint(
            painter: _FolderTabPainter(
              fill: selected
                  ? edge.pane
                  : _hovered
                  ? edge.hover
                  : edge.tab,
              light: edge.light,
              dark: edge.dark,
              width: w,
              left: edges.left || bevelled,
              right: edges.right || bevelled,
              foot: selected && bevelled ? sink : 0,
            ),
            child: Padding(
              // The selected label sits 1px higher than the others.
              padding: EdgeInsets.fromLTRB(w + 7, w + (selected ? 3 : 2), w + 7, selected ? 3 + sink : 2),
              child: CustomPaint(
                foregroundPainter: _focused ? _FocusRectPainter(theme.colors.text) : null,
                child: _PixelBox(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                    child: widget.content,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fills a folder tab and draws its top and side edges.
class _FolderTabPainter extends CustomPainter {
  final Color fill;
  final Color light;
  final Color dark;
  final double width;
  final bool left;
  final bool right;

  /// Height at the bottom where the right edge gives way to the pane's top line.
  final double foot;

  const _FolderTabPainter({
    required this.fill,
    required this.light,
    required this.dark,
    required this.width,
    required this.left,
    required this.right,
    this.foot = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = fill);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, width), Paint()..color = light);
    if (left) {
      canvas.drawRect(Rect.fromLTWH(0, 0, width, size.height), Paint()..color = light);
    }
    if (right) {
      final x = size.width - width;
      canvas.drawRect(Rect.fromLTWH(x, 0, width, size.height - foot), Paint()..color = dark);
      if (foot > 0) {
        canvas.drawRect(Rect.fromLTWH(x, size.height - foot, width, width), Paint()..color = light);
      }
    }
  }

  @override
  bool shouldRepaint(_FolderTabPainter old) =>
      fill != old.fill ||
      light != old.light ||
      dark != old.dark ||
      width != old.width ||
      left != old.left ||
      right != old.right ||
      foot != old.foot;
}

/// A dotted keyboard focus rectangle.
class _FocusRectPainter extends CustomPainter {
  final Color color;

  const _FocusRectPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 2) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, 1), paint);
      canvas.drawRect(Rect.fromLTWH(x, size.height - 1, 1, 1), paint);
    }
    for (var y = 2.0; y < size.height - 1; y += 2) {
      canvas.drawRect(Rect.fromLTWH(0, y, 1, 1), paint);
      canvas.drawRect(Rect.fromLTWH(size.width - 1, y, 1, 1), paint);
    }
  }

  @override
  bool shouldRepaint(_FocusRectPainter old) => color != old.color;
}

class SingleTabItem extends TabItem {
  const SingleTabItem({
    required super.label,
    required super.child,
    super.onTap,
    super.icon,
    super.onIconTap,
    super.onLabelChanged,
    super.leading,
  });
}

class MultiSelectTabItem extends TabItem {
  final String title; // The display title (e.g. "Tools")
  final List<TabItem> items;

  const MultiSelectTabItem({required this.title, required this.items})
    : super(
        label: title, // Use the title as the label
        child: const SizedBox(), // Not used since we handle content differently
      );
}

class TabItem {
  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final SailSVGAsset? icon;
  final VoidCallback? onIconTap;

  /// Set to make the tab's label renameable while it is selected.
  final ValueChanged<String>? onLabelChanged;

  /// Small widget drawn before the label, e.g. a state dot.
  final Widget? leading;

  const TabItem({
    required this.label,
    required this.child,
    this.onTap,
    this.icon,
    this.onIconTap,
    this.onLabelChanged,
    this.leading,
  });
}
