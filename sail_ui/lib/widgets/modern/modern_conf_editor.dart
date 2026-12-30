import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// The control of a [ModernConfOption]. A fixed option only shows its value.
enum ModernConfInput { toggle, select, number, text, path, fixed }

/// One setting of a config file, with its value now.
class ModernConfOption {
  /// The key in the config file.
  final String name;
  final String category;
  final String label;

  /// Empty for a setting that has no help.
  final String help;

  /// A setting that most users look for. It shows above the categories.
  final bool useful;
  final ModernConfInput input;
  final String hint;
  final String? unit;

  /// The choices of a [ModernConfInput.select].
  final List<String> options;
  final String? value;

  /// The values that a toggle writes.
  final String yes;
  final String no;

  /// Null removes the setting from the file.
  final ValueChanged<String?>? onChanged;

  /// Opens a picker for a [ModernConfInput.path]. Null when the user selects nothing.
  final Future<String?> Function(String current, void Function(String error) onError)? onBrowse;

  const ModernConfOption({
    required this.name,
    required this.category,
    required this.label,
    this.help = '',
    required this.useful,
    required this.input,
    this.hint = '',
    this.unit,
    this.options = const [],
    required this.value,
    this.yes = '1',
    this.no = '0',
    this.onChanged,
    this.onBrowse,
  });

  bool matches(String query) => [name, label, help].any((text) => text.toLowerCase().contains(query));
}

/// The editor of a config file: a control for each setting, and the file as text beside them.
class ModernConfEditor extends StatefulWidget {
  final String title;
  final String editorHint;

  /// Null while there is no config.
  final List<ModernConfOption>? options;
  final bool loading;
  final String? error;
  final Future<void> Function() onRetry;

  /// The saved file. Null while there is none.
  final String? original;
  final String working;
  final bool changed;
  final ValueChanged<String> onEdit;

  /// What each preset does, by its name.
  final Map<String, VoidCallback> presets;
  final String? preset;
  final VoidCallback onReset;

  /// Loads the default config. Null for an editor that has presets.
  final VoidCallback? onResetToDefault;
  final Future<void> Function() onSave;

  /// Saves, then restarts the program. Null for a program that has no restart here.
  final Future<void> Function()? onApply;
  final bool canApply;

  /// How the program uses the file.
  final String? note;
  final ({String text, String action, Future<void> Function() onTap})? warning;

  /// The command line that the saved file gives.
  final String? cliPreview;

  const ModernConfEditor({
    super.key,
    required this.title,
    required this.editorHint,
    required this.options,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.original,
    required this.working,
    required this.changed,
    required this.onEdit,
    this.presets = const {},
    this.preset,
    required this.onReset,
    this.onResetToDefault,
    required this.onSave,
    this.onApply,
    this.canApply = false,
    this.note,
    this.warning,
    this.cliPreview,
  });

  @override
  State<ModernConfEditor> createState() => _ModernConfEditorState();
}

class _ModernConfEditorState extends State<ModernConfEditor> {
  final TextEditingController _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// The useful settings, then the others by category.
  Map<String, List<ModernConfOption>> get _sections {
    final query = _query.text.trim().toLowerCase();
    final options = [...?widget.options?.where((option) => option.matches(query))];
    final others = options.where((option) => !option.useful).toList()..sort((a, b) => a.name.compareTo(b.name));
    final categories = {for (final option in others) option.category}.toList()..sort();
    return {
      if (options.any((option) => option.useful)) 'Common Settings': options.where((option) => option.useful).toList(),
      for (final category in categories) category: others.where((option) => option.category == category).toList(),
    };
  }

