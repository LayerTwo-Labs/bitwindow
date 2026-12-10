import 'dart:math';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' as intl;
import 'package:sail_ui/sail_ui.dart';

const double defaultMinColumnWidth = 60;
const double _sortArrowGap = 4;
const double _sortArrowSize = 10;
const double _menuColumnWidth = 36;

class SailTable extends StatefulWidget {
  const SailTable({
    required this.headerBuilder,
    required this.rowBuilder,
    required this.rowCount,
    this.backgroundColor,
    this.altBackgroundColor,
    this.selectedRowId,
    this.selectableRows = true,
    this.onSelectedRow,
    this.onRowTap,
    this.onDoubleTap,
    this.contextMenuItems,
    this.rowMenuButton = true,
    this.rowHasMenu,
    this.cellHeight,
    this.minColumnWidths = const {},
    this.shrinkWrap = false,
    this.drawGrid = false,
    this.resizableColumns = true,
    this.onColumnWidthsChanged,
    this.drawLastRowsBorder = true,
    this.onScrollApproachingEnd,
    this.sortColumnIndex,
    this.sortAscending,
    this.onSort,
    required this.getRowId,
    this.phoneColumns,
    this.rowBackgroundColor,
    this.headerBackgroundColor,
    this.emptyPlaceholder,
    this.sectionLabel,
    super.key,
  });

  final List<Widget> Function(BuildContext context) headerBuilder;
  final List<Widget> Function(BuildContext context, int row, bool selected) rowBuilder;
  final int rowCount;
  final Color? backgroundColor;
  final Color? altBackgroundColor;
  final String? selectedRowId;
  final bool selectableRows;
  final ValueChanged<String?>? onSelectedRow;

  /// Called with the row id on each tap, also a tap that clears the selection.
  final ValueChanged<String>? onRowTap;
  final void Function(String rowId)? onDoubleTap;
  final List<SailMenuEntity> Function(String rowId)? contextMenuItems;

  /// False leaves [contextMenuItems] to the right click only.
  final bool rowMenuButton;

  /// False hides the "…" of that row, as on a group label row. Null shows it on every row.
  final bool Function(String rowId)? rowHasMenu;

  /// null takes the theme's row height.
  final double? cellHeight;

  /// Minimum widths in logical pixels, by column index.
  final Map<int, double> minColumnWidths;
  final bool shrinkWrap;
  final bool drawGrid;
  final bool resizableColumns;
  final bool drawLastRowsBorder;
  final void Function(List<double> widths)? onColumnWidthsChanged;
  final VoidCallback? onScrollApproachingEnd;
  final int? sortColumnIndex;
  final bool? sortAscending;
  final Function(int columnIndex, bool ascending)? onSort;
  final String Function(int index) getRowId;
  final Color? Function(int index)? rowBackgroundColor;
  final Color? headerBackgroundColor;

  /// Widget to display when the table has no rows.
  /// If null and rowCount is 0, the table will show an empty area.
  final String? emptyPlaceholder;

  /// The column indices that the phone layout shows. Null shows every column.
  final List<int>? phoneColumns;

  /// The group heading that row [row] shows in place of its cells, or null for a normal row.
  final String? Function(int row)? sectionLabel;

  @override
  State<SailTable> createState() => _SailTableState();
}

class _SailTableState extends State<SailTable> {
  double get _cellHeight => widget.cellHeight ?? SailTheme.of(context).chrome.density.tableRowHeight;

  final ScrollController _horizontalController = ScrollController();
  final ScrollController _verticalController = ScrollController();
  final List<double> _widths = [];

  String? _selectedId;
  int? _sortColumnIndex;
  bool _sortAscending = true;
  BoxConstraints? _currentConstraints;
  double _startColumnWidth = 0;
  int? _numColumns;
  TextScaler? _lastScaler;
  String? _lastFontFamily;
  List<bool> _hugging = const [];

  /// Columns that take the width the other columns leave, so their value may not fit.
  List<bool> _restColumns = const [];

  /// Columns the user dragged since the last fit.
  final Set<int> _dragged = {};

  double get _totalColumnWidths => _widths.fold(0, (prev, e) => prev + e);

  /// BitWindow v2 ends each row with a "…" that opens the row's context menu.
  bool _menuColumn(BuildContext context) =>
      widget.contextMenuItems != null &&
      widget.rowMenuButton &&
      SailTheme.of(context).isBitwindowV2 &&
      !SailStyleValues.phoneLayout(context);

  List<int>? _visibleColumns(BuildContext context) =>
      widget.phoneColumns != null && SailStyleValues.phoneLayout(context) ? widget.phoneColumns : null;

  /// The index in the caller's columns of the shown column [i].
  int _sourceColumn(int i) {
    final visible = _visibleColumns(context);
    return visible == null ? i : visible[i];
  }

  /// The shown index of the caller's column [source], or null when the layout hides it.
  int? _shownColumn(int source) {
    final visible = _visibleColumns(context);
    if (visible == null) {
      return source;
    }
    final shown = visible.indexOf(source);
    return shown < 0 ? null : shown;
  }

  List<Widget> _pick(BuildContext context, List<Widget> all) {
    final visible = _visibleColumns(context);
    return visible == null ? all : [for (final i in visible) all[i]];
  }

  List<Widget> _headers(BuildContext context) => _pick(context, widget.headerBuilder(context));

  List<Widget> _cells(BuildContext context, int row, bool selected) =>
      _pick(context, widget.rowBuilder(context, row, selected));

