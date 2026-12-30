import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// The settings: a row for each section, which opens the section in the right column.
class ModernSettings extends StatefulWidget {
  final List<SailSettingsSection> sections;

  /// The section that shows at the start on a page with two columns.
  final int selected;
  final ValueChanged<int> onSelected;

  /// Each new value opens the [selected] section. Zero opens nothing on a page with one column.
  final int openRequest;

  const ModernSettings({
    super.key,
    required this.sections,
    required this.selected,
    required this.onSelected,
    this.openRequest = 0,
  });

  @override
  State<ModernSettings> createState() => _ModernSettingsState();
}

class _ModernSettingsState extends State<ModernSettings> {
  final _list = GlobalKey();

  @override
  void initState() {
    super.initState();
    _openAfterFrame();
  }

  @override
  void didUpdateWidget(ModernSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openRequest != oldWidget.openRequest) {
      _openAfterFrame();
    }
  }

  void _openAfterFrame() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = _list.currentContext;
    if (context == null || !context.mounted) {
      return;
    }
    final columns = context.findAncestorStateOfType<ModernColumnsState>()!;
    if (widget.openRequest > 0 || !columns.oneColumn) {
      unawaited(_open(context, widget.sections[widget.selected], toggle: false));
    }
  });

  Future<void> _open(BuildContext context, SailSettingsSection section, {bool toggle = true}) => ModernColumns.show(
    context,
    id: section.label,
    toggle: toggle,
    phonePage: true,
    (context, close) => ModernPanelStack(
      home: (context) => ModernPanel(
        title: section.label,
        close: close,
        children: [
          Builder(builder: section.builder),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ModernColumns(
    child: SingleChildScrollView(
      child: ModernCard(
        key: _list,
        child: Builder(
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const ModernText('Settings', size: 28),
              const SizedBox(height: 8),
              for (final (i, section) in widget.sections.indexed)
                ModernRow(
                  key: ValueKey('settings_${section.label}'),
                  icon: section.icon,
                  title: section.label,
                  subtitle: section.summary?.call(context),
                  onTap: () async {
                    widget.onSelected(i);
                    await _open(context, section);
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
