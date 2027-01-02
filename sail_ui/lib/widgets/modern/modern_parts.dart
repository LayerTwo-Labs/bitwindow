import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:sail_ui/sail_ui.dart';

/// The corner radius of a card.
const double modernCardRadius = 20;

/// The space inside a card.
const double modernCardPadding = 20;

/// The space around the page.
const double modernPageMargin = 24;

/// The space around a page below the top bar of the desktop shell.
const EdgeInsets modernDesktopInsets = EdgeInsets.fromLTRB(modernPageMargin, 0, modernPageMargin, modernPageMargin);

/// The space around a page between the bars of the phone shell.
const EdgeInsets modernPhoneInsets = EdgeInsets.fromLTRB(modernGap, 8, modernGap, modernGap);

/// The space between two cards.
const double modernGap = 16;

/// The widest main column.
const double modernColumnWidth = 760;

/// The narrowest window that shows the right column of a page.
const double modernTwoColumnWindow = 1100;

/// The height of the controls of the top bar.
const double modernControlHeight = 44;

/// One line of text in the interface font.
class ModernText extends StatelessWidget {
  final String text;
  final double size;
  final bool bold;
  final Color? color;
  final TextAlign? align;
  final int maxLines;

  const ModernText(
    this.text, {
    super.key,
    this.size = 16,
    this.bold = false,
    this.color,
    this.align,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return (maxLines > 1 && keepWhole(text) != text ? _WholeText.new : Text.new)(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2),
      style: TextStyle(
        fontSize: size,
        height: 1.25,
        fontWeight: bold ? SailStyleValues.boldWeight : SailStyleValues.regularWeight,
        color: color ?? theme.colors.text,
        fontFamily: theme.chrome.textFamily(),
        fontFeatures: theme.chrome.tableFontFeatures,
      ),
    );
  }
}

const _month = 'Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec';
final _unbreakableSpace = RegExp(
  r'(?<=\d) (?=\d)|(?<=\b(?:' + _month + r')[a-z]*) (?=\d)|(?<=\b\d{1,2}) (?=(?:' + _month + r'))',
);
final _unitSlash = RegExp(r'(?<=[A-Za-z])/(?=[A-Za-z])');

/// [text] with no line break in a number with thousand spaces ("6 048"), in a date ("Oct 24", "25 December"), or in a
/// unit with a slash ("BTC/ECX").
String keepWhole(String text) => text.replaceAll(_unbreakableSpace, '\u00A0').replaceAll(_unitSlash, '/\u2060');

/// Shows [data] with [keepWhole], and keeps [data] as the text of the widget and of its semantics.
class _WholeText extends Text {
  const _WholeText(super.data, {super.maxLines, super.overflow, super.textAlign, super.textScaler, super.style});

  @override
  Widget build(BuildContext context) {
    final defaults = DefaultTextStyle.of(context);
    final registrar = SelectionContainer.maybeOf(context);
    Widget paragraph = RichText(
      text: TextSpan(text: keepWhole(data!), style: defaults.style.merge(style)),
      textAlign: textAlign ?? defaults.textAlign ?? TextAlign.start,
      maxLines: maxLines,
      overflow: overflow ?? defaults.overflow,
      textScaler: textScaler ?? MediaQuery.textScalerOf(context),
      textWidthBasis: defaults.textWidthBasis,
      textHeightBehavior: defaults.textHeightBehavior,
      selectionRegistrar: registrar,
      selectionColor: DefaultSelectionStyle.of(context).selectionColor ?? DefaultSelectionStyle.defaultColor,
    );
    if (registrar != null) {
      paragraph = MouseRegion(
        cursor: DefaultSelectionStyle.of(context).mouseCursor ?? SystemMouseCursors.text,
        child: paragraph,
      );
    }
    return Semantics(
      label: data,
      child: ExcludeSemantics(child: paragraph),
    );
  }
}

/// The title of a card, with an optional link or value at the right.
class ModernCardHead extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const ModernCardHead(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      Expanded(child: ModernText(title, size: 18, bold: true)),
      ?trailing,
    ],
  );
}

/// A card with an optional title.
class ModernCard extends StatelessWidget {
  final String? title;

  /// Shows at the right of the title.
  final Widget? trailing;
  final EdgeInsets padding;
  final Widget child;

  const ModernCard({
    super.key,
    this.title,
    this.trailing,
    this.padding = const EdgeInsets.all(modernCardPadding),
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: SailTheme.of(context).colors.backgroundSecondary,
        borderRadius: BorderRadius.circular(modernCardRadius),
      ),
      child: title == null
          ? child
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ModernCardHead(title, trailing: trailing),
                const SizedBox(height: 8),
                child,
              ],
            ),
    );
  }
}

/// A round button with an icon.
class ModernRoundButton extends StatelessWidget {
  final SailSVGAsset icon;
  final String tooltip;
  final double size;
  final double iconSize;

  /// Fills the circle with the page colour, for a button on a card.
  final bool onCard;
  final Future<void> Function()? onTap;

  const ModernRoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = modernControlHeight,
    this.iconSize = 18,
    this.onCard = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Semantics(
      button: true,
      label: tooltip,
      child: SailTooltip(
        message: tooltip,
        child: SailTappable(
          onTap: onTap,
          borderRadius: BorderRadius.circular(size / 2),
          child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: onCard ? theme.colors.background : theme.colors.backgroundSecondary,
            ),
            child: SailSVG.fromAsset(icon, width: iconSize, height: iconSize, color: theme.colors.text),
          ),
        ),
      ),
    );
  }
}