  @override
  void initState() {
    super.initState();
    _initializeState();
    _verticalController.addListener(_checkScrollPosition);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scaler = MediaQuery.of(context).textScaler;
    final fontFamily = SailTheme.of(context).chrome.textFamily();
    if (_lastScaler != null &&
        (_lastScaler != scaler || _lastFontFamily != fontFamily) &&
        _currentConstraints != null) {
      _resizeColumns(_currentConstraints!.maxWidth, force: true);
    }
    _lastScaler = scaler;
    _lastFontFamily = fontFamily;
  }

  @override
  void didUpdateWidget(SailTable oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.cellHeight != widget.cellHeight && _verticalController.hasClients) {
      final row = _verticalController.offset / (oldWidget.cellHeight ?? _cellHeight);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _verticalController.hasClients) {
          final position = _verticalController.position;
          _verticalController.jumpTo(
            (row * _cellHeight).clamp(position.minScrollExtent, position.maxScrollExtent),
          );
        }
      });
    }

    _selectedId = widget.selectedRowId;
    final sortColumnChanged = _sortColumnIndex != widget.sortColumnIndex;
    _sortColumnIndex = widget.sortColumnIndex;
    _sortAscending = widget.sortAscending ?? true;

    // A caller can add or drop a column between builds. Every width reads by
    // column index, so the list must follow the header count.
    final headers = _headers(context);
    if (headers.length != _numColumns) {
      _numColumns = headers.length;
      _widths
        ..clear()
        ..addAll(List.filled(_numColumns!, defaultMinColumnWidth));
      if (_currentConstraints != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _resizeColumns(_currentConstraints!.maxWidth, force: true);
          }
        });
      }
      return;
    }

    if (!mapEquals(oldWidget.minColumnWidths, widget.minColumnWidths) && _currentConstraints != null) {
      _resizeColumns(_currentConstraints!.maxWidth, force: true);
    } else if (sortColumnChanged) {
      _fitSortedHeader();
    }

    // Recalculate column widths when row count changes
    if (oldWidget.rowCount != widget.rowCount) {
      if (_currentConstraints != null && mounted) {
        // For 0 → N transition (first data load), resize immediately
        if (oldWidget.rowCount == 0 && widget.rowCount > 0) {
          _resizeColumns(_currentConstraints!.maxWidth, force: true);
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _resizeColumns(_currentConstraints!.maxWidth, force: true);
            }
          });
        }
      }
    } else {
      _fitGrownValues();
    }
  }

  /// Fits a value that grew while the row count stayed the same. A dragged
  /// column keeps its width, so then only the grown columns widen.
  void _fitGrownValues() {
    final columns = _widths.length;
    if (_hugging.length != columns || _restColumns.length != columns) {
      return;
    }
    final needed = List<double>.filled(columns, 0);
    void measure(int row, bool Function(int col) include) {
      final cells = _cells(context, row, false);
      for (int col = 0; col < cells.length && col < columns; col++) {
        if (include(col)) {
          needed[col] = max(needed[col], _calculateColumnWidth(cells[col]));
        }
      }
    }

    final sample = _sampleRows();
    for (final row in sample) {
      measure(row, (col) => !_restColumns[col]);
    }
    if (_hugging.contains(true) && sample.length < widget.rowCount) {
      for (int row = 0; row < widget.rowCount; row++) {
        if (_isSection(row)) {
          continue;
        }
        measure(row, (col) => _hugging[col]);
      }
    }

    final grown = [
      for (int col = 0; col < columns; col++)
        if (!_restColumns[col] && !_dragged.contains(col) && needed[col] > _widths[col] + 0.5) col,
    ];
    if (grown.isEmpty) {
      return;
    }
    final constraints = _currentConstraints;
    if (_dragged.isEmpty && constraints != null) {
      _autoSizeColumns(constraints.maxWidth);
      return;
    }
    for (final col in grown) {
      _widths[col] = needed[col];
    }
  }

  /// All rows of a short table, else the first ten and the last ten.
  List<int> _sampleRows() {
    if (widget.rowCount <= 20) {
      return [
        for (var i = 0; i < widget.rowCount; i++)
          if (!_isSection(i)) i,
      ];
    }
    return [
      for (var i = 0; i < 10; i++)
        if (!_isSection(i)) i,
      for (var i = widget.rowCount - 10; i < widget.rowCount; i++)
        if (!_isSection(i)) i,
    ];
  }

  bool _isSection(int row) => widget.sectionLabel?.call(row) != null;

  void _initializeState() {
    _selectedId = widget.selectedRowId;
    _sortColumnIndex = widget.sortColumnIndex;
    _sortAscending = widget.sortAscending ?? true;

    // Get column count from header builder
    final headers = _headers(context);
    _numColumns = headers.length;

    // Initialize with default widths immediately
    if (_widths.isEmpty) {
      _widths.addAll(List.filled(_numColumns!, defaultMinColumnWidth));
    }

    // Still keep the post-frame callback to adjust to actual size
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final parentWidth = context.size?.width ?? double.infinity;
      if (parentWidth.isFinite) {
        _resizeColumns(parentWidth, force: true);
      }
    });
  }

  @override
  void dispose() {
    _horizontalController.dispose();
    _verticalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle.merge(
      style: TextStyle(fontFeatures: SailTheme.of(context).chrome.tableFontFeatures),
      child: _table(context),
    );
  }

  Widget _table(BuildContext context) {
    final theme = SailTheme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Only auto-size if width is valid and changed
        if (_currentConstraints?.maxWidth != constraints.maxWidth &&
            constraints.maxWidth > 0 &&
            constraints.maxWidth != double.infinity) {
          _currentConstraints = constraints;
          _autoSizeColumns(constraints.maxWidth);
        }

        // Calculate total width including resize handles
        final handleWidth = widget.resizableColumns ? (_numColumns! - 1) * 8.0 : 0.0;
        final menuColumn = _menuColumn(context);
        final tableWidth = _totalColumnWidths + handleWidth + (menuColumn ? _menuColumnWidth : 0);
        final v2 = theme.isBitwindowV2;

        // Build header cells with resize handles
        final headerCells = <Widget>[];
        final headers = _headers(context);
        for (var i = 0; i < headers.length; i++) {
          final cell = headers[i];
          // Wrap header cell
          if (cell is SailTableHeaderCell) {
            headerCells.add(
              SizedBox(
                width: _widths[i],
                child: ClipRect(
                  child: SailTableHeaderCell(
                    name: cell.name,
                    alignment: cell.alignment,
                    padding: cell.padding,
                    sortable: cell.sortable,
                    isSorted: cell.sortable && _sortColumnIndex == _sourceColumn(i),
                    isAscending: _sortAscending,
                    onSort: cell.sortable ? () => _handleSort(_sourceColumn(i)) : null,
                    filterWidget: cell.filterWidget,
                  ),
                ),
              ),
            );
          } else {
            headerCells.add(
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _handleSort(_sourceColumn(i)),
                child: SizedBox(
                  width: _widths[i],
                  child: ClipRect(child: cell),
                ),
              ),
            );
          }

          // Add resize handle between columns
          if (i < headers.length - 1 && widget.resizableColumns) {
            headerCells.add(
              _ResizeHandle(
                index: i,
                onDragStart: (index) {
                  _startColumnWidth = _widths[index];
                },
                onDragUpdate: (index, globalX, startX) {
                  final dragDelta = globalX - startX;
                  _handleColumnResize(index, dragDelta);
                },
              ),
            );
          }
        }

        final window = context.getInheritedWidgetOfExactType<_SailTableWindow>();
        Widget rowsContent;
        var rowsSized = false;
        if (widget.rowCount == 0 && widget.emptyPlaceholder != null) {
          rowsContent = Center(
            child: SailText.primary15(
              widget.emptyPlaceholder!,
              color: theme.colors.textTertiary,
            ),
          );
        } else if (window != null) {
          rowsSized = widget.shrinkWrap || !constraints.hasBoundedHeight;
          rowsContent = _LazyRows(
            rowCount: widget.rowCount,
            rowHeight: _cellHeight,
            // The table context, so a lookup in a row rebuilds the table and
            // drops the rows that _LazyRows keeps.
            builder: (_, index) => _buildRow(context, index),
          );
          if (rowsSized) {
            rowsContent = SizedBox(height: widget.rowCount * _cellHeight, child: rowsContent);
          }
        } else if (widget.shrinkWrap) {
          // Rows past a bounded height are clipped, so they are not built.
          final builtRows = constraints.hasBoundedHeight
              ? min(widget.rowCount, (constraints.maxHeight / _cellHeight).ceil())
              : widget.rowCount;
          rowsContent = Column(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: List.generate(builtRows, (index) => _buildRow(context, index)),
          );
        } else {
          rowsContent = ListView.builder(
            padding: EdgeInsets.zero,
            controller: _verticalController,
            itemCount: widget.rowCount,
            itemExtent: _cellHeight,
            itemBuilder: _buildRow,
          );
        }
        final rowsExpand = !widget.shrinkWrap && !rowsSized;

        return SelectionContainer.disabled(
          child: Scrollbar(
            controller: _horizontalController,
            scrollbarOrientation: ScrollbarOrientation.bottom,
            child: SingleChildScrollView(
              controller: _horizontalController,
              scrollDirection: Axis.horizontal,
              physics: const AlwaysScrollableScrollPhysics(),
              child: SizedBox(
                width: tableWidth,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: widget.headerBackgroundColor,
                        border: Border(
                          bottom: BorderSide(color: theme.colors.divider),
                        ),
                      ),
                      padding: EdgeInsets.symmetric(
                        vertical: theme.chrome.density.tableHeaderPadding ?? (v2 ? 6 : SailStyleValues.padding10),
                      ),
                      child: Row(
                        children: [
                          ...headerCells,
                          if (menuColumn) const SizedBox(width: _menuColumnWidth),
                        ],
                      ),
                    ),
                    if (rowsExpand) Expanded(child: rowsContent),
                    if (!rowsExpand) rowsContent,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRow(BuildContext context, int index) {
    final section = widget.sectionLabel?.call(index);
    if (section != null) {
      final theme = SailTheme.of(context);
      return Container(
        height: _cellHeight,
        alignment: Alignment.bottomLeft,
        padding: const EdgeInsets.fromLTRB(SailStyleValues.padding08, 0, SailStyleValues.padding08, 8),
        child: SailText.primary12(section, bold: true, color: theme.colors.textSecondary),
      );
    }
    final rowId = widget.getRowId(index);
    final isSelected = rowId == _selectedId;
    final isLastRow = index == widget.rowCount - 1;
    final zebra = index % 2 == 1 && !SailTheme.of(context).isBitwindowV2 ? widget.altBackgroundColor : null;
    final bgColor = widget.rowBackgroundColor?.call(index) ?? zebra;
    return _TableRow(
      cells: _cells(context, index, isSelected),
      widths: _widths,
      height: _cellHeight,
      selected: isSelected,
      backgroundColor: bgColor,
      grid: widget.drawGrid,
      handleSpacers: widget.resizableColumns,
      drawBorder: widget.drawLastRowsBorder || !isLastRow,
      onPressed: () => _handleRowSelection(rowId),
      onDoubleTap: widget.onDoubleTap == null ? null : () => widget.onDoubleTap!(rowId),
      contextMenuItems: widget.contextMenuItems,
      menuColumn: _menuColumn(context),
      menuButton: widget.rowHasMenu?.call(rowId) ?? true,
      rowId: rowId,
    );
  }

  void _resizeColumns(double parentWidth, {bool force = false}) {
    if (parentWidth <= 0 || !mounted) {
      return;
    }

    setState(() {
      _autoSizeColumns(parentWidth);
    });
  }

  void _autoSizeColumns(double tableWidth) {
    _widths.clear();
    final availableWidth = tableWidth - (_menuColumn(context) ? _menuColumnWidth : 0);

    final columnWidths = List<double>.filled(_numColumns!, 0);
    final fixedColumns = List<bool>.filled(_numColumns!, false);

    final headers = _headers(context);
    final headerWidths = List<double>.filled(_numColumns!, 0);
    for (int col = 0; col < headers.length; col++) {
      final header = headers[col];
      final sorted = header is SailTableHeaderCell && header.sortable && _sourceColumn(col) == _sortColumnIndex;
      headerWidths[col] = _calculateColumnWidth(header) + (sorted ? _sortArrowGap + _sortArrowSize : 0);
      columnWidths[col] = max(columnWidths[col], headerWidths[col]);
    }

    final rowsToSample = _sampleRows();

    final hugging = List<bool>.filled(_numColumns!, false);
    final filling = List<bool>.filled(_numColumns!, false);
    final shrinking = List<bool>.filled(_numColumns!, false);
    for (int row in rowsToSample) {
      final cells = _cells(context, row, false);
      for (int col = 0; col < cells.length && col < _numColumns!; col++) {
        final cell = cells[col];
        if (cell is SailTableCell && cell.fill) {
          filling[col] = true;
        }
        if (cell is SailTableCell && cell.shrink) {
          shrinking[col] = true;
        }
        if (cell is SailTableCell && (cell.width != null || cell.hugContent)) {
          fixedColumns[col] = true;
          hugging[col] = hugging[col] || cell.hugContent;
        }
        final cellWidth = _calculateColumnWidth(cell);
        columnWidths[col] = max(columnWidths[col], cellWidth);
      }
    }

    // A hugging column takes no spare width, so a row outside the sample would
    // render in a column too narrow for it.
    if (hugging.contains(true) && rowsToSample.length < widget.rowCount) {
      for (int row = 0; row < widget.rowCount; row++) {
        if (_isSection(row)) {
          continue;
        }
        final cells = _cells(context, row, false);
        for (int col = 0; col < cells.length && col < _numColumns!; col++) {
          if (!hugging[col]) {
            continue;
          }
          columnWidths[col] = max(columnWidths[col], _calculateColumnWidth(cells[col]));
        }
      }
    }

    _hugging = hugging;
    _restColumns = [for (int i = 0; i < _numColumns!; i++) filling[i] || shrinking[i]];
    _dragged.clear();
    for (int i = 0; i < _numColumns!; i++) {
      columnWidths[i] = max(columnWidths[i], widget.minColumnWidths[_sourceColumn(i)] ?? 0);
      if (fixedColumns[i]) {
        continue;
      }
      columnWidths[i] = max(columnWidths[i], defaultMinColumnWidth);
    }

    final fillColumn = filling.indexOf(true);
    final shrinkColumn = shrinking.indexOf(true);
    if (fillColumn >= 0) {
      columnWidths[fillColumn] = _restWidth(columnWidths, headerWidths, fillColumn, availableWidth);
    } else {
      if (shrinkColumn >= 0) {
        columnWidths[shrinkColumn] = min(
          columnWidths[shrinkColumn],
          _restWidth(columnWidths, headerWidths, shrinkColumn, availableWidth),
        );
      }
      _stretchToFill(columnWidths, fixedColumns, availableWidth);
    }

    _widths.addAll(columnWidths);
  }

  /// The width the other columns leave to [column], but never less than its header.
  double _restWidth(List<double> columnWidths, List<double> headerWidths, int column, double availableWidth) {
    final handleWidth = widget.resizableColumns ? (_numColumns! - 1) * 8.0 : 0.0;
    var others = 0.0;
    for (int i = 0; i < _numColumns!; i++) {
      if (i != column) {
        others += columnWidths[i];
      }
    }
    return max(max(defaultMinColumnWidth, headerWidths[column]), availableWidth - handleWidth - others);
  }

  void _stretchToFill(
    List<double> columnWidths,
    List<bool> fixedColumns,
    double availableWidth,
  ) {
    final handleWidth = widget.resizableColumns ? (_numColumns! - 1) * 8.0 : 0.0;
    final contentWidth = columnWidths.fold<double>(0, (prev, e) => prev + e);
    final slack = availableWidth - handleWidth - contentWidth;
    if (slack <= 0) {
      return;
    }

    final growable = <int>[];
    for (int i = 0; i < _numColumns!; i++) {
      if (!fixedColumns[i]) {
        growable.add(i);
      }
    }
    if (growable.isEmpty) {
      return;
    }

    final share = slack / growable.length;
    for (final i in growable) {
      columnWidths[i] += share;
    }
  }

  double _calculateColumnWidth(Widget widget) {
    String text = '';
    TextStyle? textStyle;

    // A cell renders at thirteen, so a measurement at twelve leaves the widest
    // value one ellipsis short of its own column.
    if (widget is SailTableCell) {
      if (widget.width != null) {
        return widget.width!;
      }
      text = widget.value;
      textStyle = SailStyleValues.thirteen.copyWith(
        fontFamily: SailTheme.of(context).chrome.textFamily(monospace: widget.monospace),
      );
      final textWidth =
          _calculateTextWidth(text, textStyle, (widget.padding ?? _cellPadding(context)).horizontal) +
          widget.leadingWidth;
      final width = min(textWidth, widget.maxColumnWidth ?? double.infinity);
      final secondary = widget.secondaryValue;
      if (secondary == null || widget.child != null) {
        return width;
      }
      final secondaryStyle = SailStyleValues.twelve.copyWith(
        fontFamily: SailTheme.of(context).chrome.textFamily(monospace: widget.monospace),
      );
      if (_secondaryInline(context)) {
        return width + _inlineGap + _calculateTextWidth(secondary, secondaryStyle, 0);
      }
      return max(
        width,
        _calculateTextWidth(secondary, secondaryStyle, (widget.padding ?? _cellPadding(context)).horizontal),
      );
    } else if (widget is SailTableHeaderCell) {
      text = widget.name;
      textStyle = SailStyleValues.thirteen.copyWith(
        fontFamily: SailTheme.of(context).chrome.textFamily(),
        fontWeight: SailStyleValues.boldWeight,
      );
      return _calculateTextWidth(text, textStyle, (widget.padding ?? _cellPadding(context)).horizontal);
    }

    return _calculateTextWidth(text, SailStyleValues.thirteen, _cellPadding(context).horizontal);
  }

  double _calculateTextWidth(String text, TextStyle textStyle, double padding) {
    if (text.isNotEmpty) {
      final textPainter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style
              .merge(textStyle)
              .copyWith(
                fontFeatures: SailTheme.of(context).chrome.tableFontFeatures,
              ),
        ),
        textDirection: TextDirection.ltr,
        // The same scaler SailText renders with, clamp included.
        textScaler: MediaQuery.of(context).textScaler.clamp(maxScaleFactor: 2),
      );
      textPainter.layout();
      final width = textPainter.width;
      textPainter.dispose();
      return width + padding + 1;
    }

    return defaultMinColumnWidth;
  }

  void _checkScrollPosition() {
    if (widget.onScrollApproachingEnd == null) {
      return;
    }
    if (_verticalController.position.extentAfter < 100) {
      widget.onScrollApproachingEnd!();
    }
  }

  /// Widens only the sorted column, so widths the user dragged stay.
  void _fitSortedHeader() {
    final source = _sortColumnIndex;
    final index = source == null ? null : _shownColumn(source);
    if (index == null || index >= _widths.length) {
      return;
    }
    final header = _headers(context)[index];
    if (header is! SailTableHeaderCell || !header.sortable) {
      return;
    }
    _widths[index] = max(_widths[index], _calculateColumnWidth(header) + _sortArrowGap + _sortArrowSize);
  }

  void _handleSort(int columnIndex) {
    if (!mounted) {
      return;
    }
    final ascending = _sortColumnIndex != columnIndex || !_sortAscending;
    final columnChanged = _sortColumnIndex != columnIndex;
    setState(() {
      _sortColumnIndex = columnIndex;
      _sortAscending = ascending;
      if (columnChanged) {
        _fitSortedHeader();
      }
    });
    widget.onSort?.call(columnIndex, ascending);
  }

  void _handleColumnResize(int column, double delta) {
    if (!widget.resizableColumns || !mounted) {
      return;
    }

    setState(() {
      final minWidth = max(defaultMinColumnWidth, widget.minColumnWidths[_sourceColumn(column)] ?? 0);
      final maxWidth = max(minWidth, _currentConstraints!.maxWidth);
      final newWidth = (_startColumnWidth + delta).clamp(minWidth, maxWidth);

      _widths[column] = newWidth;
      _dragged.add(column);
      widget.onColumnWidthsChanged?.call(_widths);
    });
  }

  void _handleRowSelection(String rowId) {
    widget.onRowTap?.call(rowId);
    if (!widget.selectableRows) {
      return;
    }
    setState(() {
      _selectedId = _selectedId == rowId ? null : rowId;
    });
    widget.onSelectedRow?.call(_selectedId);
  }
}

