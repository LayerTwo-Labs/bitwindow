import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:sail_ui/sail_ui.dart';

/// A rotating Bitcoin / liberty quote: a full-width slim strip in Classic, plain grey text outside it.
///
/// Outside Classic, quotes auto-advance every 5 minutes; the prev/next arrows
/// change the quote (and reset that timer).
///
/// Quotes are loaded from `packages/sail_ui/assets/quotes.json` by default.
/// Tests can inject a custom list via [quotes] to bypass asset loading.
class QuoteBar extends StatefulWidget {
  final List<Map<String, String>>? quotes;

  /// Controls shown left of the quote, behind a divider.
  final Widget? leading;

  const QuoteBar({super.key, this.quotes, this.leading});

  @override
  State<QuoteBar> createState() => _QuoteBarState();
}

class _QuoteBarState extends State<QuoteBar> {
  static const Duration _rotationInterval = Duration(minutes: 5);

  List<_Quote> _quotes = const [];
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.quotes != null) {
      final list = widget.quotes!.map(_Quote.fromMap).toList();
      if (list.isNotEmpty) {
        _quotes = list;
        WidgetsBinding.instance.addPostFrameCallback((_) => _startTimer());
      }
    } else {
      _loadQuotes();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadQuotes() async {
    try {
      final raw = await rootBundle.loadString(
        'packages/sail_ui/assets/quotes.json',
      );
      final list = (json.decode(raw) as List<dynamic>)
          .map(
            (e) => _Quote.fromMap(
              (e as Map).cast<String, dynamic>(),
            ),
          )
          .toList();

      if (!mounted || list.isEmpty) {
        return;
      }

      setState(() {
        _quotes = list;
      });
      _startTimer();
    } catch (_) {
      // On failure, bar simply stays empty — no crash.
    }
  }

  void _startTimer() {
    _timer?.cancel();
    if (!mounted || context.sailTheme.isClassic) {
      return;
    }
    _timer = Timer.periodic(_rotationInterval, (_) {
      if (!mounted || _quotes.isEmpty) {
        return;
      }
      setState(() {
        _index = (_index + 1) % _quotes.length;
      });
    });
  }

  void _advance(int delta) {
    if (_quotes.isEmpty) {
      return;
    }
    setState(() {
      _index = (_index + delta) % _quotes.length;
      if (_index < 0) {
        _index += _quotes.length;
      }
    });
    _startTimer();
  }

  Widget _modernArrow(String key, SailSVGAsset icon, int delta) => SailTappable(
    key: ValueKey(key),
    borderRadius: BorderRadius.circular(14),
    onTap: _quotes.isEmpty ? null : () async => _advance(delta),
    child: SizedBox.square(
      dimension: 28,
      child: Center(
        child: SailSVG.fromAsset(icon, width: 14, height: 14, color: context.sailTheme.colors.textSecondary),
      ),
    ),
  );

  Widget _arrow(String key, SailSVGAsset icon, int delta) => SailButton(
    key: ValueKey(key),
    icon: icon,
    variant: ButtonVariant.icon,
    small: true,
    iconHeight: 10,
    iconWidth: 10,
    padding: const EdgeInsets.all(4),
    onPressed: _quotes.isEmpty ? null : () async => _advance(delta),
  );

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final classic = context.sailTheme.isClassic;
    final quote = _quotes.isEmpty ? null : _quotes[_index];
    final leading = widget.leading;
    final arrow = classic ? _arrow : _modernArrow;
    final previous = arrow('quote_bar_prev', SailSVGAsset.chevronLeft, -1);
    final next = arrow('quote_bar_next', SailSVGAsset.chevronRight, 1);

    if (!classic) {
      return Row(
        spacing: 12,
        children: [
          previous,
          Expanded(
            child: quote == null
                ? const SizedBox(height: 32)
                : Column(
                    children: [
                      SailText.secondary13(quote.quote, textAlign: TextAlign.center),
                      const SizedBox(height: 2),
                      SailText.secondary13('— ${quote.author}', textAlign: TextAlign.center),
                    ],
                  ),
          ),
          next,
        ],
      );
    }

    return Container(
      constraints: BoxConstraints(minHeight: 56, maxHeight: leading == null ? 72 : double.infinity),
      decoration: BoxDecoration(
        color: colors.backgroundSecondary,
        border: Border.all(color: colors.border),
        borderRadius: context.sailTheme.chrome.radius,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null)
            Container(
              padding: const EdgeInsets.only(left: 4, right: 12),
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                border: Border(right: BorderSide(color: colors.border)),
              ),
              child: leading,
            ),
          previous,
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: quote == null
                  ? const SizedBox.shrink()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SailText.primary14(
                          quote.quote,
                          italic: true,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        SailText.secondary13('— ${quote.author}', textAlign: TextAlign.center),
                      ],
                    ),
            ),
          ),
          next,
        ],
      ),
    );
  }
}

/// Rows of label, control and action, aligned in columns.
class QuoteBarControls extends StatelessWidget {
  final List<({String label, Widget control, Widget action})> rows;

  const QuoteBarControls({super.key, required this.rows});

  @override
  Widget build(BuildContext context) {
    return Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (final (i, row) in rows.indexed)
          TableRow(
            children: [
              _cell(i, SailText.secondary13(row.label), right: 8),
              _cell(i, row.control, right: 12),
              _cell(i, row.action),
            ],
          ),
      ],
    );
  }

  Widget _cell(int row, Widget child, {double right = 0}) => Padding(
    padding: EdgeInsets.only(top: row == 0 ? 0 : 4, right: right),
    child: Align(alignment: Alignment.centerLeft, child: child),
  );
}

class _Quote {
  final String quote;
  final String author;

  const _Quote({required this.quote, required this.author});

  factory _Quote.fromMap(Map<String, dynamic> map) {
    return _Quote(
      quote: (map['quote']?.toString()) ?? '',
      author: (map['author']?.toString()) ?? '',
    );
  }
}