/// A list row: an icon in a circle, a title, an optional second line, and a chevron.
class ModernRow extends StatelessWidget {
  /// Null, with no [leading], starts the row with its title.
  final SailSVGAsset? icon;
  final Color? iconColor;

  /// Shows in place of the icon.
  final Widget? leading;

  /// Fills the icon circle with the accent colour.
  final bool accent;
  final String title;
  final Color? titleColor;

  /// The most lines of the title.
  final int titleLines;
  final String? subtitle;

  /// The most lines of the subtitle.
  final int subtitleLines;

  /// Gives the title the full width, and puts [trailing] beside the subtitle.
  final bool titleOverValue;

  /// Shows in place of the chevron.
  final Widget? trailing;

  /// Null dims the row, unless [dim] is false.
  final Future<void> Function()? onTap;

  /// False keeps a row with no [onTap] at full strength.
  final bool dim;

  const ModernRow({
    super.key,
    this.icon,
    this.iconColor,
    this.leading,
    this.accent = false,
    required this.title,
    this.titleColor,
    this.titleLines = 2,
    this.subtitle,
    this.subtitleLines = 2,
    this.titleOverValue = false,
    this.trailing,
    required this.onTap,
    this.dim = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final icon = this.icon;
    final leading =
        this.leading ?? (icon == null ? null : ModernIconCircle(icon: icon, color: iconColor, accent: accent));
    final subtitle = this.subtitle;
    final hasSubtitle = subtitle != null && subtitle.isNotEmpty;
    // Each line of an amount shares its line with the text, so that a long second line keeps its room.
    final amount = trailing is ModernAmount ? trailing! as ModernAmount : null;
    final titleText = ModernText(title, color: titleColor, maxLines: titleLines);
    final subtitleText = hasSubtitle
        ? ModernText(subtitle, size: 14, maxLines: subtitleLines, color: theme.colors.textSecondary)
        : null;
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 24 && SailStyleValues.phoneLayout(context);
    Widget line(Widget? text, Widget? value, {CrossAxisAlignment align = CrossAxisAlignment.center}) =>
        amount == null || value == null
        ? Row(
            crossAxisAlignment: align,
            spacing: 12,
            children: [
              Expanded(child: text ?? const SizedBox.shrink()),
              ?value,
            ],
          )
        : _ValueLine(
            alignEnd: align == CrossAxisAlignment.end,
            children: [
              text ?? const SizedBox.shrink(),
              FittedBox(fit: BoxFit.scaleDown, child: value),
            ],
          );
    return SelectionContainer.disabled(
      child: Opacity(
        opacity: onTap == null && dim ? 0.45 : 1,
        child: SailTappable(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                if (leading case final leading?) ...[leading, const SizedBox(width: 12)],
                Expanded(
                  child: amount != null && stacked
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            titleText,
                            FittedBox(fit: BoxFit.scaleDown, child: amount.valueText()),
                            ?subtitleText,
                            if (amount.detail.isNotEmpty) amount.detailText(context),
                          ],
                        )
                      : titleOverValue && (hasSubtitle || trailing != null)
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [titleText, line(subtitleText, amount?.text(context) ?? trailing)],
                        )
                      : amount != null && hasSubtitle && amount.detail.isNotEmpty
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            line(titleText, amount.valueText(), align: CrossAxisAlignment.end),
                            line(subtitleText, amount.detailText(context)),
                          ],
                        )
                      : line(
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [titleText, ?subtitleText],
                          ),
                          amount?.text(context) ?? trailing,
                        ),
                ),
                if (trailing == null || (amount?.chevron ?? false)) ...[
                  const SizedBox(width: 12),
                  SailSVG.fromAsset(
                    SailSVGAsset.chevronRight,
                    width: 14,
                    height: 14,
                    color: theme.colors.textSecondary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A text and a value on one line. The value keeps one line, and gets smaller before the text gets too narrow for its
/// longest word.
class _ValueLine extends MultiChildRenderObjectWidget {
  final bool alignEnd;

  const _ValueLine({required this.alignEnd, required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderValueLine(alignEnd);

  @override
  void updateRenderObject(BuildContext context, _RenderValueLine renderObject) => renderObject.alignEnd = alignEnd;
}

class _RenderValueLine extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, MultiChildLayoutParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, MultiChildLayoutParentData> {
  static const double _gap = 12;

  /// A word longer than this part of the line may break, so that the value keeps some room.
  static const double _maxTextShare = 0.6;

  _RenderValueLine(this._alignEnd);

  bool _alignEnd;
  set alignEnd(bool value) {
    if (value != _alignEnd) {
      _alignEnd = value;
      markNeedsLayout();
    }
  }

  RenderBox get _text => firstChild!;
  RenderBox get _value => lastChild!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! MultiChildLayoutParentData) {
      child.parentData = MultiChildLayoutParentData();
    }
  }

  double _valueWidth(double width) {
    final textMin = min(_text.getMinIntrinsicWidth(double.infinity), width * _maxTextShare);
    return max(0, min(_value.getMaxIntrinsicWidth(double.infinity), width - _gap - textMin));
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _text.getMinIntrinsicWidth(height) + _gap + _value.getMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _text.getMaxIntrinsicWidth(height) + _gap + _value.getMaxIntrinsicWidth(height);

  double _height(double width, double Function(RenderBox child, double width) height) {
    final valueWidth = _valueWidth(width);
    return max(height(_text, width - _gap - valueWidth), height(_value, valueWidth));
  }

  @override
  double computeMinIntrinsicHeight(double width) => _height(width, (child, w) => child.getMinIntrinsicHeight(w));

  @override
  double computeMaxIntrinsicHeight(double width) => _height(width, (child, w) => child.getMaxIntrinsicHeight(w));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final valueSize = _value.getDryLayout(BoxConstraints(maxWidth: _valueWidth(width)));
    final textSize = _text.getDryLayout(BoxConstraints(maxWidth: width - _gap - valueSize.width));
    return constraints.constrain(Size(width, max(textSize.height, valueSize.height)));
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    _value.layout(BoxConstraints(maxWidth: _valueWidth(width)), parentUsesSize: true);
    final textWidth = width - _gap - _value.size.width;
    _text.layout(BoxConstraints(minWidth: textWidth, maxWidth: textWidth), parentUsesSize: true);
    final height = max(_text.size.height, _value.size.height);
    double top(Size child) => _alignEnd ? height - child.height : (height - child.height) / 2;
    (_text.parentData! as MultiChildLayoutParentData).offset = Offset(0, top(_text.size));
    (_value.parentData! as MultiChildLayoutParentData).offset = Offset(
      width - _value.size.width,
      top(_value.size),
    );
    size = constraints.constrain(Size(width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// A row that selects one of more choices. The selected one has a check.
class ModernChoiceRow extends StatelessWidget {
  final SailSVGAsset? icon;
  final Color? iconColor;

  /// Shows in place of the icon.
  final Widget? leading;
  final String title;
  final String? subtitle;
  final int subtitleLines;

  /// Shows before the check.
  final String? value;
  final bool selected;
  final Future<void> Function()? onTap;

  const ModernChoiceRow({
    super.key,
    this.icon,
    this.iconColor,
    this.leading,
    required this.title,
    this.subtitle,
    this.subtitleLines = 2,
    this.value,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: ModernRow(
      icon: icon,
      iconColor: iconColor,
      leading: leading,
      title: title,
      subtitle: subtitle,
      subtitleLines: subtitleLines,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          if (value case final value?) ModernText(value),
          SizedBox.square(
            dimension: 16,
            child: selected ? SailSVG.fromAsset(SailSVGAsset.check, color: SailTheme.of(context).colors.text) : null,
          ),
        ],
      ),
      onTap: onTap,
    ),
  );
}

/// Rows in two columns, or in one column where there is no room for two.
class ModernRowGrid extends StatelessWidget {
  static const double twoColumnWidth = 560;

  final List<Widget> children;

  const ModernRowGrid({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < twoColumnWidth) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
        }
        return Column(
          children: [
            for (var i = 0; i < children.length; i += 2)
              Row(
                children: [
                  Expanded(child: children[i]),
                  const SizedBox(width: modernGap * 2),
                  Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox.shrink()),
                ],
              ),
          ],
        );
      },
    );
  }
}

/// Marks a [ModernPanel] that fills the screen of a phone.
class ModernPage extends InheritedWidget {
  const ModernPage({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ModernPage>() != null;

  /// Opens the panel of [builder] over the whole screen.
  static Future<void> open(BuildContext context, ModernPanelBuilder builder) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (context) => ModernPage(
            child: Scaffold(
              backgroundColor: SailTheme.of(context).colors.backgroundSecondary,
              body: SafeArea(
                child: SailSelectionArea(
                  child: Builder(builder: (context) => builder(context, () async => Navigator.of(context).pop())),
                ),
              ),
            ),
          ),
        ),
      );

  /// True for a page or a sheet over the main screen, also after the window of a phone width got wide.
  static bool covers(BuildContext context) =>
      SailStyleValues.phoneLayout(context) ||
      switch (ModalRoute.of(context)) {
        final route? => !_isMain(route),
        null => false,
      };

  static bool _isMain(Route<dynamic> route) => route.isFirst || route.settings is Page;

  /// Closes every page and sheet over the main screen. A panel beside the page closes alone.
  static Future<void> leave(BuildContext context, Future<void> Function() close) async {
    if (!covers(context)) {
      return close();
    }
    Navigator.of(context, rootNavigator: true).popUntil(_isMain);
  }

  @override
  bool updateShouldNotify(ModernPage oldWidget) => false;
}

/// A side panel: a close button and a title over [children], which scroll.
class ModernPanel extends StatelessWidget {
  static const double _lowPanel = 320;

  final String title;

  /// Null has no close button, for a panel that belongs to the page.
  final Future<void> Function()? close;

  /// The items of a "…" button at the right of the title.
  final List<SailMenuEntity> Function()? menuItems;

  /// Stays under the children while they scroll.
  final Widget? footer;

  /// The children take no input, while an action of the panel runs.
  final bool locked;

  /// An action that must not lose its panel runs. The panel is [locked], and nothing closes it.
  final bool busy;
  final List<Widget> children;

  /// Rows after [children], which build as they scroll into view.
  final IndexedWidgetBuilder? itemBuilder;
  final int itemCount;

  const ModernPanel({
    super.key,
    this.title = '',
    required this.close,
    this.menuItems,
    this.footer,
    this.locked = false,
    this.children = const [],
    this.itemBuilder,
    this.itemCount = 0,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) => _HeldPanel(held: busy, child: _panel(context));

  Widget _panel(BuildContext context) {
    final theme = SailTheme.of(context);
    final page = ModernPage.of(context);
    final column = close == null || ModernColumns.inColumn(context);
    final sheet = !page && !column && SailStyleValues.phoneLayout(context);
    final back = ModernPanelStack.backOf(context);
    if (theme.isClassic) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
          unawaited(close?.call());
        }
      });
    }
    final foot = footer == null ? null : Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: footer);
    final content = LayoutBuilder(
      builder: (context, constraints) {
        // On a low screen the footer scrolls with the children, so that they keep some height.
        final low = constraints.maxHeight < _lowPanel;
        return Column(
          mainAxisSize: page ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Row(
                children: [
                  if (back == null && close == null)
                    const SizedBox(width: modernControlHeight, height: modernControlHeight)
                  else
                    Opacity(
                      opacity: busy ? 0.45 : 1,
                      child: ModernRoundButton(
                        key: ValueKey(back == null ? 'modern_panel_close' : 'modern_panel_back'),
                        icon: back == null ? SailSVGAsset.x : SailSVGAsset.arrowLeft,
                        tooltip: back == null ? 'Close' : 'Back',
                        iconSize: 16,
                        onCard: true,
                        onTap: busy ? null : back ?? close,
                      ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: ModernText(title, size: 18, bold: true, maxLines: 3, align: TextAlign.center),
                    ),
                  ),
                  if (menuItems case final items? when !busy)
                    Builder(
                      builder: (context) => ModernRoundButton(
                        key: const ValueKey('modern_panel_menu'),
                        icon: SailSVGAsset.ellipsis,
                        tooltip: 'More actions',
                        onCard: true,
                        onTap: () => openRowMenu(context, items()),
                      ),
                    )
                  else
                    const SizedBox(width: modernControlHeight),
                ],
              ),
            ),
            Flexible(
              fit: page ? FlexFit.tight : FlexFit.loose,
              child: _underFoot(context, fade: !low && foot != null, switch (itemBuilder) {
                final itemBuilder? => CustomScrollView(
                  shrinkWrap: true,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverToBoxAdapter(child: _children()),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      sliver: SliverList.builder(itemCount: itemCount, itemBuilder: itemBuilder),
                    ),
                    if (low && foot != null) SliverToBoxAdapter(child: foot),
                  ],
                ),
                null => SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: _children()),
                      if (low) ?foot,
                    ],
                  ),
                ),
              }),
            ),
            if (!low) ?foot,
          ],
        );
      },
    );
    if (sheet) {
      return ModernSheet(child: content);
    }
    return Container(
      width: column || page ? null : 384,
      decoration: BoxDecoration(
        color: theme.colors.backgroundSecondary,
        border: page || column ? null : Border.all(color: theme.colors.border),
        borderRadius: page ? null : BorderRadius.circular(modernCardRadius),
      ),
      child: content,
    );
  }

  /// Fades the rows of [scroll] into the panel where they go under the footer. At the end it covers only the padding.
  Widget _underFoot(BuildContext context, Widget scroll, {required bool fade}) {
    if (!fade) {
      return scroll;
    }
    final surface = SailTheme.of(context).colors.backgroundSecondary;
    return Stack(
      children: [
        scroll,
        Positioned(
          key: const ValueKey('modern_panel_foot_fade'),
          left: 0,
          right: 0,
          bottom: 0,
          height: 20,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [surface.withValues(alpha: 0), surface],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _children() => ExcludeFocus(
    excluding: locked || busy,
    child: IgnorePointer(
      ignoring: locked || busy,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    ),
  );
}

/// Holds the panel [child] open while [held]: no tap, no other panel and no system back closes it.
class _HeldPanel extends StatefulWidget {
  final bool held;
  final Widget child;

  const _HeldPanel({required this.held, required this.child});

  @override
  State<_HeldPanel> createState() => _HeldPanelState();
}

class _HeldPanelState extends State<_HeldPanel> {
  late final ModernColumnsState? _columns = context.findAncestorStateOfType<ModernColumnsState>();
  late final ModernPanelStackState? _stack = context.findAncestorStateOfType<ModernPanelStackState>();

  void _hold(bool held) {
    _columns?.held = held;
    _stack?._held = held;
  }

  @override
  void initState() {
    super.initState();
    if (widget.held) {
      _hold(true);
    }
  }

  @override
  void didUpdateWidget(_HeldPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.held != oldWidget.held) {
      _hold(widget.held);
    }
  }

  @override
  void dispose() {
    if (widget.held) {
      _hold(false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !widget.held, child: widget.child);
}

/// The surface of a phone sheet: it stands at the bottom edge, as high as [child], with a grab handle on top.
class ModernSheet extends StatelessWidget {
  final Widget child;

  const ModernSheet({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final media = MediaQuery.of(context);
    final low = media.size.height - media.viewInsets.bottom < 320;
    return Padding(
      padding: EdgeInsets.only(top: media.padding.top + (low ? 8 : 32), bottom: media.viewInsets.bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          padding: EdgeInsets.only(bottom: media.viewInsets.bottom > 0 ? 0 : media.padding.bottom),
          decoration: BoxDecoration(
            color: colors.backgroundSecondary,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(modernCardRadius)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                key: const ValueKey('modern_sheet_handle'),
                width: 36,
                height: 5,
                margin: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(color: colors.border, borderRadius: BorderRadius.circular(3)),
              ),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// A panel that opens other panels in its place. Each of them has a back button, and the panels under it keep their
/// state.
class ModernPanelStack extends StatefulWidget {
  final WidgetBuilder home;

  /// Shows over [home] at the start.
  final WidgetBuilder? first;

  /// Runs when the last panel over [home] closes.
  final VoidCallback? onHome;

  const ModernPanelStack({super.key, required this.home, this.first, this.onHome});

  static ModernPanelStackState of(BuildContext context) => maybeOf(context)!;

  static ModernPanelStackState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<ModernPanelStackState>();

  /// Goes back to the panel under this one. Null for the first panel.
  static Future<void> Function()? backOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_PanelDepth>();
    return scope == null || scope.depth == 0 ? null : scope.pop;
  }

  @override
  State<ModernPanelStack> createState() => ModernPanelStackState();
}

class ModernPanelStackState extends State<ModernPanelStack> {
  late final List<_StackedPanel> _open = [if (widget.first case final first?) _StackedPanel(first)];
  bool _held = false;

  void push(WidgetBuilder panel) => setState(() => _open.add(_StackedPanel(panel)));

  /// Shows [panel] over the others. Its `close` removes this panel, also when another one covers it.
  Future<void> Function() pushPanel(ModernPanelBuilder panel) {
    late final _StackedPanel entry;
    Future<void> close() async => _remove(entry);
    entry = _StackedPanel((context) => panel(context, close));
    setState(() => _open.add(entry));
    return close;
  }

  Future<void> pop() async {
    if (_open.isNotEmpty) {
      _remove(_open.last);
    }
  }

  void _remove(_StackedPanel panel) {
    if (!mounted || !_open.contains(panel)) {
      return;
    }
    // On a phone a field keeps the focus when the user taps Back, so it saves its text here.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _open.remove(panel));
    if (_open.isEmpty) {
      widget.onHome?.call();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // The back button of the system leaves the panel on top first.
    canPop: _open.isEmpty,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_held) {
        unawaited(pop());
      }
    },
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        for (final (depth, (key, panel)) in [
          (const ValueKey('home'), widget.home),
          for (final panel in _open) (ObjectKey(panel), panel.builder),
        ].indexed)
          Visibility(
            key: key,
            visible: depth == _open.length,
            maintainState: true,
            child: _PanelDepth(
              depth: depth,
              pop: pop,
              child: Builder(builder: panel),
            ),
          ),
      ],
    ),
  );
}

/// A panel over the home of a [ModernPanelStack].
class _StackedPanel {
  final WidgetBuilder builder;

  _StackedPanel(this.builder);
}

class _PanelDepth extends InheritedWidget {
  final int depth;
  final Future<void> Function() pop;

  const _PanelDepth({required this.depth, required this.pop, required super.child});

  @override
  bool updateShouldNotify(_PanelDepth oldWidget) => depth != oldWidget.depth;
}

/// The heading of a group of rows in a panel.
class ModernGroupTitle extends StatelessWidget {
  final String text;

  const ModernGroupTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(top: 20, bottom: 4), child: ModernText(text, size: 18, bold: true));
}

/// The round buttons of a Home page, on one line. They get smaller where the line has no room for them.
class ModernActionRow extends StatelessWidget {
  static const double _cell = 88;
  static const double _spacing = 16;

  /// Fills the circles with the page colour, for a row on a card.
  final bool onCard;
  final List<Widget> children;

  const ModernActionRow({super.key, this.onCard = false, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final count = children.length;
      final small = constraints.maxWidth < count * (_cell + _spacing) - _spacing;
      const gap = 4.0;
      return _ActionSize(
        button: small ? 60 : 72,
        cell: small ? min(_cell, (constraints.maxWidth - gap * (count - 1)) / count) : _cell,
        onCard: onCard,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: small ? gap : _spacing,
          children: children,
        ),
      );
    },
  );
}

class _ActionSize extends InheritedWidget {
  final double button;
  final double cell;
  final bool onCard;

  const _ActionSize({required this.button, required this.cell, required this.onCard, required super.child});

  @override
  bool updateShouldNotify(_ActionSize oldWidget) =>
      button != oldWidget.button || cell != oldWidget.cell || onCard != oldWidget.onCard;
}

/// A large round button with its name under it.
class ModernAction extends StatelessWidget {
  final SailSVGAsset icon;
  final String label;
  final bool loading;

  /// Null dims the button.
  final Future<void> Function()? onTap;

  const ModernAction({super.key, required this.icon, required this.label, required this.onTap, this.loading = false});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final size = context.dependOnInheritedWidgetOfExactType<_ActionSize>();
    final button = size?.button ?? 72;
    return SelectionContainer.disabled(
      child: Opacity(
        opacity: onTap == null && !loading ? 0.45 : 1,
        child: SizedBox(
          width: size?.cell ?? 88,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SailTappable(
                onTap: onTap,
                borderRadius: BorderRadius.circular(button / 2),
                child: Container(
                  width: button,
                  height: button,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: size?.onCard ?? false ? theme.colors.background : theme.colors.backgroundSecondary,
                  ),
                  child: loading
                      ? SizedBox.square(dimension: 20, child: LoadingIndicator.insideButton(theme.colors.text))
                      : SailSVG.fromAsset(icon, width: 20, height: 20, color: theme.colors.text),
                ),
              ),
              const SizedBox(height: 10),
              FittedBox(fit: BoxFit.scaleDown, child: ModernText(label, size: 14)),
            ],
          ),
        ),
      ),
    );
  }
}