/// A sliver that holds a box with a [SailTable] in a scroll view. The box is
/// [minHeight] tall, or taller so that each row shows. With a [minHeight] of 0,
/// the box takes the height of its content. The table builds only
/// the rows in or near the viewport, and does not scroll on its own.
class SliverSailTable extends StatelessWidget {
  const SliverSailTable({super.key, required this.minHeight, required this.child});

  final double minHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fit = _SailTableFit(minHeight: minHeight, child: child);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final start = constraints.scrollOffset + constraints.cacheOrigin;
        return SliverToBoxAdapter(
          child: _SailTableWindow(start: start, end: start + constraints.remainingCacheExtent, child: fit),
        );
      },
    );
  }
}

/// The part of a [SliverSailTable] box in or near the viewport, in box coordinates.
class _SailTableWindow extends InheritedWidget {
  const _SailTableWindow({required this.start, required this.end, required super.child});

  final double start;
  final double end;

  @override
  bool updateShouldNotify(_SailTableWindow oldWidget) => start != oldWidget.start || end != oldWidget.end;
}

class _SailTableFit extends SingleChildRenderObjectWidget {
  const _SailTableFit({required this.minHeight, required super.child});

  final double minHeight;

  @override
  _RenderSailTableFit createRenderObject(BuildContext context) => _RenderSailTableFit(minHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderSailTableFit renderObject) {
    renderObject.minHeight = minHeight;
  }
}

