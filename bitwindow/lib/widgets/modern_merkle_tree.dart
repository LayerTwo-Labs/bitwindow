import 'package:bitwindow/dialogs/merkle_tree_dialog.dart';
import 'package:bitwindow/widgets/modern_copy_row.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// The Merkle Tree page: the transaction ids, the root with its levels, and the whole tree.
class ModernMerkleTree extends StatelessWidget {
  final TextEditingController txids;

  /// The hashes of each level, from the transaction ids to the root. Null before a calculation.
  final List<List<String>>? levels;
  final String treeText;
  final String? error;
  final String? expectedRoot;
  final bool showRcb;
  final Future<void> Function() onCalculate;
  final VoidCallback onEdit;
  final ValueChanged<bool> onShowRcb;

  const ModernMerkleTree({
    super.key,
    required this.txids,
    required this.levels,
    required this.treeText,
    required this.error,
    required this.expectedRoot,
    required this.showRcb,
    required this.onCalculate,
    required this.onEdit,
    required this.onShowRcb,
  });

  @override
  Widget build(BuildContext context) => ModernToolPage(
    title: 'Merkle Tree',
    actions: (context) => [
      ModernRoundButton(
        key: const ValueKey('merkle_help'),
        icon: SailSVGAsset.info,
        tooltip: 'Help',
        onTap: () => ModernColumns.show(
          context,
          id: 'help',
          phonePage: true,
          (context, close) => ModernPanel(
            title: 'Help',
            close: close,
            children: [
              for (final (title, text) in merkleTreeHelp) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 20, bottom: 8),
                  child: ModernText(title, size: 18, bold: true, maxLines: 2),
                ),
                ModernMono(text),
              ],
            ],
          ),
        ),
      ),
    ],
    children: (context) => [
      ModernCard(
        title: 'Transaction IDs',
        child: ModernFields(
          children: [
            ModernField(
              key: const ValueKey('merkle_txids'),
              controller: txids,
              lines: 4,
              hint: merkleTreeHint,
              detail: 'Enter transaction IDs (TxIDs) one per line - 64 hex characters each',
              onChanged: (_) => onEdit(),
            ),
            if (error case final error?) ModernCardError(error),
            ModernButton('Calculate Merkle Tree', onPressed: onCalculate),
          ],
        ),
      ),
      _Root(levels: levels, expectedRoot: expectedRoot, showRcb: showRcb, onShowRcb: onShowRcb),
      if (levels != null)
        ModernCard(
          title: 'Tree',
          trailing: ModernFieldButton(
            key: const ValueKey('merkle_copy'),
            icon: SailSVGAsset.copy,
            tooltip: 'Copy',
            onTap: () => copyValue(context, 'Merkle tree', treeText),
          ),
          child: ModernMono(treeLines(treeText)),
        ),
    ],
  );
}

/// [tree] with each hash of an indented line on its own line, at the same indent, so a wrap moves no hash out of line.
String treeLines(String tree) => [
  for (final line in tree.split('\n'))
    if (RegExp(r'^\s+').firstMatch(line)?.group(0) case final indent?)
      line.trim().split(RegExp(r'\s+')).map((hash) => '$indent$hash').join('\n')
    else
      line,
].join('\n');

class _Root extends StatelessWidget {
  final List<List<String>>? levels;
  final String? expectedRoot;
  final bool showRcb;
  final ValueChanged<bool> onShowRcb;

  const _Root({required this.levels, required this.expectedRoot, required this.showRcb, required this.onShowRcb});

  Widget _hash(BuildContext context, String label, String hash) =>
      ModernValueRow(label, shortId(hash, keep: 8), onTap: () => copyValue(context, label, hash));

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final levels = this.levels;
    final root = levels?.last.first;
    final expected = expectedRoot;
    final matches = expected != null && root?.toLowerCase() == expected.toLowerCase();
    return ModernCard(
      title: 'Merkle Root',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (root != null && expected != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ModernText(
                matches ? 'Merkle root matches block header' : 'Merkle root mismatch',
                size: 14,
                color: matches ? colors.success : colors.error,
              ),
            ),
          if (root == null) const ModernValueRow('Calculated', '—') else _hash(context, 'Calculated', root),
          if (expected != null) _hash(context, 'Expected', expected),
          if (levels != null)
            for (var i = levels.length - 2; i >= 0; i--)
              ModernValueRow(
                'Level $i',
                levels[i].length > 2
                    ? '${levels[i].length} hashes'
                    : levels[i].map((hash) => shortId(hash)).join(' + '),
              ),
          ModernSwitchRow(
            key: const ValueKey('merkle_rcb'),
            icon: SailSVGAsset.arrowRightLeft,
            title: 'Display RCB',
            subtitle: 'Reversed and concatenated bytes',
            value: showRcb,
            onChanged: onShowRcb,
          ),
        ],
      ),
    );
  }
}