/// [color] for an icon. The dark Modern theme lightens a colour that is too dark to see.
Color? iconTint(BuildContext context, Color? color) {
  final theme = SailTheme.of(context);
  return color == null || theme.isClassic || theme.isLightMode() || color.computeLuminance() >= 0.15
      ? color
      : Color.lerp(color, SailColorScheme.white, 0.4);
}

/// The icon of a row in a circle.
class ModernIconCircle extends StatelessWidget {
  final SailSVGAsset icon;
  final Color? color;

  /// Fills the circle with the accent colour, for a row that waits.
  final bool accent;
  final double size;

  const ModernIconCircle({super.key, required this.icon, this.color, this.accent = false, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: accent ? colors.orange : colors.background),
      child: SailSVG.fromAsset(
        icon,
        width: size * 0.41,
        height: size * 0.41,
        color: accent ? SailColorScheme.white : iconTint(context, color) ?? colors.text,
      ),
    );
  }
}

/// The end of a row: a value over a grey line.
class ModernAmount extends StatelessWidget {
  final String value;
  final String detail;
  final Color? color;

  /// Shows a chevron after the amount.
  final bool chevron;

  const ModernAmount(this.value, this.detail, {super.key, this.color, this.chevron = false});

  Widget valueText() => ModernText(value, color: color);

