import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// The white card of a console, which fills its space.
class ModernConsoleCard extends StatelessWidget {
  final Widget child;

  const ModernConsoleCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(modernCardPadding),
    decoration: BoxDecoration(
      color: SailTheme.of(context).colors.backgroundSecondary,
      borderRadius: BorderRadius.circular(modernCardRadius),
    ),
    child: child,
  );
}

/// The results of a console over its input. The commands show before the first result, and while the user types.
class ModernConsole extends StatelessWidget {
  static const double _suggestionsHeight = 176;

  final List<ConsoleEntry> entries;
  final ScrollController scroll;

  /// Every command, with the service that runs it.
  final List<ConsoleCommand> commands;

  /// The commands that match the input.
  final List<ConsoleCommand> suggestions;
  final ValueChanged<ConsoleCommand> onCommand;

  /// More than one service can run a command.
  final bool showServices;

  /// The service that the input goes to.
  final String service;
  final TextEditingController input;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKeyEvent;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  const ModernConsole({
    super.key,
    required this.entries,
    required this.scroll,
    required this.commands,
    required this.suggestions,
    required this.onCommand,
    required this.showServices,
    required this.service,
    required this.input,
    required this.focusNode,
    required this.onKeyEvent,
    required this.onChanged,
    required this.onSubmitted,
  });

  Widget _commandRow(ConsoleCommand command, {bool first = false}) =>
      _CommandRow(command: command, showService: showServices, tab: first, onTap: () async => onCommand(command));

  @override
  Widget build(BuildContext context) {
    final typed = input.text.isNotEmpty;
    final grey = SailTheme.of(context).colors.textSecondary;
    final phone = SailStyleValues.phoneLayout(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: entries.isNotEmpty
              ? ListView.builder(
                  controller: scroll,
                  itemCount: entries.length,
                  itemBuilder: (context, i) => _Entry(
                    entry: entries[i],
                    waits: entries[i].isGroupStart && !entries.hasResponse(entries[i].requestId),
                  ),
                )
              : typed
              ? const SizedBox.shrink()
              : _CommandList(children: commands.length, itemBuilder: (context, i) => _commandRow(commands[i])),
        ),
        if (suggestions.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _suggestionsHeight),
            child: _CommandList(
              suggestions: true,
              children: suggestions.length,
              itemBuilder: (context, i) => _commandRow(suggestions[i], first: i == 0 && !phone),
            ),
          ),
        const SizedBox(height: 12),
        Focus(
          onKeyEvent: onKeyEvent,
          child: ModernField(
            key: const ValueKey('console_input'),
            controller: input,
            focusNode: focusNode,
            hint: service,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (typed) ModernText(service, size: 14, color: grey),
                ModernFieldButton(
                  icon: SailSVGAsset.paperPlane,
                  tooltip: 'Run',
                  onTap: () async => onSubmitted(input.text),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CommandList extends StatelessWidget {
  final int children;
  final IndexedWidgetBuilder itemBuilder;

  /// True for the suggestions under the output, which take only the height of their rows.
  final bool suggestions;

  const _CommandList({required this.children, required this.itemBuilder, this.suggestions = false});

  @override
  Widget build(BuildContext context) => CustomScrollView(
    shrinkWrap: suggestions,
    slivers: [
      SliverToBoxAdapter(
        child: suggestions ? const ModernGroupTitle('Commands') : const ModernCardHead('Commands'),
      ),
      SliverList.builder(itemCount: children, itemBuilder: itemBuilder),
    ],
  );
}

class _CommandRow extends StatelessWidget {
  final ConsoleCommand command;
  final bool showService;

  /// The Tab key completes this command.
  final bool tab;
  final Future<void> Function() onTap;

  const _CommandRow({required this.command, required this.showService, required this.tab, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final grey = SailTheme.of(context).colors.textSecondary;
    return SelectionContainer.disabled(
      child: SailTappable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            spacing: 12,
            children: [
              Expanded(child: ModernText(command.name, maxLines: 2)),
              if (showService) ModernText(command.service.name, size: 14, color: grey),
              if (tab)
                ModernText('tab', size: 14, color: grey)
              else
                SailSVG.fromAsset(SailSVGAsset.chevronRight, width: 14, height: 14, color: grey),
            ],
          ),
        ),
      ),
    );
  }
}

/// A command in grey, or its result.
class _Entry extends StatelessWidget {
  final ConsoleEntry entry;

  /// The command has no result yet.
  final bool waits;

  const _Entry({required this.entry, required this.waits});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final colors = theme.colors;
    if (entry.isGroupStart) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Expanded(child: ModernText(entry.content, maxLines: 20, color: colors.textSecondary)),
            if (waits)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: SizedBox.square(
                  dimension: 12,
                  child: CircularProgressIndicator(strokeWidth: 1, color: colors.textSecondary),
                ),
              ),
            ModernText(consoleTime.format(entry.timestamp), size: 14, color: colors.textSecondary),
          ],
        ),
      );
    }
    // Columns and indents of a long result need letters of one width.
    final table = entry.content.contains('\n');
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 12),
      child: SelectableText(
        entry.content,
        style: TextStyle(
          fontSize: table ? 14 : 16,
          height: 1.35,
          color: entry.type == EntryType.error ? colors.error : colors.text,
          fontFamily: theme.chrome.textFamily(monospace: table),
        ),
      ),
    );
  }
}