class _RenderSailTableFit extends RenderProxyBox {
  _RenderSailTableFit(this._minHeight);

  double _minHeight;
  set minHeight(double value) {
    if (value == _minHeight) {
      return;
    }
    _minHeight = value;
    markNeedsLayout();
  }

  final Set<_RenderLazyRows> _rows = {};

  double get _missing => _rows.fold(0, (m, rows) => max(m, rows.missing));

  // Loose, so the child is no relayout boundary: a row count change inside it
  // lays out this box again.
  BoxConstraints _upTo(double height) => BoxConstraints(
    minWidth: constraints.minWidth,
    maxWidth: constraints.maxWidth,
    maxHeight: constraints.constrainHeight(height),
  );

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(_upTo(_minHeight > 0 ? _minHeight : double.infinity), parentUsesSize: true);
    final missing = _missing;
    if (missing > 0) {
      child.layout(_upTo(child.size.height + missing), parentUsesSize: true);
    }
    size = constraints.constrain(Size(child.size.width, max(child.size.height, _minHeight)));
  }
}

class _LazyRows extends StatefulWidget {
  const _LazyRows({required this.rowCount, required this.rowHeight, required this.builder});

  final int rowCount;
  final double rowHeight;
  final IndexedWidgetBuilder builder;

  @override
  State<_LazyRows> createState() => _LazyRowsState();
}