  Widget detailText(BuildContext context) =>
      ModernText(detail, size: 14, color: SailTheme.of(context).colors.textSecondary);

  /// The two lines, with no chevron.
  Widget text(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [valueText(), if (detail.isNotEmpty) detailText(context)],
  );

  @override
  Widget build(BuildContext context) {
    if (!chevron) {
      return text(context);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 14,
      children: [
        text(context),
        SailSVG.fromAsset(
          SailSVGAsset.chevronRight,
          width: 14,
          height: 14,
          color: SailTheme.of(context).colors.textSecondary,
        ),
      ],
    );
  }
}

/// A line under the logo while the app starts or stops.
class ModernSplashText extends StatelessWidget {
  final String text;
  final bool error;

  const ModernSplashText(this.text, {super.key, this.error = false});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: modernPageMargin),
      child: ModernText(
        error ? plainError(text) : text,
        size: 14,
        maxLines: 6,
        align: TextAlign.center,
        color: error ? colors.error : colors.textSecondary,
      ),
    );
  }
}

/// A bold text link, such as "See all ›".
class ModernLink extends StatelessWidget {
  final String label;
  final Future<void> Function()? onTap;

  const ModernLink(this.label, {super.key, required this.onTap});

  const ModernLink.seeAll({super.key, required this.onTap}) : label = 'See All ›';

