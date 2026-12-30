import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// A title, and its values by label.
typedef DebugSection = (String title, Map<String, String> details);

/// The type of [binary] in lower case, such as `bitcoind`.
String binaryTypeName(Binary binary) => binary.type.name.replaceFirst('BINARY_TYPE_', '').toLowerCase();

/// A card of the values of [section].
class ModernDebugCard extends StatelessWidget {
  final DebugSection section;

  const ModernDebugCard(this.section, {super.key});

  @override
  Widget build(BuildContext context) => ModernCard(
    title: section.$1,
    child: Column(
      children: [
        for (final MapEntry(:key, :value) in section.$2.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                ModernText(key, color: SailTheme.of(context).colors.textSecondary),
                Expanded(child: ModernText(value, align: TextAlign.end, maxLines: 4)),
              ],
            ),
          ),
      ],
    ),
  );
}

/// A row with a state and its dot at the right. A row with [onTap] also has a chevron.
class ModernStateRow extends StatelessWidget {
  final SailSVGAsset icon;
  final String title;
  final String? subtitle;
  final String state;
  final SailStatusTone tone;
  final Future<void> Function()? onTap;

  const ModernStateRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.state,
    required this.tone,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        SailStatusDot(tone: tone),
        ModernText(state),
      ],
    );
    if (onTap == null) {
      return ModernFactRow(icon: icon, title: title, subtitle: subtitle, trailing: label);
    }
    return ModernRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          label,
          SailSVG.fromAsset(
            SailSVGAsset.chevronRight,
            width: 14,
            height: 14,
            color: SailTheme.of(context).colors.textSecondary,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// A tool page that reads a value, with a refresh button. A failed read keeps the last value.
class ModernReadPage<T> extends StatefulWidget {
  final String title;
  final ModernPillTabs? tabs;
  final Future<T> Function() read;

  /// The time between two reads while the user has Auto-refresh on. Null offers no Auto-refresh.
  final Duration? autoRefresh;

  /// Stands before the reason of a failed read.
  final String failure;
  final List<Widget> Function(BuildContext context, T value) children;

  /// More buttons of the head. `reload` reads the value again.
  final List<Widget> Function(BuildContext context, Future<void> Function() reload)? actions;

  const ModernReadPage({
    super.key,
    required this.title,
    this.tabs,
    required this.read,
    this.autoRefresh,
    required this.failure,
    required this.children,
    this.actions,
  });

  @override
  State<ModernReadPage<T>> createState() => _ModernReadPageState<T>();
}

class _ModernReadPageState<T> extends State<ModernReadPage<T>> {
  T? _value;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    T? value;
    String? error;
    try {
      value = await widget.read();
    } catch (e) {
      final reason = plainError(extractConnectException(e));
      error = '${widget.failure}. $reason${RegExp(r'[.!?]$').hasMatch(reason) ? '' : '.'}';
    }
    if (mounted) {
      setState(() {
        _value = value ?? _value;
        _error = error;
      });
    }
  }

  void _toggleAutoRefresh() => setState(() {
    if (_timer case final timer?) {
      timer.cancel();
      _timer = null;
    } else {
      _timer = Timer.periodic(widget.autoRefresh!, (_) => _read());
    }
  });

  @override
  Widget build(BuildContext context) => ModernToolPage(
    title: widget.title,
    tabs: widget.tabs,
    pills: [if (_timer != null) ModernFilterPill('Auto-Refresh', onClear: _toggleAutoRefresh)],
    menuItems: widget.autoRefresh == null
        ? null
        : (context) => [
            SailMenuItem(
              onSelected: _toggleAutoRefresh,
              child: SailText.primary12('Auto-Refresh', bold: _timer != null),
            ),
          ],
    actions: (context) => [
      ...?widget.actions?.call(context, _read),
      ModernRoundButton(icon: SailSVGAsset.refreshCw, tooltip: 'Refresh', onTap: _read),
    ],
    children: (context) => [
      if (_error case final error?) ModernCard(child: ModernCardError(error)),
      if (_value case final value?)
        ...widget.children(context, value)
      else if (_error == null)
        const ModernCard(child: ModernSkeletonRows(description: 'Loading')),
    ],
  );
}
