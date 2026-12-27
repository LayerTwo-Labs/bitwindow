import 'dart:async';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Builds a side panel that closes itself with `close`.
typedef ModernPanelBuilder = Widget Function(BuildContext context, Future<void> Function() close);

/// A page of one main column with a column at its right. A panel shows in place of the right column. A narrow
/// window leaves out the right column, and a panel slides over the page.
class ModernColumns extends StatefulWidget {
  /// The narrowest page with two columns, which is a window of 1100 px beside the side nav.
  static const double twoColumnWidth = 820;

  /// The widest shell content. A wider screen centres it.
  static const double maxContentWidth = 1584;

  static const double sideWidth = 384;
  static const double maxSideWidth = 480;

  final Widget child;

  /// The right column. Null shows it only with a panel.
  final Widget? side;

  /// The user edits the page. The start of an edit closes the panel.
  final bool editing;

  /// False gives the page the full width while no panel and no [side] show.
  final bool reserveSide;

  /// The columns hold the whole route, so a context of the route above them also opens its panels here.
  final bool ofRoute;

  const ModernColumns({
    super.key,
    required this.child,
    this.side,
    this.editing = false,
    this.reserveSide = true,
    this.ofRoute = false,
  });

  static final Expando<ModernColumnsState> _routes = Expando();

  /// The columns around [context], or the columns that hold its route.
  static ModernColumnsState? _of(BuildContext context) =>
      context.findAncestorStateOfType<ModernColumnsState>() ??
      switch (ModalRoute.of(context)) {
        final route? => _routes[route],
        null => null,
      };

  /// The width of the right column of a page of [width].
  static double sideOf(double width) => min(maxSideWidth, max(sideWidth, (width - modernGap) / 3));

  static bool inColumn(BuildContext context) => context.getInheritedWidgetOfExactType<_SideColumn>() != null;

  /// Shows a panel beside the page of [context]. A second call with the same [id] closes it, or keeps it with no
  /// [toggle]. A phone shows a sheet, or the whole screen with [phonePage]. A panel [ofWallet] closes when the active
  /// wallet changes.
  static Future<void> show(
    BuildContext context,
    ModernPanelBuilder builder, {
    String? id,
    bool toggle = true,
    bool phonePage = false,
    bool ofWallet = false,
  }) async {
    if (ofWallet) {
      final panel = builder;
      builder = (context, close) => _OfWallet(close: close, child: panel(context, close));
    }
    if (phonePage && SailStyleValues.phoneLayout(context)) {
      return ModernPage.open(context, builder);
    }
    final columns = _of(context);
    if (columns == null || SailStyleValues.phoneLayout(context)) {
      return showSailSidePanel(context, builder);
    }
    columns.open(builder, id: id, toggle: toggle);
  }

  /// Shows a panel over the open one with a way back, or beside the page of [context] when no panel is open.
  static Future<void> step(
    BuildContext context,
    ModernPanelBuilder builder, {
    String? id,
    bool toggle = true,
    bool phonePage = false,
    bool ofWallet = false,
  }) async {
    if (ModernPanelStack.maybeOf(context) case final stack?) {
      stack.pushPanel(builder);
      return;
    }
    await show(
      context,
      id: id,
      toggle: toggle,
      phonePage: phonePage,
      ofWallet: ofWallet,
      (context, close) => ModernPanelStack(home: (context) => builder(context, close)),
    );
  }

  /// Shows a question over the open panel, which keeps its input, or beside the page of [context] when no panel is open.
  /// It stands over a page or a dialog that covers them. A panel that an action holds calls [refused] and shows nothing.
  static Future<void> ask(BuildContext context, ModernPanelBuilder builder, {VoidCallback? refused}) async {
    if (_covered(context)) {
      return showSailSidePanel(
        context,
        (context, close) => ModernPanelStack(home: (context) => builder(context, close)),
      );
    }
    if (ModernPanelStack.maybeOf(context) == null && !SailStyleValues.phoneLayout(context)) {
      if (_of(context) case final columns?) {
        if (!columns.ask(builder)) {
          refused?.call();
        }
        return;
      }
    }
    await step(context, builder);
  }