  @override
  Widget build(BuildContext context) => SelectionContainer.disabled(
    child: Semantics(
      button: true,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: SailTappable(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: ModernText(label, size: 14, bold: true),
          ),
        ),
      ),
    ),
  );
}

/// A heading with links at the right, above a card.
class ModernSectionHead extends StatelessWidget {
  final String title;
  final double size;
  final List<Widget> actions;

  const ModernSectionHead(this.title, {super.key, this.size = 22, this.actions = const []});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    // Large text on a narrow phone puts the links under the title.
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 20,
      children: [
        ModernText(title, size: size, bold: true),
        if (actions.isNotEmpty) Wrap(spacing: 20, children: actions),
      ],
    ),
  );
}

/// The head of a page: an optional round back button, the title, and actions at the right.
class ModernPageHead extends StatelessWidget {
  final String title;
  final Future<void> Function()? onBack;
  final List<Widget> actions;

  /// The most lines of the title.
  final int titleLines;

  const ModernPageHead(this.title, {super.key, this.onBack, this.actions = const [], this.titleLines = 1});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: modernGap),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: modernControlHeight),
      child: Row(
        spacing: 12,
        children: [
          if (onBack != null)
            ModernRoundButton(
              key: const ValueKey('modern_page_back'),
              icon: SailSVGAsset.arrowLeft,
              tooltip: 'Back',
              onTap: onBack,
            ),
          Expanded(
            child: titleLines > 1
                ? ModernText(title, size: 28, maxLines: titleLines)
                : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: ModernText(title, size: 28)),
          ),
          ...actions,
        ],
      ),
    ),
  );
}

