import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The way back from the tool pages below it.
class ModernBack extends InheritedWidget {
  final Future<void> Function()? onBack;

  const ModernBack({super.key, required this.onBack, required super.child});

  /// Null for a page with no way back, such as a window of its own.
  static Future<void> Function()? of(BuildContext context) {
    final navigator = Navigator.maybeOf(context);
    final route = ModalRoute.of(context);
    if (navigator != null && route is PageRoute && !route.isFirst && route.settings is! Page) {
      return () async => navigator.maybePop();
    }
    return context.dependOnInheritedWidgetOfExactType<ModernBack>()?.onBack ??
        (navigator != null && !(route?.isFirst ?? false) && navigator.canPop()
            ? () async => navigator.maybePop()
            : null);
  }

  @override
  bool updateShouldNotify(ModernBack oldWidget) => true;
}

/// The search of a tool page: the text that the page filters by, and the hint of its field.
class ModernSearch {
  final TextEditingController query;
  final String hint;

  /// Runs on the Enter key, for a search that asks a server.
  final Future<void> Function(String query)? onSubmitted;

  const ModernSearch(this.query, this.hint, {this.onSubmitted});
}

/// A tool page: a head with a back button, the title and round buttons, then cards that scroll with it. Panels open
/// beside it. The context of each builder is inside the page, for [ModernColumns.show].
class ModernToolPage extends StatefulWidget {
  final String title;

  /// The most lines of the title.
  final int titleLines;

  /// Null uses [ModernBack].
  final Future<void> Function()? onBack;

  /// Round buttons at the right of the title.
  final List<Widget> Function(BuildContext context)? actions;
  final ModernSearch? search;

  /// The items of the filter button.
  final List<SailMenuEntity> Function(BuildContext context)? menuItems;

  /// The active filters.
  final List<ModernFilterPill> pills;

  /// Tabs under the head.
  final ModernPillTabs? tabs;

  /// The right column while no panel is open.
  final Widget? side;

  /// Runs while the user scrolls near the end of the page.
  final VoidCallback? onNearEnd;

  /// The cards. A [ModernListSliver] builds its rows as they scroll into view.
  final List<Widget> Function(BuildContext context) children;

  const ModernToolPage({
    super.key,
    required this.title,
    this.titleLines = 1,
    this.onBack,
    this.actions,
    this.search,
    this.menuItems,
    this.pills = const [],
    this.tabs,
    this.side,
    this.onNearEnd,
    required this.children,
  });

  @override
  State<ModernToolPage> createState() => _ModernToolPageState();
}

class _ModernToolPageState extends State<ModernToolPage> {
  static const double _nearEnd = 600;

  final FocusNode _focus = FocusNode();
  late bool _searching = widget.search?.query.text.isNotEmpty ?? false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _toggleSearch() async {
    setState(() => _searching = !_searching);
    if (_searching) {
      _focus.requestFocus();
    } else {
      widget.search!.query.clear();
    }
  }

  Widget _head(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ModernPageHead(
        widget.title,
        titleLines: widget.titleLines,
        onBack: widget.onBack ?? ModernBack.of(context),
        actions: [
          if (widget.search != null)
            ModernRoundButton(
              key: const ValueKey('tool_search'),
              icon: SailSVGAsset.search,
              tooltip: 'Search',
              onTap: _toggleSearch,
            ),
          if (widget.menuItems case final items?)
            Builder(
              builder: (context) => ModernRoundButton(
                key: const ValueKey('tool_filter'),
                icon: SailSVGAsset.menu,
                tooltip: 'Filter',
                onTap: () => openRowMenu(context, items(context)),
              ),
            ),
          ...?widget.actions?.call(context),
        ],
      ),
      if (_searching && widget.search != null)
        Padding(
          padding: const EdgeInsets.only(bottom: modernGap),
          child: ModernField(
            key: const ValueKey('tool_query'),
            controller: widget.search!.query,
            focusNode: _focus,
            hint: widget.search!.hint,
            onCard: false,
            onSubmitted: widget.search!.onSubmitted,
          ),
        ),
      if (widget.pills.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: modernGap),
          child: Wrap(spacing: 8, runSpacing: 8, children: widget.pills),
        ),
      if (widget.tabs case final tabs?)
        Padding(
          padding: const EdgeInsets.only(bottom: modernGap),
          child: Align(alignment: Alignment.centerLeft, child: tabs),
        ),
    ],
  );

  bool _onScroll(ScrollUpdateNotification scroll) {
    if (scroll.depth == 0 && scroll.metrics.axis == Axis.vertical && scroll.metrics.extentAfter < _nearEnd) {
      widget.onNearEnd?.call();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (context.findAncestorWidgetOfExactType<QtPage>() != null) {
      return _page();
    }
    // A window of its own has no shell to give the space around the page.
    return QtPageInsets(
      insets: SailStyleValues.phoneLayout(context) ? modernPhoneInsets : const EdgeInsets.all(modernPageMargin),
      child: QtPage(child: _page()),
    );
  }

  Widget _page() => ModernColumns(
    side: widget.side,
    child: ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) {
        final children = widget.children(context);
        return NotificationListener<ScrollUpdateNotification>(
          onNotification: _onScroll,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _head(context)),
              for (final (i, child) in children.indexed) ...[
                if (i > 0) const SliverToBoxAdapter(child: SizedBox(height: modernGap)),
                if (child is ModernListSliver || child is ModernFillSliver) child else SliverToBoxAdapter(child: child),
              ],
            ],
          ),
        );
      },
    ),
  );
}