  @override
  Widget build(BuildContext context) => ModernPushedPage(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final wide = !SailStyleValues.phoneLayout(context) && constraints.maxWidth >= ModernColumns.twoColumnWidth;
        final sections = _sections;
        final file = _ConfFile(widget);
        final options = widget.options;
        return ModernToolPage(
          title: widget.title,
          search: ModernSearch(_query, 'Search config options'),
          actions: (context) => [
            if (widget.onResetToDefault case final reset?)
              Builder(
                builder: (context) => ModernRoundButton(
                  key: const ValueKey('conf_menu'),
                  icon: SailSVGAsset.ellipsis,
                  tooltip: 'More actions',
                  onTap: () => openRowMenu(context, [
                    SailMenuItem(onSelected: () async => reset(), child: SailText.primary12('Reset to Default')),
                  ]),
                ),
              ),
          ],
          side: wide
              ? ModernPanel(title: 'Your Changes', close: null, footer: _Buttons(widget), children: [file])
              : null,
          children: (context) => [
            if (widget.note case final note?)
              ModernCard(
                child: ModernText(note, size: 14, maxLines: 10, color: SailTheme.of(context).colors.textSecondary),
              ),
            if (widget.warning case final warning?)
              ModernCard(
                child: ModernFields(
                  children: [
                    ModernText(warning.text, maxLines: 4),
                    ModernButton(warning.action, secondary: true, onPressed: warning.onTap),
                  ],
                ),
              ),
            if (!wide)
              ModernCard(
                title: 'Your Changes',
                child: ModernFields(children: [file, _Buttons(widget)]),
              ),
            if (options == null)
              ModernCard(
                child: widget.loading
                    ? const ModernSkeletonRows(description: 'Loading the config')
                    : const ModernEmpty('No config loaded'),
              )
            else if (sections.isEmpty)
              const ModernCard(child: ModernEmpty('No options match your search')),
            for (final MapEntry(key: title, value: section) in sections.entries)
              ModernListSliver(
                title: title,
                emptyText: '',
                itemCount: section.length,
                itemBuilder: (context, i) => _Option(key: ValueKey('conf_${section[i].name}'), option: section[i]),
              ),
            if (widget.cliPreview case final preview?)
              ModernCard(
                title: 'CLI Preview',
                child: SailSelectableText(
                  preview,
                  style: TextStyle(
                    fontFamily: SailFonts.mono,
                    fontSize: 12,
                    height: 1.5,
                    color: SailTheme.of(context).colors.text,
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

/// The preset, and the file as text or as its difference to the saved file.
class _ConfFile extends StatefulWidget {
  final ModernConfEditor editor;

  const _ConfFile(this.editor);

  @override
  State<_ConfFile> createState() => _ConfFileState();
}

class _ConfFileState extends State<_ConfFile> {
  late final TextEditingController _text = TextEditingController(text: widget.editor.working);
  bool _diff = false;

  @override
  void didUpdateWidget(_ConfFile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_text.text != widget.editor.working) {
      _text.text = widget.editor.working;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final colors = SailTheme.of(context).colors;
    return ModernFields(
      children: [
        if (editor.presets.isNotEmpty)
          ModernSelect<String>(
            key: const ValueKey('conf_preset'),
            label: 'Preset',
            hint: 'Load a preset...',
            options: {for (final name in editor.presets.keys) name: name},
            selected: editor.preset,
            onChanged: (name) => editor.presets[name]!(),
          ),
        Row(
          children: [
            Expanded(
              child: ModernPillTabs(
                labels: const ['File', 'Diff'],
                selected: _diff ? 1 : 0,
                onChanged: (i) => setState(() => _diff = i == 1),
              ),
            ),
            if (editor.original != null)
              ModernText(
                editor.changed ? 'Modified' : 'Saved',
                size: 14,
                color: editor.changed ? colors.text : colors.textSecondary,
              ),
          ],
        ),
        if (_diff)
          _Diff(original: editor.original, working: editor.working)
        else
          ModernField(
            key: const ValueKey('conf_text'),
            controller: _text,
            hint: editor.editorHint,
            lines: 16,
            mono: true,
            enabled: editor.original != null,
            onChanged: editor.onEdit,
          ),
        if (editor.error case final error?) ...[
          ModernCardError(error),
          ModernButton('Retry', secondary: true, onPressed: editor.onRetry),
        ],
      ],
    );
  }
}

class _Diff extends StatelessWidget {
  final String? original;
  final String working;

  const _Diff({required this.original, required this.working});

  @override
  Widget build(BuildContext context) {
    final original = this.original;
    if (original == null) {
      return const ModernEmpty('No config file loaded');
    }
    final colors = SailTheme.of(context).colors;
    final lines = computeDiff(original.split('\n'), working.split('\n'));
    return Column(
      key: const ValueKey('conf_diff'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in lines)
          Container(
            color: switch (line.type) {
              DiffLineType.added => colors.success.withValues(alpha: 0.15),
              DiffLineType.removed => colors.error.withValues(alpha: 0.15),
              DiffLineType.unchanged => null,
            },
            child: Text(
              line.content,
              style: TextStyle(
                fontFamily: SailFonts.mono,
                fontSize: 12,
                height: 1.5,
                color: line.type == DiffLineType.unchanged ? colors.textSecondary : colors.text,
              ),
            ),
          ),
      ],
    );
  }
}

class _Buttons extends StatelessWidget {
  final ModernConfEditor editor;

  const _Buttons(this.editor);

  @override
  Widget build(BuildContext context) {
    final apply = editor.onApply;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (apply != null) ModernButton('Apply', loading: editor.loading, onPressed: editor.canApply ? apply : null),
        ModernFieldPair(
          children: [
            ModernButton('Reset', secondary: true, onPressed: editor.changed ? () async => editor.onReset() : null),
            ModernButton(
              'Save',
              secondary: apply != null,
              loading: editor.loading,
              onPressed: editor.changed ? editor.onSave : null,
            ),
          ],
        ),
      ],
    );
  }
}

/// One setting: its name, its key, a help button and its control.
class _Option extends StatelessWidget {
  final ModernConfOption option;

  const _Option({super.key, required this.option});

  Future<void> _showHelp(BuildContext context) => ModernColumns.show(
    context,
    id: 'help:${option.name}',
    (context, close) => ModernPanel(
      title: option.label,
      close: close,
      children: [
        ModernText(option.help, maxLines: 40),
        const SizedBox(height: 8),
        ModernValueRow('Key', option.name),
        ModernValueRow('Category', option.category),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final toggle = option.input == ModernConfInput.toggle;
    final on = option.value == '1' || option.value == 'true';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ModernText(option.label, maxLines: 2),
                    ModernText(option.name, size: 14, color: SailTheme.of(context).colors.textSecondary),
                  ],
                ),
              ),
              if (option.help.isNotEmpty)
                ModernFieldButton(
                  key: ValueKey('conf_help_${option.name}'),
                  icon: SailSVGAsset.info,
                  tooltip: 'Help',
                  onTap: () => _showHelp(context),
                ),
              if (option.input == ModernConfInput.fixed) ModernText(option.value ?? '—'),
              if (toggle)
                Semantics(
                  label: option.label,
                  child: SailToggle(
                    value: on,
                    onChanged: (value) => option.onChanged?.call(value ? option.yes : option.no),
                  ),
                ),
            ],
          ),
          if (option.input == ModernConfInput.select)
            ModernSelect<String>(
              options: {for (final value in option.options) value: value},
              selected: option.options.contains(option.value) ? option.value : null,
              hint: option.hint,
              onChanged: (value) => option.onChanged?.call(value),
            )
          else if (!toggle && option.input != ModernConfInput.fixed)
            _OptionField(option: option),
        ],
      ),
    );
  }
}

