import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Switches the top tab on Ctrl+Left/Right (wrapping) and Alt+1..9. A focused text field keeps Ctrl+arrows.
///
/// Each of [groups] is one top tab, in on-screen order: the router indexes it shows, landing on the first.
/// Null groups make each router index a tab. A tab that [enabled] marks false is skipped. [current] names the group
/// on screen when the router index does not tell it. [onSelect] opens a group in place of its first index.
bool handleTabKey(
  KeyEvent event,
  TabsRouter tabs, {
  List<List<int>>? groups,
  List<bool>? enabled,
  int? current,
  ValueChanged<int>? onSelect,
}) {
  final kb = HardwareKeyboard.instance;
  final key = event.logicalKey;
  final all =
      groups ??
      [
        for (var i = 0; i < tabs.pageCount; i++) [i],
      ];
  if (event is KeyUpEvent || kb.isShiftPressed || kb.isMetaPressed || all.isEmpty) {
    return false;
  }
  bool on(int n) => enabled == null || n >= enabled.length || enabled[n];
  final shown = current ?? all.indexWhere((g) => g.contains(tabs.activeIndex));
  final select = onSelect ?? (n) => tabs.setActiveIndex(all[n].first);
  final inTextField = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() != null;
  if (kb.isControlPressed &&
      !kb.isAltPressed &&
      (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.arrowLeft)) {
    if (inTextField) return false;
    final step = key == LogicalKeyboardKey.arrowRight ? 1 : -1;
    var n = shown >= 0 ? shown : (step > 0 ? all.length - 1 : 0);
    for (var i = 0; i < all.length; i++) {
      n = (n + step) % all.length;
      if (on(n)) break;
    }
    if (n != shown && on(n)) {
      select(n);
    }
    return true;
  }
  final n = key.keyId - LogicalKeyboardKey.digit1.keyId;
  // macOS types characters with Option+digit.
  final altDigitTypes = inTextField && defaultTargetPlatform == TargetPlatform.macOS;
  if (event is KeyDownEvent &&
      kb.isAltPressed &&
      !kb.isControlPressed &&
      !altDigitTypes &&
      n >= 0 &&
      n < 9 &&
      n < all.length) {
    // [onSelect] can close a page that covers the shown group.
    if (on(n) && (n != shown || onSelect != null)) {
      select(n);
    }
    return true;
  }
  return false;
}

/// Runs [handleTabKey] for [tabs] while [active] and no dialog covers this route.
class TopTabKeys extends StatefulWidget {
  final TabsRouter tabs;
  final List<List<int>>? groups;
  final List<bool>? enabled;
  final bool active;
  final Widget child;

  const TopTabKeys({
    super.key,
    required this.tabs,
    this.groups,
    this.enabled,
    this.active = true,
    required this.child,
  });

  @override
  State<TopTabKeys> createState() => _TopTabKeysState();
}

class _TopTabKeysState extends State<TopTabKeys> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted || !widget.active || _covered) {
      return false;
    }
    return handleTabKey(event, widget.tabs, groups: widget.groups, enabled: widget.enabled);
  }

  /// True while another route, such as a dialog, is above the page in its own navigator or in one around it.
  bool get _covered {
    for (ModalRoute<dynamic>? route = ModalRoute.of(context); route != null;) {
      if (!route.isCurrent) {
        return true;
      }
      final around = route.navigator?.context;
      route = around == null ? null : ModalRoute.of(around);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
