import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// A page that is one card: a title, a search, a filter menu, and rows that build as they scroll into view.
class ModernListCard extends StatefulWidget {
  final String title;

  /// The text of the search field, which the page reads to filter its rows.
  final TextEditingController query;
  final String searchHint;

  /// Round buttons before the search button.
  final List<Widget> actions;

  /// The items of the filter button.
  final List<SailMenuEntity> Function(BuildContext context) menuItems;

  /// The active filters.
  final List<ModernFilterPill> pills;
  final bool loading;
  final String loadingText;
  final String? error;

  /// Shows in place of the rows while there are none.
  final String emptyText;

  /// What the list leaves out, under the rows.
  final String? note;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const ModernListCard({
    super.key,
    required this.title,
    required this.query,
    required this.searchHint,
    this.actions = const [],
    required this.menuItems,
    this.pills = const [],
    this.loading = false,
    required this.loadingText,
    this.error,
    required this.emptyText,
    this.note,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  State<ModernListCard> createState() => _ModernListCardState();
}

class _ModernListCardState extends State<ModernListCard> {
  final FocusNode _focus = FocusNode();
  bool _searching = false;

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
      widget.query.clear();
    }
  }

  Widget _head() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        spacing: 8,
        children: [
          Expanded(child: ModernText(widget.title, size: 28)),
          ...widget.actions,
          ModernRoundButton(
            key: const ValueKey('list_search'),
            icon: SailSVGAsset.search,
            tooltip: 'Search',
            onCard: true,
            onTap: _toggleSearch,
          ),
          Builder(
            builder: (context) => ModernRoundButton(
              key: const ValueKey('list_filter'),
              icon: SailSVGAsset.menu,
              tooltip: 'Filter',
              onCard: true,
              onTap: () => openRowMenu(context, widget.menuItems(context)),
            ),
          ),
        ],
      ),
      if (_searching)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SailTextField(
            key: const ValueKey('list_query'),
            controller: widget.query,
            focusNode: _focus,
            hintText: widget.searchHint,
          ),
        ),
      if (widget.pills.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(spacing: 8, runSpacing: 8, children: widget.pills),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final list = CustomScrollView(
      slivers: [
        DecoratedSliver(
          decoration: BoxDecoration(
            color: theme.colors.backgroundSecondary,
            borderRadius: BorderRadius.circular(modernCardRadius),
          ),
          sliver: SliverPadding(
            padding: const EdgeInsets.all(modernCardPadding),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(child: _head()),
                const SliverToBoxAdapter(child: SizedBox(height: 8)),
                if (widget.error case final error?) SliverToBoxAdapter(child: ModernCardError(error)),
                Skeletonizer.sliver(
                  enabled: widget.loading,
                  effect: ShimmerEffect(
                    baseColor: theme.colors.backgroundSecondary,
                    highlightColor: theme.colors.text.withValues(alpha: 0.5),
                    duration: const Duration(seconds: 3),
                  ),
                  child: SliverMainAxisGroup(
                    slivers: [
                      if (widget.itemCount == 0) SliverToBoxAdapter(child: ModernEmpty(widget.emptyText)),
                      SliverList.builder(itemCount: widget.itemCount, itemBuilder: widget.itemBuilder),
                      if (widget.note case final note?) SliverToBoxAdapter(child: ModernNote(note)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    return widget.loading ? Tooltip(message: widget.loadingText, child: list) : list;
  }
}

/// The menu items that sort a list by one of [labels]. The selected one shows its direction.
List<SailMenuItem> sortMenuItems<T>(
  Map<T, String> labels, {
  required T selected,
  required bool ascending,
  required ValueChanged<T> onSelected,
}) => [
  for (final MapEntry(key: column, value: label) in labels.entries)
    SailMenuItem(
      onSelected: () => onSelected(column),
      child: SailText.primary12(
        column == selected ? 'Sort by $label ${ascending ? '↑' : '↓'}' : 'Sort by $label',
        bold: column == selected,
      ),
    ),
];

/// An active filter. A tap clears it.
class ModernFilterPill extends StatelessWidget {
  final String label;
  final VoidCallback onClear;

  const ModernFilterPill(this.label, {super.key, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final onCard =
        context.findAncestorWidgetOfExactType<ModernCard>() != null ||
        context.findAncestorWidgetOfExactType<ModernListCard>() != null;
    return SailTappable(
      key: ValueKey('filter_$label'),
      onTap: () async => onClear(),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: onCard ? colors.background : colors.backgroundSecondary,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            ModernText(label, size: 14, bold: true),
            SailSVG.fromAsset(SailSVGAsset.x, width: 10, height: 10, color: colors.text),
          ],
        ),
      ),
    );
  }
}
