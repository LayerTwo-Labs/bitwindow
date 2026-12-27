import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/providers/price_history_provider.dart';

const double _axisWidth = 44;
const double _labelHeight = 22;
const String _emptyText = 'The chart fills as the price moves';

/// The chance range a chart shows, snapped to steps of 5 percent.
(double, double) chartBounds(List<PricePoint> points) {
  var low = 1.0;
  var high = 0.0;
  for (final point in points) {
    low = math.min(low, point.price);
    high = math.max(high, point.price);
  }
  // The span is a multiple of 20 points, so the four grid steps are whole fives.
  final span = math.max(1, ((high - low + 0.04) / 0.2).ceil()) * 0.2;
  if (span >= 1) return (0, 1);
  low = (((high + low - span) / 2 * 20).round() / 20).clamp(0.0, 1.0 - span);
  high = low + span;
  return (low, high);
}

/// Draws the price series of one outcome, with a crosshair under the pointer.
class PriceChart extends StatefulWidget {
  final List<PricePoint> points;
  final Color color;
  final double height;

  /// Called with the point under the pointer, and with null when it leaves.
  final ValueChanged<PricePoint?>? onHover;

  /// Writes a price for the axis and the tooltip. Null writes a percent.
  final String Function(double price)? formatPrice;

  /// Draws the line alone, with no axis, grid, fill or tooltip.
  final bool plain;

  const PriceChart({
    super.key,
    required this.points,
    required this.color,
    this.height = 220,
    this.onHover,
    this.formatPrice,
    this.plain = false,
  });

  @override
  State<PriceChart> createState() => _PriceChartState();
}

class _PriceChartState extends State<PriceChart> {
  int? _hovered;

  void _setHover(int? index) {
    if (index == _hovered) return;
    setState(() => _hovered = index);
    widget.onHover?.call(index == null ? null : widget.points[index]);
  }

  /// The newest point at or before the pointer.
  int _indexAt(double dx, double width) {
    final points = widget.points;
    final first = points.first.at.millisecondsSinceEpoch;
    final span = math.max(1, points.last.at.millisecondsSinceEpoch - first);
    final at = first + (dx / width).clamp(0.0, 1.0) * span;
    var index = 0;
    for (var i = 0; i < points.length; i++) {
      if (points[i].at.millisecondsSinceEpoch > at) break;
      index = i;
    }
    return index;
  }

  @override
  void didUpdateWidget(PriceChart old) {
    super.didUpdateWidget(old);
    if (_hovered != null && _hovered! >= widget.points.length) _hovered = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final points = widget.points;

    if (points.length < 2 && widget.plain) {
      return SizedBox(
        height: widget.height,
        child: const Center(child: ModernEmpty(_emptyText)),
      );
    }

    if (points.length < 2) {
      return Container(
        height: widget.height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: theme.colors.formField,
          borderRadius: theme.chrome.radius,
        ),
        child: SailText.secondary12(_emptyText),
      );
    }