/// The last child of a [ModernToolPage], which takes the height that is left and scrolls by itself.
class ModernFillSliver extends StatelessWidget {
  static const double _minHeight = 240;

  final Widget child;

  const ModernFillSliver({super.key, required this.child});

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) => SliverToBoxAdapter(
      child: SizedBox(
        height: max(_minHeight, constraints.viewportMainAxisExtent - constraints.precedingScrollExtent),
        child: child,
      ),
    ),
  );
}

/// A card of rows that build as they scroll into view, for the children of a [ModernToolPage].
class ModernListSliver extends StatelessWidget {
  final String? title;

  /// Shows at the right of the title.
  final Widget? trailing;

  /// Shows under the title.
  final Widget? top;
  final String? error;

  /// Shows in place of the rows while there are none.
  final String emptyText;

  /// Non-null shows skeleton rows while the data loads, with this text.
  final String? loadingText;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const ModernListSliver({
    super.key,
    this.title,
    this.trailing,
    this.top,
    this.error,
    required this.emptyText,
    this.loadingText,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final loading = loadingText;
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: SailTheme.of(context).colors.backgroundSecondary,
        borderRadius: BorderRadius.circular(modernCardRadius),
      ),
      sliver: SliverPadding(
        padding: const EdgeInsets.all(modernCardPadding),
        sliver: SliverMainAxisGroup(
          slivers: [
            if (title != null || trailing != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ModernCardHead(title ?? '', trailing: trailing),
                ),
              ),
            if (top case final top?) SliverToBoxAdapter(child: top),
            if (error case final error?) SliverToBoxAdapter(child: ModernCardError(error)),
            if (loading != null)
              SliverToBoxAdapter(child: ModernSkeletonRows(description: loading))
            else if (itemCount == 0) ...[
              if (error == null) SliverToBoxAdapter(child: ModernEmpty(emptyText)),
            ] else
              SliverList.builder(itemCount: itemCount, itemBuilder: itemBuilder),
          ],
        ),
      ),
    );
  }
}

/// Grey rows for a list that loads.
class ModernSkeletonRows extends StatelessWidget {
  final String description;
  final int count;

  const ModernSkeletonRows({super.key, required this.description, this.count = 3});

  @override
  Widget build(BuildContext context) => SailSkeletonizer(
    enabled: true,
    description: description,
    child: Column(
      children: [
        for (var i = 0; i < count; i++)
          ModernRow(
            icon: SailSVGAsset.coins,
            title: 'Loading row',
            subtitle: 'Loading the details',
            trailing: const ModernAmount('0.0000,0000', 'ECX'),
            onTap: () async {},
          ),
      ],
    ),
  );
}

/// A page that opens over the shell, with the space of the shell around it. In the shell it is a plain page.
class ModernPushedPage extends StatelessWidget {
  final Widget child;

  const ModernPushedPage({super.key, required this.child});

  @override
  Widget build(BuildContext context) => context.getInheritedWidgetOfExactType<QtPageInsets>() != null
      ? QtPage(child: child)
      : Scaffold(
          backgroundColor: SailTheme.of(context).colors.background,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: ModernColumns.maxContentWidth),
                child: QtPageInsets(
                  insets: SailStyleValues.phoneLayout(context)
                      ? modernPhoneInsets
                      : const EdgeInsets.all(modernPageMargin),
                  child: QtPage(child: child),
                ),
              ),
            ),
          ),
        );
}