/// A small card: a title with a chevron, an orange icon, a large value and a grey line.
class ModernStatCard extends StatelessWidget {
  final String title;
  final SailSVGAsset icon;
  final String value;
  final Widget detail;
  final Future<void> Function()? onTap;

  const ModernStatCard({
    super.key,
    required this.title,
    required this.icon,
    required this.value,
    required this.detail,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return ModernCard(
      padding: EdgeInsets.zero,
      child: SelectionContainer.disabled(
        child: SailTappable(
          onTap: onTap,
          borderRadius: BorderRadius.circular(modernCardRadius),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: ModernText(title)),
                    SailSVG.fromAsset(SailSVGAsset.chevronRight, width: 14, height: 14, color: colors.textSecondary),
                  ],
                ),
                const SizedBox(height: 16),
                SailSVG.fromAsset(icon, width: 24, height: 24, color: colors.orange),
                const SizedBox(height: 20),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: ModernText(value, size: 22)),
                const SizedBox(height: 4),
                detail,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cards of the same height in a grid of as many columns as fit, from [columns] down to half of them.
class ModernCardGrid extends StatelessWidget {
  final int columns;
  final double minCardWidth;
  final List<Widget> children;

  const ModernCardGrid({super.key, required this.columns, required this.minCardWidth, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      var count = columns;
      while (count > 1 && (constraints.maxWidth - modernGap * (count - 1)) / count < minCardWidth) {
        count = count.isEven ? count ~/ 2 : count - 1;
      }
      return Column(
        spacing: modernGap,
        children: [
          for (var i = 0; i < children.length; i += count)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: modernGap,
                children: [
                  for (var j = i; j < i + count; j++)
                    Expanded(child: j < children.length ? children[j] : const SizedBox.shrink()),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// Tabs as pills. The selected one has a fill. The row scrolls where it does not fit.
class ModernPillTabs extends StatefulWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  /// The tabs stand on a card. False is for tabs on the page.
  final bool onCard;

  const ModernPillTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
    this.onCard = true,
  });

  @override
  State<ModernPillTabs> createState() => _ModernPillTabsState();
}

class _ModernPillTabsState extends State<ModernPillTabs> {
  final GlobalKey _selected = GlobalKey();
  bool _cutStart = false;
  bool _cutEnd = false;

  bool _onMetrics(ScrollMetrics metrics) {
    final start = metrics.extentBefore > 0;
    final end = metrics.extentAfter > 0;
    if (start != _cutStart || end != _cutEnd) {
      setState(() {
        _cutStart = start;
        _cutEnd = end;
      });
    }
    return false;
  }

  Widget _fade(BuildContext context, {required bool start}) {
    final theme = SailTheme.of(context);
    final surface = widget.onCard ? theme.colors.backgroundSecondary : theme.colors.background;
    return Positioned(
      key: ValueKey(start ? 'pill_fade_start' : 'pill_fade_end'),
      top: 0,
      bottom: 0,
      left: start ? 0 : null,
      right: start ? null : 0,
      // Wider than the gap between two labels, so it always fades a part of a label.
      width: 64,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: start ? Alignment.centerLeft : Alignment.centerRight,
              end: start ? Alignment.centerRight : Alignment.centerLeft,
              colors: [surface, surface.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // On a phone the selected tab can stand past the edge.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_selected.currentContext case final context?) {
        unawaited(Scrollable.ensureVisible(context, alignment: 0.5));
      }
    });
  }

  @override
  Widget build(BuildContext context) => SelectionContainer.disabled(
    child: NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) => _onMetrics(notification.metrics),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (notification) => _onMetrics(notification.metrics),
        child: Stack(
          children: [
            _tabs(context),
            if (_cutStart) _fade(context, start: true),
            if (_cutEnd) _fade(context, start: false),
          ],
        ),
      ),
    ),
  );

  Widget _tabs(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final (i, label) in widget.labels.indexed)
          Semantics(
            key: i == widget.selected ? _selected : null,
            button: true,
            selected: i == widget.selected,
            child: SailTappable(
              key: ValueKey('pill_$label'),
              onTap: () async => widget.onChanged(i),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                height: 40,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: i != widget.selected
                      ? null
                      : widget.onCard
                      ? SailTheme.of(context).colors.background
                      : SailTheme.of(context).colors.backgroundSecondary,
                ),
                // Each tab keeps the width of its bold label, so no tab moves when the selection changes.
                child: IndexedStack(
                  alignment: Alignment.center,
                  index: i == widget.selected ? 1 : 0,
                  children: [ModernText(label, size: 14), ModernText(label, size: 14, bold: true)],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// The full-width button at the end of a panel or a form.
class ModernButton extends StatelessWidget {
  final String label;
  final bool secondary;
  final bool destructive;
  final bool loading;

  /// Shows beside the spinner while the button loads.
  final String? loadingLabel;

  /// Null dims the button.
  final Future<void> Function()? onPressed;

  const ModernButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.secondary = false,
    this.destructive = false,
    this.loading = false,
    this.loadingLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final dim = onPressed == null && !loading;
    final (fill, ink) = dim
        ? (colors.formField, colors.textSecondary)
        : destructive
        ? (colors.destructiveButtonBackground, colors.destructiveButtonText)
        : secondary
        ? (colors.background, colors.text)
        : (colors.primaryButtonBackground, colors.primaryButtonText);
    return SelectionContainer.disabled(
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        child: SailTappable(
          onTap: loading ? null : onPressed,
          borderRadius: BorderRadius.circular(26),
          child: Container(
            height: 52,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), color: fill),
            child: loading
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 10,
                    children: [
                      SizedBox.square(dimension: 20, child: LoadingIndicator.insideButton(ink)),
                      if (loadingLabel case final label?) Flexible(child: ModernText(label, bold: true, color: ink)),
                    ],
                  )
                : ModernText(label, bold: true, color: ink),
          ),
        ),
      ),
    );
  }
}

