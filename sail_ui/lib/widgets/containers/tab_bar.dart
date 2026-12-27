import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:sail_ui/sail_ui.dart';

class InlineTabBar extends StatefulWidget {
  final List<TabItem> tabs;
  final int initialIndex;
  final int? selectedIndex;
  final void Function(int)? onTabChanged;
  final Widget? endWidget;

  /// Sits at the left of the tab strip and moves the strip to the right, as in a card head.
  final Widget? leading;

  /// Shows only the open tab, with no tab strip. Folder tabs ignore it.
  final bool hideStrip;

  const InlineTabBar({
    super.key,
    required this.tabs,
    this.initialIndex = 0,
    this.selectedIndex,
    this.onTabChanged,
    this.endWidget,
    this.leading,
    this.hideStrip = false,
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
    final selected = widget.selectedIndex;
    if (selected != null) {
      if (selected != _selectedIndex) {
        setState(() {
          _selectedIndex = selected;
          _selectedSubItem = null;
        });
      }
      return;
    }
    final label = _selectedSubItem ?? oldWidget.tabs.elementAtOrNull(_selectedIndex)?.label;
    final kept = tabSelectionForLabel(widget.tabs, label);
    if (kept != (index: _selectedIndex, subItem: _selectedSubItem)) {
      _selectedIndex = kept.index;
      _selectedSubItem = kept.subItem;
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
      return (tab.items.where((item) => item.label == _selectedSubItem).firstOrNull ?? tab).child;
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
    if (widget.hideStrip) {
      return _selectedChild();
    }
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
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: theme.colors.formField,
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
        const SizedBox(height: SailStyleValues.padding12),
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
                child: ColoredBox(color: edge.line),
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
                left: BorderSide(color: edge.line, width: edge.width),
                right: BorderSide(color: edge.line, width: edge.width),
                bottom: BorderSide(color: edge.line, width: edge.width),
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
    final side = BorderSide(color: edge.line, width: edge.width);
    return MouseRegion(
      cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: edge.tab,
            border: Border.fromBorderSide(side),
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
  final Color line;
  final double width;
  final Color pane;
  final Color tab;
  final Color hover;

  const _FolderEdge({
    required this.line,
    required this.width,
    required this.pane,
    required this.tab,
    required this.hover,
  });

  factory _FolderEdge.of(SailThemeData theme) {
    final colors = theme.colors;
    return _FolderEdge(
      line: colors.border,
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
    this.onLabelChanged,
    this.leading,
    this.trailing,
    this.folder,
  });

  Widget _content(BuildContext context, Color labelColor, {required bool bold}) {
    final theme = SailTheme.of(context);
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
        else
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
          ),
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
    final labelColor = isSelected ? theme.colors.text : theme.colors.textSecondary;
    if (folder != null) {
      return SelectionContainer.disabled(
        child: _FolderTab(item: this, content: _content(context, labelColor, bold: false)),
      );
    }
    return SelectionContainer.disabled(
      child: InkWell(
        onTap: onTap,
        mouseCursor: SystemMouseCursors.click,
        borderRadius: theme.chrome.radiusSmall,
        child: Container(
          padding: const EdgeInsets.symmetric(
            vertical: 6,
            horizontal: SailStyleValues.padding12,
          ),
          decoration: BoxDecoration(
            color: isSelected ? theme.colors.backgroundSecondary : Colors.transparent,
            borderRadius: theme.chrome.radiusSmall,
          ),
          child: _content(context, labelColor, bold: true),
        ),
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
              line: edge.line,
              width: w,
              left: edges.left,
              right: edges.right,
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
  final Color line;
  final double width;
  final bool left;
  final bool right;

  const _FolderTabPainter({
    required this.fill,
    required this.line,
    required this.width,
    required this.left,
    required this.right,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = fill);
    final paint = Paint()..color = line;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, width), paint);
    if (left) {
      canvas.drawRect(Rect.fromLTWH(0, 0, width, size.height), paint);
    }
    if (right) {
      canvas.drawRect(
        Rect.fromLTWH(size.width - width, 0, width, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_FolderTabPainter old) =>
      fill != old.fill || line != old.line || width != old.width || left != old.left || right != old.right;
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

/// The tab and the menu item in [tabs] that show [label]. The first tab when no tab shows it.
({int index, String? subItem}) tabSelectionForLabel(List<TabItem> tabs, String? label) {
  for (final (index, tab) in tabs.indexed) {
    if (tab is MultiSelectTabItem) {
      if (tab.items.any((item) => item.label == label)) {
        return (index: index, subItem: label);
      }
    } else if (tab.label == label) {
      return (index: index, subItem: null);
    }
  }
  return (index: 0, subItem: null);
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