class _LazyRowsState extends State<_LazyRows> {
  final Map<int, Widget> _built = {};
  Widget? _last;
  int _first = 0;
  int _end = 0;
  double _top = 0;
  bool _checkScheduled = false;

  @override
  void didUpdateWidget(_LazyRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    _built.clear();
    _last = null;
  }

  double? _measureTop() {
    final box = context.findRenderObject();
    final fit = context.findAncestorRenderObjectOfType<_RenderSailTableFit>();
    if (box is! RenderBox || fit == null || !box.attached || !box.hasSize) {
      return null;
    }
    return box.localToGlobal(Offset.zero, ancestor: fit).dy;
  }

  void _checkTop(Duration _) {
    _checkScheduled = false;
    if (!mounted) {
      return;
    }
    final top = _measureTop();
    if (top != null && top != _top) {
      setState(() => _last = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final window = context.dependOnInheritedWidgetOfExactType<_SailTableWindow>()!;
    _top = _measureTop() ?? _top;
    final h = widget.rowHeight;
    final first = ((window.start - _top) / h).floor().clamp(0, widget.rowCount);
    final end = ((window.end - _top) / h).ceil().clamp(first, widget.rowCount);
    if (_last != null && first == _first && end == _end) {
      return _last!;
    }
    _first = first;
    _end = end;
    _built.removeWhere((i, _) => i < first || i >= end);
    // The clip and the repaint boundaries match the layers of a ListView, so a
    // fractional scroll offset puts each row on the same pixels.
    _last = _RowsExtent(
      extent: widget.rowCount * h,
      child: RepaintBoundary(
        child: ClipRect(
          child: Stack(
            children: [
              for (var i = first; i < end; i++)
                _built.putIfAbsent(
                  i,
                  () => Positioned(
                    key: ValueKey(i),
                    top: i * h,
                    left: 0,
                    right: 0,
                    height: h,
                    child: RepaintBoundary(child: widget.builder(context, i)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!_checkScheduled) {
      _checkScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback(_checkTop);
    }
    return _last!;
  }
}

class _RowsExtent extends SingleChildRenderObjectWidget {
  const _RowsExtent({required this.extent, required super.child});

  final double extent;

  @override
  _RenderLazyRows createRenderObject(BuildContext context) => _RenderLazyRows(extent);

  @override
  void updateRenderObject(BuildContext context, _RenderLazyRows renderObject) {
    renderObject.extent = extent;
  }
}

/// Tells the enclosing [_RenderSailTableFit] how much taller it must be to
/// show each row. It lays out inside the fit box, which has no relayout
/// boundary below it.
class _RenderLazyRows extends RenderProxyBox {
  _RenderLazyRows(this._extent);

  double _extent;
  set extent(double value) {
    if (value == _extent) {
      return;
    }
    _extent = value;
    markNeedsLayout();
  }

  double missing = 0;
  _RenderSailTableFit? _fit;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    var node = parent;
    while (node != null && node is! _RenderSailTableFit) {
      node = node.parent;
    }
    _fit = node as _RenderSailTableFit?;
    _fit?._rows.add(this);
  }

  @override
  void detach() {
    _fit?._rows.remove(this);
    _fit = null;
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    missing = _extent - size.height;
  }
}

class _ResizeHandle extends StatefulWidget {
  final int index;
  final void Function(int index) onDragStart;
  final void Function(int index, double globalX, double startX) onDragUpdate;

  const _ResizeHandle({
    required this.index,
    required this.onDragStart,
    required this.onDragUpdate,
  });

  @override
  State<_ResizeHandle> createState() => _ResizeHandleState();
}

class _ResizeHandleState extends State<_ResizeHandle> {
  double _dragStartX = 0;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (details) {
          widget.onDragStart(widget.index);
          _dragStartX = details.globalPosition.dx;
        },
        onHorizontalDragUpdate: (details) {
          widget.onDragUpdate(
            widget.index,
            details.globalPosition.dx,
            _dragStartX,
          );
        },
        child: Container(
          width: 8,
          decoration: context.sailTheme.isBitwindowV2
              ? null
              : BoxDecoration(
                  border: Border(
                    left: BorderSide(color: context.sailTheme.colors.divider),
                  ),
                ),
          child: const SizedBox(height: 20),
        ),
      ),
    );
  }
}

class _TableRow extends StatefulWidget {
  const _TableRow({
    required this.cells,
    required this.onPressed,
    required this.selected,
    required this.widths,
    required this.height,
    required this.grid,
    required this.handleSpacers,
    required this.drawBorder,
    this.backgroundColor,
    this.onDoubleTap,
    this.contextMenuItems,
    this.menuColumn = false,
    this.menuButton = true,
    required this.rowId,
  });

  final List<Widget> cells;
  final VoidCallback onPressed;
  final bool selected;
  final Color? backgroundColor;
  final List<double> widths;
  final double height;
  final bool grid;

  /// True leaves the gap of each header resize handle between the cells.
  final bool handleSpacers;
  final bool drawBorder;
  final void Function()? onDoubleTap;
  final List<SailMenuEntity> Function(String rowId)? contextMenuItems;

  /// True ends the row with a "…" that opens [contextMenuItems].
  final bool menuColumn;

  /// False leaves the "…" cell of [menuColumn] empty.
  final bool menuButton;
  final String rowId;

  @override
  State<_TableRow> createState() => _TableRowState();
}

class _TableRowState extends State<_TableRow> {
  bool isHovered = false;

  void _showContextMenu(
    BuildContext context,
    Offset position,
    String value,
    String rowId,
  ) {
    showSailMenu(
      context: context,
      preferredAnchorPoint: position,
      menu: SailMenu(
        items: [
          SailMenuItem(
            onSelected: () {
              Clipboard.setData(ClipboardData(text: value));
            },
            child: SailText.primary12('Copy'),
          ),
          ...?widget.contextMenuItems?.call(rowId),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    var isWindows = context.isWindows;
    final phone = SailStyleValues.phoneLayout(context);
    final v2 = theme.isBitwindowV2;

    var cellWidgets = <Widget>[];
    int i = 0;
    for (var cell in widget.cells) {
      final String? cellValue = cell is SailTableCell ? cell.copyValue ?? cell.value : null;

      // Add the cell
      cellWidgets.add(
        SizedBox(
          width: widget.widths[i],
          height: widget.height,
          child: MouseRegion(
            cursor: cellValue != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onSecondaryTapDown: cellValue != null
                  ? (details) => _showContextMenu(
                      context,
                      details.globalPosition,
                      cellValue,
                      widget.rowId,
                    )
                  : null,
              onLongPressStart: cellValue != null && phone
                  ? (details) => _showContextMenu(
                      context,
                      details.globalPosition,
                      cellValue,
                      widget.rowId,
                    )
                  : null,
              child: Container(
                decoration: widget.grid && !v2
                    ? BoxDecoration(
                        border: Border(
                          right: BorderSide(
                            color: theme.colors.divider,
                            width: 1.0,
                          ),
                        ),
                      )
                    : null,
                width: double.infinity,
                height: double.infinity,
                child: cell,
              ),
            ),
          ),
        ),
      );

      // Add a spacer for resize handle width (except for last cell)
      if (i < widget.cells.length - 1 && widget.handleSpacers) {
        cellWidgets.add(
          const SizedBox(width: 8), // Same width as resize handle
        );
      }

      i += 1;
    }

    if (widget.menuColumn) {
      cellWidgets.add(
        SizedBox(
          width: _menuColumnWidth,
          height: widget.height,
          child: widget.menuButton
              ? Center(
                  child: SailRowMenuButton(
                    filled: false,
                    items: () => widget.contextMenuItems!(widget.rowId),
                  ),
                )
              : null,
        ),
      );
    }

    Widget contents;

    if (v2) {
      contents = DecoratedBox(
        decoration: BoxDecoration(
          color: widget.selected
              ? theme.chrome.tableSelection ?? theme.colors.formField
              : isHovered
              ? (theme.chrome.tableSelection ?? theme.colors.formField).withValues(alpha: 0.5)
              : widget.backgroundColor,
          border: widget.drawBorder ? Border(bottom: BorderSide(color: theme.colors.divider)) : null,
        ),
        child: Row(children: cellWidgets),
      );
    } else if (isWindows || widget.grid) {
      contents = DecoratedBox(
        decoration: BoxDecoration(
          color: widget.selected || isHovered ? theme.colors.backgroundSecondary : widget.backgroundColor,
          border: widget.drawBorder
              ? Border(
                  bottom: BorderSide(color: theme.colors.divider, width: 1.0),
                )
              : null,
        ),
        child: Row(children: cellWidgets),
      );
    } else {
      contents = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(
            Radius.circular(SailStyleValues.padding04),
          ),
          color: widget.selected || isHovered ? theme.colors.backgroundSecondary : widget.backgroundColor,
        ),
        child: Row(children: cellWidgets),
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => isHovered = true),
      onExit: (_) => setState(() => isHovered = false),
      child: GestureDetector(
        onTap: () {
          widget.onPressed();
        },
        onDoubleTapDown: widget.onDoubleTap == null
            ? null
            : (_) {
                widget.onDoubleTap!();
              },
        behavior: HitTestBehavior.translucent,
        child: contents,
      ),
    );
  }
}

class SailTableCell extends StatelessWidget {
  const SailTableCell({
    required this.value,
    this.secondaryValue,
    this.copyValue,
    this.child,
    this.width,
    this.alignment = Alignment.centerLeft,
    this.padding,
    this.plainIconTheme,
    this.selectedIconTheme,
    this.textColor,
    this.backgroundColor,
    this.monospace = false,
    this.italic = false,
    this.hugContent = false,
    this.fill = false,
    this.shrink = false,
    this.maxColumnWidth,
    this.leadingWidth = 0,
    super.key,
  });

  final String value;

  /// A second line under [value] about the same item, such as a txid under a title. Ignored with a [child].
  final String? secondaryValue;
  final String? copyValue;
  final Widget? child;
  // Width override for cells whose child is wider than the value text.
  final double? width;

  /// True keeps the column at the width its widest value needs, so the free
  /// width of the table goes to the columns that can use it.
  final bool hugContent;

  /// True gives the column the width the other columns leave, also when its widest value needs more.
  final bool fill;

  /// True lets the column give up width when the row is wider than the table.
  /// Spare width goes to all columns, as with no [fill].
  final bool shrink;

  /// The most width [value] asks of its column. A longer value ends in an ellipsis.
  final double? maxColumnWidth;

  /// The width of what [child] shows before [value], such as a dot.
  final double leadingWidth;
  final Alignment alignment;

  /// null takes the theme's cell padding.
  final EdgeInsets? padding;
  final SailSVGAsset? plainIconTheme;
  final SailSVGAsset? selectedIconTheme;
  final Color? textColor;
  final Color? backgroundColor;
  final bool monospace;
  final bool italic;
  @override
  Widget build(BuildContext context) {
    var tableRow = context.findAncestorWidgetOfExactType<_TableRow>();
    assert(tableRow != null, 'Table cell needs to be a child of SailTable');

    return Container(
      alignment: alignment,
      padding: padding ?? _cellPadding(context),
      color: backgroundColor,
      child:
          child ??
          (secondaryValue == null
              ? SailText.primary13(value, color: textColor, monospace: monospace, italic: italic, overflow: null)
              : _secondaryInline(context)
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: _inlineGap,
                  children: [
                    Flexible(
                      child: SailText.primary13(
                        value,
                        color: textColor,
                        monospace: monospace,
                        italic: italic,
                        maxLines: 1,
                      ),
                    ),
                    SailText.primary12(
                      secondaryValue!,
                      color: SailTheme.of(context).colors.textSecondary,
                      monospace: monospace,
                      maxLines: 1,
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: alignment.x > 0 ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    SailText.primary13(value, color: textColor, monospace: monospace, italic: italic, maxLines: 1),
                    const SizedBox(height: 1),
                    SailText.primary12(
                      secondaryValue!,
                      color: SailTheme.of(context).colors.textSecondary,
                      monospace: monospace,
                      maxLines: 1,
                    ),
                  ],
                )),
    );
  }
}

class SailTableHeaderCell extends StatelessWidget {
  const SailTableHeaderCell({
    required this.name,
    this.alignment = Alignment.centerLeft,
    this.padding,
    this.onSort,
    this.sortable = true,
    this.isSorted = false,
    this.isAscending = true,
    this.filterWidget,
    super.key,
  });

  final String name;
  final Alignment alignment;

  /// null takes the theme's cell padding.
  final EdgeInsets? padding;
  final VoidCallback? onSort;

  /// False when a tap on the header must not sort the table.
  final bool sortable;
  final bool isSorted;
  final bool isAscending;
  final Widget? filterWidget;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);

    return GestureDetector(
      onTap: onSort,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: padding ?? _cellPadding(context),
        alignment: alignment,
        child: Row(
          children: [
            Expanded(
              child: Row(
                mainAxisAlignment: switch (alignment.x) {
                  > 0 => MainAxisAlignment.end,
                  < 0 => MainAxisAlignment.start,
                  _ => MainAxisAlignment.center,
                },
                children: [
                  Flexible(
                    child: theme.isBitwindowV2
                        ? SailText.primary12(name, bold: true, color: theme.colors.textSecondary)
                        : SailText.primary13(
                            name,
                            bold: true,
                            overflow: TextOverflow.ellipsis,
                            color: theme.colors.textSecondary,
                          ),
                  ),
                  if (isSorted) ...[
                    const SizedBox(width: _sortArrowGap),
                    SailSVG.fromAsset(
                      isAscending ? SailSVGAsset.arrowUp : SailSVGAsset.arrowDown,
                      width: _sortArrowSize,
                      height: _sortArrowSize,
                      color: theme.colors.inactiveNavText,
                    ),
                  ],
                ],
              ),
            ),
            ?filterWidget,
          ],
        ),
      ),
    );
  }
}

/// Formats a [date] according to the user's locale and time format preference.
String formatDate(DateTime date, {bool long = true}) {
  // Try to infer 24-hour format from locale
  final use24Hour = _is24HourLocale(intl.Intl.getCurrentLocale());

  // Choose format string based on 24-hour preference
  var dateFormat = use24Hour ? 'yyyy MMM dd HH:mm' : 'yyyy MMM dd hh:mm a';
  if (!long) {
    // For short format, include year only if date is from a different year
    final now = DateTime.now();
    if (date.year != now.year) {
      dateFormat = use24Hour ? "MMM dd ''yy HH:mm" : "MMM dd ''yy hh:mm a";
    } else {
      dateFormat = use24Hour ? 'MMM dd HH:mm' : 'MMM dd hh:mm a';
    }
  }

  return cachedDateFormat(dateFormat, intl.Intl.getCurrentLocale()).format(date.toLocal());
}

final _dateFormats = <(String, String), intl.DateFormat>{};

/// One [intl.DateFormat] per pattern and locale, built on first use.
intl.DateFormat cachedDateFormat(String pattern, String locale) =>
    _dateFormats.putIfAbsent((pattern, locale), () => intl.DateFormat(pattern, locale));

/// Heuristic: Returns true if the locale is likely to use 24-hour time.
/// This is not perfect, but covers common cases.
bool _is24HourLocale(String locale) {
  // Locales that typically use 12-hour time
  const twelveHourLocales = [
    'en_US', 'en_PH', 'en_CA', 'en_AU', 'en_NZ', 'en_IE', 'en_IN',
    // Add more as needed
  ];
  return !twelveHourLocales.contains(locale);
}

const _inlineGap = 4.0;

/// True when a row is too short for a second line, so the secondary value follows the value.
bool _secondaryInline(BuildContext context) => SailTheme.of(context).chrome.density.tableRowHeight < 36;

EdgeInsets _cellPadding(BuildContext context) =>
    EdgeInsets.symmetric(horizontal: SailTheme.of(context).chrome.density.tableCellPadding);
