import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';

/// The word counts of a BIP39 phrase.
const bip39WordCounts = [12, 15, 18, 21, 24];

/// A numbered BIP39 phrase. Classic words read down each column. Modern words read along each row.
class SailMnemonicGrid extends StatefulWidget {
  final List<String> words;
  final int columns;

  /// Per-word bit strings, shown under each word. Must match [words] in length.
  final List<String>? bits;

  /// One controller per word turns the grid into inputs. Its length sets the
  /// cell count, and [words] is ignored.
  final List<TextEditingController>? controllers;
  final void Function(int index, String value)? onChanged;

  /// Called when the last word is submitted.
  final VoidCallback? onCompleted;

  const SailMnemonicGrid({
    super.key,
    this.words = const [],
    this.columns = 3,
    this.bits,
    this.controllers,
    this.onChanged,
    this.onCompleted,
  });

  @override
  State<SailMnemonicGrid> createState() => _SailMnemonicGridState();
}

class _SailMnemonicGridState extends State<SailMnemonicGrid> {
  List<FocusNode> _nodes = [];

  int get _count => widget.controllers?.length ?? widget.words.length;

  @override
  void initState() {
    super.initState();
    _syncNodes();
  }

  @override
  void didUpdateWidget(SailMnemonicGrid old) {
    super.didUpdateWidget(old);
    if (_nodes.length != _count) {
      _syncNodes();
    }
  }

  void _syncNodes() {
    for (final n in _nodes) {
      n.dispose();
    }
    _nodes = widget.controllers == null ? [] : List.generate(_count, (_) => FocusNode());
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _advance(int index) {
    if (index + 1 < _nodes.length) {
      _nodes[index + 1].requestFocus();
      return;
    }
    _nodes[index].unfocus();
    widget.onCompleted?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) {
      return const SizedBox.shrink();
    }
    final columns = widget.columns;
    final rows = (_count + columns - 1) ~/ columns;
    final showBits = widget.bits != null && widget.bits!.length == widget.words.length;

    final classic = SailTheme.of(context).isClassic;

    // Classic words read down the columns, so tree order is not word order.
    // The number of each cell makes tab follow 1, 2, 3.
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int r = 0; r < rows; r++)
            Padding(
              padding: EdgeInsets.only(bottom: r == rows - 1 ? 0 : 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int c = 0; c < columns; c++) ...[
                    if (c > 0) SizedBox(width: classic ? 16 : 8),
                    Expanded(
                      child: classic
                          ? _cell(context, c * rows + r, showBits)
                          : _modernCell(context, r * columns + c, showBits),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _modernCell(BuildContext context, int index, bool showBits) {
    if (index >= _count) {
      return const SizedBox.shrink();
    }
    final theme = SailTheme.of(context);
    final controllers = widget.controllers;
    return Container(
      constraints: BoxConstraints(minHeight: showBits ? 60 : 44),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(color: theme.colors.background, borderRadius: BorderRadius.circular(14)),
      child: Row(
        spacing: 8,
        children: [
          ModernText('${index + 1}', color: theme.colors.textSecondary),
          Expanded(
            child: controllers == null
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: ModernText(widget.words[index]),
                      ),
                      if (showBits) SailText.secondary12(widget.bits![index], monospace: true),
                    ],
                  )
                : FocusTraversalOrder(
                    order: NumericFocusOrder(index.toDouble()),
                    child: TextField(
                      controller: controllers[index],
                      focusNode: _nodes[index],
                      autocorrect: false,
                      enableSuggestions: false,
                      cursorColor: theme.colors.text,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.25,
                        color: theme.colors.text,
                        fontFamily: theme.chrome.textFamily(),
                      ),
                      decoration: const InputDecoration(isCollapsed: true, border: InputBorder.none),
                      onChanged: (v) => widget.onChanged?.call(index, v),
                      onSubmitted: (_) => _advance(index),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, int index, bool showBits) {
    if (index >= _count) {
      return const SizedBox.shrink();
    }
    final theme = SailTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // The hidden last number sets the width, so every font fits each number on one line.
        Stack(
          alignment: Alignment.centerRight,
          children: [
            Visibility(
              visible: false,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: SailText.secondary13('$_count.'),
            ),
            SailText.secondary13('${index + 1}.', textAlign: TextAlign.right),
          ],
        ),
        const SizedBox(width: 8),
        if (widget.controllers != null)
          Expanded(
            child: FocusTraversalOrder(
              order: NumericFocusOrder(index.toDouble()),
              child: SailTextField(
                controller: widget.controllers![index],
                focusNode: _nodes[index],
                hintText: '',
                size: TextFieldSize.small,
                onChanged: (v) => widget.onChanged?.call(index, v),
                onSubmitted: (_) => _advance(index),
              ),
            ),
          )
        else
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colors.background,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: theme.colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SailText.primary13(widget.words[index]),
                  if (showBits) SailText.secondary12(widget.bits![index], monospace: true),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