  /// True while a dialog or a page stands over the page of [context].
  static bool _covered(BuildContext context) {
    for (var route = ModalRoute.of(context); route != null; route = ModalRoute.of(route.navigator!.context)) {
      if (!route.isCurrent) {
        return true;
      }
    }
    return false;
  }

  @override
  State<ModernColumns> createState() => ModernColumnsState();
}

class ModernColumnsState extends State<ModernColumns> with SingleTickerProviderStateMixin {
  late final AnimationController _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  ModernPanelBuilder? _panel;
  String? _id;
  GlobalKey<ModernPanelStackState> _panelKey = GlobalKey();

  /// The panel that a resize moved to the sheet of a phone, and the close of that sheet.
  ({GlobalKey<ModernPanelStackState> key, Future<void> Function() close})? _sheet;

  /// The open panel is a question.
  bool _asks = false;
  Future<void> Function()? _closeQuestion;

  /// Keeps the page when a resize changes the layout around it.
  final GlobalKey _pageKey = GlobalKey();
  bool _oneColumn = false;

  /// An action of the panel runs, so the user cannot close or replace the panel.
  bool held = false;

  /// The page has no room for the right column, also on a phone.
  bool get oneColumn => _oneColumn || SailStyleValues.phoneLayout(context);

  void open(ModernPanelBuilder builder, {String? id, bool toggle = true}) {
    if (held) {
      return;
    }
    if (id != null && id == _id) {
      if (toggle) {
        unawaited(close());
      }
      return;
    }
    setState(() {
      _panel = builder;
      _id = id;
      _panelKey = GlobalKey();
      _asks = false;
      _closeQuestion = null;
    });
    _slide.forward(from: 0);
  }

  /// Shows a question of the page over the open panel. A question before it closes. False while an action holds the
  /// panel.
  bool ask(ModernPanelBuilder builder) {
    if (held) {
      return false;
    }
    final stack = _panelKey.currentState;
    if (_panel == null || _asks || stack == null) {
      open(builder);
      _asks = true;
      return true;
    }
    unawaited(_closeQuestion?.call());
    _closeQuestion = stack.pushPanel(builder);
    return true;
  }