    final (low, high) = chartBounds(points);
    final span = points.last.at.difference(points.first.at);
    final timeFormat = span.inHours <= 36 ? DateFormat.Hm() : DateFormat.MMMd();
    final hovered = _hovered == null ? null : points[_hovered!];
    final formatPrice = widget.formatPrice;

    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final plotWidth = math.max(1.0, constraints.maxWidth - (widget.plain ? 0 : _axisWidth));
          final plotHeight = widget.height - (widget.plain ? 0 : _labelHeight);
          final first = points.first.at.millisecondsSinceEpoch;
          final millis = math.max(1, points.last.at.millisecondsSinceEpoch - first);
          double xOf(PricePoint point) => (point.at.millisecondsSinceEpoch - first) / millis * plotWidth;

          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                top: 0,
                width: plotWidth,
                height: plotHeight,
                child: MouseRegion(
                  onHover: (event) => _setHover(_indexAt(event.localPosition.dx, plotWidth)),
                  onExit: (_) => _setHover(null),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (details) => _setHover(_indexAt(details.localPosition.dx, plotWidth)),
                    onHorizontalDragEnd: (_) => _setHover(null),
                    child: CustomPaint(
                      painter: _PriceChartPainter(
                        points: points,
                        line: widget.color,
                        grid: theme.colors.divider,
                        crosshair: theme.colors.textSecondary,
                        dotRing: theme.colors.backgroundSecondary,
                        low: low,
                        high: high,
                        hovered: _hovered,
                        plain: widget.plain,
                      ),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
              if (!widget.plain)
                for (var i = 0; i <= 4; i++)
                  Positioned(
                    left: plotWidth + 8,
                    top: plotHeight * i / 4 - 8,
                    child: SailText.secondary12(
                      formatPrice == null
                          ? '${((high - (high - low) * i / 4) * 100).round()}%'
                          : formatPrice(high - (high - low) * i / 4),
                    ),
                  ),
              if (!widget.plain)
                for (var i = 0; i < 4; i++)
                  Positioned(
                    left: plotWidth * i / 4,
                    bottom: 0,
                    child: SailText.secondary12(
                      timeFormat.format(points.first.at.add(Duration(milliseconds: (millis * i / 4).round()))),
                    ),
                  ),
              if (hovered != null && !widget.plain)
                Positioned(
                  left: (xOf(hovered) - 70).clamp(0.0, math.max(0.0, plotWidth - 140)),
                  top: 0,
                  width: 140,
                  child: IgnorePointer(
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: theme.colors.popoverBackground,
                          borderRadius: theme.chrome.radiusSmall,
                          border: Border.all(color: theme.colors.border),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          child: SailText.primary12(
                            '${formatPrice == null ? '${(hovered.price * 100).toStringAsFixed(1)}%' : formatPrice(hovered.price)} · ${DateFormat.MMMd().add_Hm().format(hovered.at)}',
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _PriceChartPainter extends CustomPainter {
  final List<PricePoint> points;
  final Color line;
  final Color grid;
  final Color crosshair;
  final Color dotRing;
  final double low;
  final double high;
  final int? hovered;
  final bool plain;

  _PriceChartPainter({
    required this.points,
    required this.line,
    required this.grid,
    required this.crosshair,
    required this.dotRing,
    required this.low,
    required this.high,
    required this.hovered,
    required this.plain,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final first = points.first.at.millisecondsSinceEpoch.toDouble();
    final last = points.last.at.millisecondsSinceEpoch.toDouble();
    final span = (last - first).abs() < 1 ? 1.0 : last - first;

    Offset at(PricePoint point) => Offset(
      (point.at.millisecondsSinceEpoch - first) / span * size.width,
      size.height - (point.price.clamp(low, high) - low) / (high - low) * size.height,
    );

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 4 && !plain; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final path = Path()..moveTo(at(points.first).dx, at(points.first).dy);
    for (final point in points.skip(1)) {
      path.lineTo(at(point).dx, at(point).dy);
    }

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    if (!plain) {
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [line.withValues(alpha: 0.22), line.withValues(alpha: 0)],
          ).createShader(Offset.zero & size),
      );
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    if (plain && hovered == null) return;
    final marked = hovered == null ? points.last : points[hovered!];
    final dot = at(marked);
    if (hovered != null) {
      canvas.drawLine(
        Offset(dot.dx, 0),
        Offset(dot.dx, size.height),
        Paint()
          ..color = crosshair.withValues(alpha: 0.5)
          ..strokeWidth = 1,
      );
    }
    canvas.drawCircle(dot, 5, Paint()..color = dotRing);
    canvas.drawCircle(dot, 3.5, Paint()..color = line);
  }

  @override
  bool shouldRepaint(_PriceChartPainter old) {
    if (old.line != line ||
        old.grid != grid ||
        old.hovered != hovered ||
        old.low != low ||
        old.high != high ||
        old.points.length != points.length) {
      return true;
    }
    for (var i = 0; i < points.length; i++) {
      if (old.points[i].price != points[i].price || old.points[i].at != points[i].at) return true;
    }
    return false;
  }
}

/// A small price line for a market card. Draws nothing under two points.
class Sparkline extends StatelessWidget {
  final List<PricePoint> points;
  final Color color;

  /// Null fills the room the parent gives.
  final double? width;
  final double? height;

  const Sparkline({
    super.key,
    required this.points,
    required this.color,
    this.width = 72,
    this.height = 28,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: points.length < 2
          ? null
          : CustomPaint(
              painter: _SparklinePainter(points: points, line: color),
            ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<PricePoint> points;
  final Color line;

  _SparklinePainter({required this.points, required this.line});

  @override
  void paint(Canvas canvas, Size size) {
    var first = points.first.at.millisecondsSinceEpoch.toDouble();
    var last = first;
    var low = points.first.price;
    var high = points.first.price;
    for (final point in points) {
      first = math.min(first, point.at.millisecondsSinceEpoch.toDouble());
      last = math.max(last, point.at.millisecondsSinceEpoch.toDouble());
      low = math.min(low, point.price);
      high = math.max(high, point.price);
    }
    final span = math.max(1.0, last - first);
    final range = math.max(0.02, high - low);
    final middle = (high + low) / 2;

    Offset at(PricePoint point) => Offset(
      (point.at.millisecondsSinceEpoch - first) / span * size.width,
      size.height / 2 - (point.price - middle) / range * (size.height - 4),
    );

    final path = Path()..moveTo(at(points.first).dx, at(points.first).dy);
    for (final point in points.skip(1)) {
      path.lineTo(at(point).dx, at(point).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter old) => old.line != line || old.points != points;
}