class _OptionField extends StatefulWidget {
  final ModernConfOption option;

  const _OptionField({required this.option});

  @override
  State<_OptionField> createState() => _OptionFieldState();
}

class _OptionFieldState extends State<_OptionField> {
  late final TextEditingController _controller = TextEditingController(text: widget.option.value);
  bool _browsing = false;
  String? _error;

  @override
  void didUpdateWidget(_OptionField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The config trims a value, so the space that the user types at the end stays.
    final value = widget.option.value ?? '';
    if (value.trim() != _controller.text.trim()) {
      _controller.text = value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    setState(() {
      _browsing = true;
      _error = null;
    });
    final path = await widget.option.onBrowse!(_controller.text, (error) {
      if (mounted) {
        setState(() => _error = error);
      }
    });
    if (!mounted) {
      return;
    }
    setState(() => _browsing = false);
    if (path != null) {
      _controller.text = path;
      widget.option.onChanged?.call(path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final option = widget.option;
    return ModernField(
      controller: _controller,
      hint: option.hint,
      error: _error,
      keyboardType: option.input == ModernConfInput.number
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : null,
      trailing: option.onBrowse != null
          ? ModernLink('Browse', onTap: _browsing ? null : _browse)
          : option.unit == null
          ? null
          : ModernText(option.unit!, color: SailTheme.of(context).colors.textSecondary),
      onChanged: (value) => option.onChanged?.call(value.trim().isEmpty ? null : value),
    );
  }
}