  @override
  void didUpdateWidget(ModernColumns oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.editing != oldWidget.editing && !held) {
      unawaited(close());
    }
  }

  /// Closes the open panel when its id is one of [ids].
  Future<void> closePanel(Set<String> ids) async {
    if (ids.contains(_id)) {
      await close();
    }
  }

  Future<void> close() async {
    if (_panel == null) {
      return;
    }
    setState(() {
      _panel = null;
      _id = null;
    });
  }

  /// The close of the panel with [key], in the column or in the sheet of a phone. It keeps a panel that replaced it.
  Future<void> Function() _closeOf(GlobalKey<ModernPanelStackState> key) => () async {
    if (key == _panelKey && _panel != null) {
      await close();
    } else if (_sheet case (key: final sheetKey, :final close) when sheetKey == key) {
      _sheet = null;
      await close();
    }
  };

  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.ofRoute) {
      return;
    }
    _leaveRoute();
    _route = ModalRoute.of(context);
    if (_route case final route?) {
      ModernColumns._routes[route] = this;
    }
  }

  void _leaveRoute() {
    if (_route case final route? when ModernColumns._routes[route] == this) {
      ModernColumns._routes[route] = null;
    }
    _route = null;
  }

  @override
  void dispose() {
    _leaveRoute();
    _slide.dispose();
    super.dispose();
  }

  // The key keeps the panel when a resize moves it between the column, the overlay and the sheet of a phone.
  Widget _keptPanel(
    ModernPanelBuilder panel,
    GlobalKey<ModernPanelStackState> key,
    Future<void> Function() close,
  ) => ListenableBuilder(
    listenable: GetIt.I.get<FormatterProvider>(),
    builder: (context, _) => ModernPanelStack(key: key, home: (context) => panel(context, close)),
  );

  Widget _shownPanel() => FadeTransition(
    opacity: _slide,
    child: SlideTransition(
      position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(
        CurvedAnimation(parent: _slide, curve: Curves.easeOutCubic),
      ),
      child: _SideColumn(child: _keptPanel(_panel!, _panelKey, _closeOf(_panelKey))),
    ),
  );

  /// True while another tab is on screen.
  static bool _tabHidden(BuildContext context) {
    final tabs = TabsRouterScope.of(context, watch: true)?.controller;
    return tabs != null && tabs.current.name != context.routeData.name;
  }

  /// Moves the open panel to the sheet of a phone, with the state of its form, once nothing covers the page.
  void _toSheet() {
    final panel = _panel;
    if (!mounted || panel == null || !SailStyleValues.phoneLayout(context)) {
      return;
    }
    if (ModernColumns._covered(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _toSheet());
      return;
    }
    final key = _panelKey;
    unawaited(
      showSailSidePanel(context, (context, close) {
        _sheet = (key: key, close: close);
        return _keptPanel(panel, key, _closeOf(key));
      }),
    );
    unawaited(close());
  }

  @override
  Widget build(BuildContext context) {
    final page = KeyedSubtree(key: _pageKey, child: widget.child);
    if (SailStyleValues.phoneLayout(context)) {
      if (_panel == null) {
        return page;
      }
      if (!_tabHidden(context)) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _toSheet());
      }
      return Stack(
        children: [
          Positioned.fill(child: page),
          Positioned(
            top: 0,
            right: 0,
            bottom: 0,
            width: ModernColumns.sideWidth,
            child: Offstage(child: _keptPanel(_panel!, _panelKey, _closeOf(_panelKey))),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = widget.side;
        final width = ModernColumns.sideOf(constraints.maxWidth);
        final wide = constraints.maxWidth >= ModernColumns.twoColumnWidth;
        _oneColumn = !wide;
        final panel = _panel == null ? null : _shownPanel();
        final column = !wide
            ? null
            : panel ?? (side == null ? null : _SideColumn(child: SingleChildScrollView(child: side)));
        return Stack(
          children: [
            Positioned.fill(
              right: wide && (widget.reserveSide || column != null) ? width + modernGap : 0,
              child: KeyedSubtree(key: const ValueKey('modern_main'), child: page),
            ),
            if (column != null)
              Positioned(
                top: 0,
                right: 0,
                bottom: 0,
                width: width,
                child: Align(alignment: Alignment.topCenter, child: column),
              )
            else if (panel != null) ...[
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('modern_side_barrier'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => held ? null : close(),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                bottom: 0,
                width: min(ModernColumns.sideWidth, constraints.maxWidth),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(modernCardRadius),
                      boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 32, offset: Offset(0, 8))],
                    ),
                    child: panel,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Closes the panel [child] when the active wallet changes.
class _OfWallet extends StatefulWidget {
  final Future<void> Function() close;
  final Widget child;

  const _OfWallet({required this.close, required this.child});

  @override
  State<_OfWallet> createState() => _OfWalletState();
}

class _OfWalletState extends State<_OfWallet> {
  final WalletReaderProvider _wallets = GetIt.I.get<WalletReaderProvider>();
  late final String? _walletId;

  @override
  void initState() {
    super.initState();
    _walletId = _wallets.activeWalletId;
    _wallets.addListener(_onWallets);
  }

  @override
  void dispose() {
    _wallets.removeListener(_onWallets);
    super.dispose();
  }

  void _onWallets() {
    if (_wallets.activeWalletId == _walletId) {
      return;
    }
    _wallets.removeListener(_onWallets);
    if (context.findAncestorStateOfType<ModernColumnsState>() != null) {
      unawaited(widget.close());
      return;
    }
    // A dialog can stand over the sheet, so the sheet leaves by its own route.
    final route = ModalRoute.of(context);
    route?.navigator?.removeRoute(route);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Marks the right column of [ModernColumns].
class _SideColumn extends InheritedWidget {
  const _SideColumn({required super.child});

  @override
  bool updateShouldNotify(_SideColumn oldWidget) => false;
}
