import 'dart:async';

import 'package:coinshift/widgets/swap/swap_nav.dart';
import 'package:coinshift/widgets/swap/swap_view.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The pages of CoinShift, in the order of their tabs.
enum SwapTab { buy, sell, headers }

/// A CoinShift page: its title, the tabs to the other CoinShift pages, and its cards.
class SwapToolPage extends StatelessWidget {
  final SwapTab tab;
  final List<Widget> Function(BuildContext context)? actions;
  final List<SailMenuEntity> Function(BuildContext context)? menuItems;
  final List<ModernFilterPill> pills;
  final List<Widget> Function(BuildContext context) children;

  const SwapToolPage({
    super.key,
    required this.tab,
    this.actions,
    this.menuItems,
    this.pills = const [],
    required this.children,
  });

  Future<void> _open(SwapTab tab) {
    final nav = GetIt.I.get<CoinShiftSwapNav>();
    return switch (tab) {
      SwapTab.buy => nav.openBuy(),
      SwapTab.sell => nav.openSell(),
      SwapTab.headers => nav.openHeaders(),
    };
  }

  @override
  Widget build(BuildContext context) => ModernToolPage(
    title: 'CoinShift',
    actions: actions,
    menuItems: menuItems,
    pills: pills,
    tabs: ModernPillTabs(
      labels: const ['Buy ECX', 'Sell ECX', 'Headers'],
      selected: tab.index,
      onChanged: (i) => unawaited(_open(SwapTab.values[i])),
      onCard: false,
    ),
    children: children,
  );
}

/// Shows the panel of what a model selects beside the page, also when another page makes the selection.
class SelectionPanel extends StatefulWidget {
  final Listenable model;

  /// Names the panel that the model selects. Null closes the panel.
  final String? Function() selected;

  /// Drops the selection, after the user closes the panel.
  final VoidCallback clear;
  final ModernPanelBuilder panel;
  final Widget child;

  const SelectionPanel({
    super.key,
    required this.model,
    required this.selected,
    required this.clear,
    required this.panel,
    required this.child,
  });

  @override
  State<SelectionPanel> createState() => _SelectionPanelState();
}

class _SelectionPanelState extends State<SelectionPanel> {
  String? _wanted;

  /// The panel on screen, and how to close it.
  (String, Future<void> Function())? _open;

  @override
  void initState() {
    super.initState();
    widget.model.addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    widget.model.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    final id = widget.selected();
    if (id == _wanted) {
      return;
    }
    _wanted = id;
    if (_open case (_, final close)) {
      _open = null;
      unawaited(close());
    }
    if (id != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(id));
    }
  }

  bool get _covered {
    for (var route = ModalRoute.of(context); route != null; route = ModalRoute.of(route.navigator!.context)) {
      if (!route.isCurrent) {
        return true;
      }
    }
    return false;
  }

  void _show(String id) {
    if (!mounted || _wanted != id) {
      return;
    }
    if (_covered) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(id));
      return;
    }
    unawaited(
      ModernColumns.show(context, id: id, toggle: false, phonePage: true, (context, close) {
        _open = (id, close);
        return _Closing(onClosed: () => _closed(id), child: widget.panel(context, close));
      }),
    );
  }

  void _closed(String id) {
    if (_open?.$1 == id) {
      _open = null;
    }
    if (_wanted == id) {
      _wanted = null;
      scheduleMicrotask(() {
        if (widget.selected() == id) {
          widget.clear();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Reports that its panel left the screen.
class _Closing extends StatefulWidget {
  final VoidCallback onClosed;
  final Widget child;

  const _Closing({required this.onClosed, required this.child});

  @override
  State<_Closing> createState() => _ClosingState();
}

class _ClosingState extends State<_Closing> {
  @override
  void dispose() {
    widget.onClosed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Sats as a short amount: four decimals, or eight where four are not exact.
String swapShortAmount(int sats) => sats % 10000 == 0 ? (sats / 100000000).toStringAsFixed(4) : swapAmount(sats);

/// The price of a swap in BTC per ECX, with four decimals or more.
String swapShortPrice(double btcPerEcx) =>
    swapPrice(btcPerEcx).replaceFirstMapped(RegExp(r'(\.\d{4}\d*?)0+$'), (match) => match[1]!);

/// Both sides of a swap, such as "0.5000 ECX for 0.0100 BTC".
String swapTitle(int escrowSats, int btcSats) =>
    '${swapShortAmount(escrowSats)} ECX for ${swapShortAmount(btcSats)} BTC';

/// The bond of a swap in ECX and percent.
String swapBondEcx(int bondSats, double percent) =>
    '${swapAmount(bondSats)} ECX (${swapBondPercent(bondSats, percent)})';

/// A row with the full id of a swap, which a tap copies.
class SwapIdRow extends StatelessWidget {
  final String label;
  final String id;

  /// Shows after the id.
  final String note;

  const SwapIdRow(this.label, this.id, {super.key, this.note = ''});

  @override
  Widget build(BuildContext context) =>
      ModernSumRow(label, '${swapShortId(id)}$note', chevron: false, onTap: () => copyValue(context, label, id));
}

/// The result of the last action: its error, or what it did.
class SwapActionText extends StatelessWidget {
  final String? error;
  final String? message;

  const SwapActionText({super.key, this.error, this.message});

  @override
  Widget build(BuildContext context) => switch ((error, message)) {
    (final error?, _) => ModernFormError(error),
    (_, final message?) => ModernNote(message),
    _ => const SizedBox.shrink(),
  };
}