/// A grey label with a value at the right. A tap copies or opens the value when [onTap] is set.
class ModernValueRow extends StatelessWidget {
  final String label;
  final String value;

  /// Null uses the text color.
  final Color? color;
  final Future<void> Function()? onTap;

  /// The most lines of the value. A longer value ends with an ellipsis.
  final int maxLines;

  const ModernValueRow(this.label, this.value, {super.key, this.color, this.onTap, this.maxLines = 6});

  @override
  Widget build(BuildContext context) => SailTappable(
    onTap: onTap,
    borderRadius: BorderRadius.circular(6),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.6),
              child: ModernText(label, size: 14, maxLines: 4, color: SailTheme.of(context).colors.textSecondary),
            ),
            Expanded(
              child: ModernText(value, size: 14, color: color, align: TextAlign.end, maxLines: maxLines),
            ),
          ],
        ),
      ),
    ),
  );
}

/// An address in groups of four characters, in turn black and grey.
class ModernAddress extends StatelessWidget {
  final String address;
  final double size;
  final TextAlign align;

  const ModernAddress(this.address, {super.key, this.size = 16, this.align = TextAlign.start});

  static List<String> chunks(String address) => [
    for (var i = 0; i < address.length; i += 4) address.substring(i, i + 4 > address.length ? address.length : i + 4),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    // Each group is a text of its own, so a selection copies the address with no spaces.
    return Semantics(
      label: address,
      excludeSemantics: true,
      child: Wrap(
        alignment: align == TextAlign.center ? WrapAlignment.center : WrapAlignment.start,
        spacing: size / 4,
        children: [
          for (final (i, chunk) in chunks(address).indexed)
            Text(
              chunk,
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2),
              style: TextStyle(
                fontSize: size,
                height: 1.5,
                fontFamily: theme.chrome.textFamily(),
                color: i.isEven ? theme.colors.text : theme.colors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

/// A row with no tap: an icon in a circle, a title, an optional second line and an optional end.
class ModernFactRow extends StatelessWidget {
  final SailSVGAsset icon;
  final String title;

  /// The most lines of the title.
  final int titleLines;
  final String? subtitle;

  /// The most lines of the subtitle.
  final int subtitleLines;

  /// Shows under the second line.
  final Widget? detail;
  final Widget? trailing;

  /// Fills the circle with the accent colour, for a row that waits.
  final bool accent;

  const ModernFactRow({
    super.key,
    required this.icon,
    required this.title,
    this.titleLines = 1,
    this.subtitle,
    this.subtitleLines = 2,
    this.detail,
    this.trailing,
    this.accent = false,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        ModernIconCircle(icon: icon, accent: accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ModernText(title, maxLines: titleLines),
              if (subtitle case final subtitle? when subtitle.isNotEmpty)
                ModernText(
                  subtitle,
                  size: 14,
                  maxLines: subtitleLines,
                  color: SailTheme.of(context).colors.textSecondary,
                ),
              ?detail,
            ],
          ),
        ),
        if (trailing case final trailing?) ...[const SizedBox(width: 12), trailing],
      ],
    ),
  );
}

final _errorClassName = RegExp(r'(^|: )(?:Exception|Bad state|[A-Za-z]*(?:Exception|Error)): ');
final _rpcCode = RegExp(r'(^|: )\[[a-z][A-Za-z]*\] ');

/// [text] with no Dart exception class name and no RPC code, such as "Bad state: " or "[unavailable] ",
/// and with a capital first letter.
String plainError(String text) {
  final plain = text.replaceAllMapped(_errorClassName, (m) => m[1]!).replaceAllMapped(_rpcCode, (m) => m[1]!);
  return plain.isEmpty ? plain : plain[0].toUpperCase() + plain.substring(1);
}

/// Why a card could not read its data.
class ModernCardError extends StatelessWidget {
  final String error;

  const ModernCardError(this.error, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: ModernText(plainError(error), size: 14, maxLines: 6, color: SailTheme.of(context).colors.error),
  );
}

/// The grey line of a card with no rows.
class ModernEmpty extends StatelessWidget {
  final String text;

  const ModernEmpty(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: ModernText(text, align: TextAlign.center, maxLines: 3, color: SailTheme.of(context).colors.textSecondary),
  );
}

/// The first and the last [keep] characters of a long [id], such as "12a4…99c0".
String shortId(String id, {int keep = 4}) =>
    id.length <= keep * 2 + 1 ? id : '${id.substring(0, keep)}…${id.substring(id.length - keep)}';

/// An outpoint with a short transaction id, such as "77d0…a9e4:1".
String shortOutput(String outpoint) {
  final cut = outpoint.lastIndexOf(':');
  return cut < 0 ? shortId(outpoint) : '${shortId(outpoint.substring(0, cut))}${outpoint.substring(cut)}';
}

/// How long a copy part shows that it copied.
const copiedTime = Duration(seconds: 2);

/// Copies [text], and says so. [what] names it. A [secret] leaves the clipboard after a minute. False [toast] leaves
/// out the toast, for a part that shows "Copied" itself.
Future<void> copyValue(BuildContext context, String what, String text, {bool secret = false, bool toast = true}) async {
  await (secret ? copySecretToClipboard(text) : Clipboard.setData(ClipboardData(text: text)));
  if (toast && context.mounted) {
    showSailToast(context, '$what copied to clipboard');
  }
}

/// True for [copiedTime] after [copy] ends.
mixin CopiedState<T extends StatefulWidget> on State<T> {
  bool copied = false;
  Timer? _copiedTimer;

  Future<void> copy(Future<void> Function() write) async {
    await write();
    if (!mounted) {
      return;
    }
    _copiedTimer?.cancel();
    setState(() => copied = true);
    _copiedTimer = Timer(copiedTime, () {
      if (mounted) {
        setState(() => copied = false);
      }
    });
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }
}

/// An address that copies itself on a tap, and shows "Copied" with a check in its place for a moment.
class ModernCopyAddress extends StatefulWidget {
  final String address;
  final TextAlign align;

  /// Names the address in the clipboard error.
  final String label;

  /// True takes the address off the clipboard after a minute.
  final bool secret;

  const ModernCopyAddress(
    this.address, {
    super.key,
    this.align = TextAlign.start,
    this.label = 'Address',
    this.secret = false,
  });

  @override
  State<ModernCopyAddress> createState() => _ModernCopyAddressState();
}

class _ModernCopyAddressState extends State<ModernCopyAddress> with CopiedState {
  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final center = widget.align == TextAlign.center;
    return SailTappable(
      onTap: () => copy(() => copyValue(context, widget.label, widget.address, secret: widget.secret, toast: false)),
      child: Stack(
        alignment: center ? Alignment.center : AlignmentDirectional.centerStart,
        children: [
          Visibility.maintain(
            visible: !copied,
            child: ModernAddress(widget.address, align: widget.align),
          ),
          if (copied)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                SailSVG.fromAsset(SailSVGAsset.check, width: 20, height: 20, color: colors.success),
                ModernText('Copied', bold: true, color: colors.success),
              ],
            ),
        ],
      ),
    );
  }
}

/// Runs [action], and shows [failure] with the reason when it fails.
Future<void> tryOrToast(BuildContext context, String failure, Future<void> Function() action) async {
  try {
    await action();
  } catch (e) {
    if (context.mounted) {
      showSailToast(context, '$failure: ${extractConnectException(e)}', variant: SailToastVariant.destructive);
    }
  }
}

/// Builds again each minute, for a text that shows an age.
class EachMinute extends StatefulWidget {
  final WidgetBuilder builder;

  const EachMinute({super.key, required this.builder});

  @override
  State<EachMinute> createState() => _EachMinuteState();
}

class _EachMinuteState extends State<EachMinute> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
