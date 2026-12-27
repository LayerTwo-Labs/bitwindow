part of 'wallet_backup_page.dart';

/// The Modern steps of [WalletBackupPage].
class _ModernBackup extends StatelessWidget {
  final _WalletBackupPageState state;

  const _ModernBackup({required this.state});

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !state._busy && state._subStep == null && state._stage != _Stage.reenter,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !state._busy) {
        state._back();
      }
    },
    child: KeyedSubtree(
      key: ValueKey((state._stage, state._subStep)),
      child: switch (state._subStep) {
        _SubStep.ownEntropy => _ownEntropy(context),
        _SubStep.passphrase => _PassphraseStep(state: state),
        null => switch (state._stage) {
          _Stage.entropy => _words(context),
          _Stage.reenter => _reenter(context),
          _Stage.import => _import(context),
        },
      },
    ),
  );

  /// The page makes the wallet, or gives the seed to its caller.
  String get _finishLabel => state.widget.onCreate == null ? 'Continue' : 'Create Wallet';

  Future<void> _back() async => state._back();

  Widget _words(BuildContext context) {
    final current = state._wordsCurrent;
    final other = state._wordCount == 12 ? 24 : 12;
    return ModernStep(
      title: 'Write Down Your Seed Phrase',
      onBack: _back,
      locked: state._busy,
      error: state._error,
      actions: [
        ModernRoundButton(
          icon: SailSVGAsset.copy,
          tooltip: 'Copy Mnemonic for Backup',
          onCard: true,
          onTap: current && !state._busy ? () => copySecretToClipboard(state._words.join(' ')) : null,
        ),
      ],
      buttons: [
        ModernButton('Re-enter Words', onPressed: current && !state._busy ? () async => state._startReenter() : null),
        ModernButton(
          state.widget.onCreate == null ? 'Continue Without Backup' : 'Create Without Backup',
          secondary: true,
          loading: state._busy,
          onPressed: current ? () => state._skipBackup(context) : null,
        ),
      ],
      children: [
        SailMnemonicGrid(
          words: state._words.isEmpty ? List.filled(state._wordCount, '') : state._words,
          columns: state._gridColumns(context),
        ),
        const SizedBox(height: 8),
        ModernRow(
          icon: SailSVGAsset.refreshCw,
          title: 'Generate Random',
          subtitle: 'New words from this device',
          onTap: state._randomEntropy,
        ),
        ModernRow(
          icon: SailSVGAsset.iconPen,
          title: 'Your Entropy',
          subtitle: 'A sentence, dice rolls or hex',
          onTap: () async => state._showSubStep(_SubStep.ownEntropy),
        ),
        ModernRow(icon: SailSVGAsset.layers, title: 'Use $other Words', onTap: () => state._setWordCount(other)),
      ],
    );
  }

  Widget _ownEntropy(BuildContext context) {
    final colors = context.sailTheme.colors;
    final count = state._entropy.text.characters.length;
    final valid = state._words.isNotEmpty;
    return ModernStep(
      title: 'Your Entropy',
      text: 'Type anything, or move your mouse over the keys. We mix it into the randomness your computer supplies.',
      onBack: _back,
      error: state._error,
      actions: [
        ModernRoundButton(
          icon: SailSVGAsset.shuffle,
          tooltip: 'Shuffle',
          onCard: true,
          onTap: () async => state._keyboard.currentState?.shuffle(),
        ),
      ],
      buttons: [ModernButton('Use These Words', onPressed: state._wordsCurrent ? _back : null)],
      children: [
        ModernField(
          controller: state._entropy,
          hint: 'A sentence, dice rolls, hex, whatever you like',
          lines: 3,
          onChanged: state._onEntropyChanged,
        ),
        const SizedBox(height: 8),
        Row(
          spacing: 16,
          children: [
            _EntropyLegendEntry(label: 'OS Entropy', color: colors.text),
            _EntropyLegendEntry(label: 'Your Entropy', color: state._entropy.ownColor(context)),
            Expanded(
              child: ModernText(
                count == 1 ? '1 character' : '$count characters',
                size: 14,
                align: TextAlign.end,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ModernText(
          "Remove the OS entropy if you don't want it mixed in.",
          size: 14,
          maxLines: 3,
          color: colors.textSecondary,
        ),
        const SizedBox(height: 16),
        SailEntropyKeyboard(
          key: state._keyboard,
          showShuffle: false,
          onType: state._type,
          showKeys: true,
          caption: 'Move your mouse as randomly as you can across this grid. The more the better.',
        ),
        const SizedBox(height: 16),
        Row(
          spacing: 12,
          children: [
            Expanded(child: state._progressBar(context)),
            ModernText(
              state._samples == 1 ? '1 sample' : '${state._samples} samples',
              size: 14,
              color: colors.textSecondary,
            ),
          ],
        ),
        const SizedBox(height: 8),
        ModernText(valid ? 'Valid checksum' : '', size: 14, color: colors.success),
      ],
    );
  }

  Widget _reenter(BuildContext context) {
    final colors = context.sailTheme.colors;
    final wrong = state._firstWrongWord;
    return ModernStep(
      title: 'Re-enter Your Words',
      text: 'Paste the whole phrase into the first box, or type them one by one.',
      onBack: _back,
      locked: state._busy,
      error: state._error,
      buttons: [
        ModernButton(
          _finishLabel,
          loading: state._busy,
          onPressed: state._enteredCount > 0 && state._reenterMatches ? state._finish : null,
        ),
      ],
      children: [
        SailMnemonicGrid(
          controllers: state._reentered,
          onChanged: state._spreadReentered,
          columns: state._gridColumns(context),
        ),
        const SizedBox(height: 12),
        ModernText(
          wrong == null
              ? '${state._enteredCount} of ${state._words.length} entered'
              : 'Word $wrong does not match your backup',
          size: 14,
          color: wrong != null
              ? colors.error
              : state._reenterMatches
              ? colors.success
              : colors.textSecondary,
        ),
      ],
    );
  }

  Widget _import(BuildContext context) {
    final colors = context.sailTheme.colors;
    final complete = state._importedCount == state._imported.length;
    final (status, color) = state._pasteError != null
        ? (state._pasteError!, colors.error)
        : state._importValid
        ? ('Valid checksum', colors.success)
        : (state._importStatus, complete && state._importKind != null ? colors.error : colors.textSecondary);
    return ModernStep(
      title: 'Enter Your Seed Phrase',
      text: 'Paste the whole phrase into the first box, or fill them one by one.',
      onBack: _back,
      locked: state._busy,
      error: state._error,
      buttons: [
        ModernButton(_finishLabel, loading: state._busy, onPressed: state._importValid ? state._finishImport : null),
      ],
      children: [
        ModernSelect<int>(
          options: {for (final count in bip39WordCounts) count: '$count Words'},
          selected: state._wordCount,
          onChanged: state._setWordCount,
        ),
        const SizedBox(height: 8),
        SailMnemonicGrid(controllers: state._imported, onChanged: state._spread, columns: state._gridColumns(context)),
        const SizedBox(height: 12),
        ModernText(status, size: 14, maxLines: 3, color: color),
        const SizedBox(height: 4),
        ModernRow(icon: SailSVGAsset.clipboardPaste, title: 'Paste from Clipboard', onTap: state._pasteFromClipboard),
        ModernRow(
          icon: SailSVGAsset.shield,
          title: 'Add Passphrase',
          subtitle: state._wantPassphrase ? state._passphrase.text : 'Optional added security',
          onTap: () async => state._showSubStep(_SubStep.passphrase),
        ),
      ],
    );
  }
}

/// Asks for the BIP39 passphrase of the phrase that the user pastes.
class _PassphraseStep extends StatefulWidget {
  final _WalletBackupPageState state;

  const _PassphraseStep({required this.state});

  @override
  State<_PassphraseStep> createState() => _PassphraseStepState();
}

class _PassphraseStepState extends State<_PassphraseStep> {
  late final TextEditingController _text = TextEditingController(text: widget.state._passphrase.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ModernStep(
    title: 'Add a Passphrase?',
    text:
        'A passphrase is not a password. Any variation you enter later still loads a valid wallet, '
        'just with different addresses — and there is no way to tell which one was yours. Optional '
        'added security for advanced users.',
    onBack: () async => widget.state._back(),
    buttons: [
      ListenableBuilder(
        listenable: _text,
        builder: (context, _) => ModernButton(
          _text.text.isEmpty ? 'No Passphrase' : 'Yes, Add One',
          onPressed: () async => widget.state._setPassphrase(_text.text),
        ),
      ),
    ],
    children: [ModernField(controller: _text, label: 'Passphrase', hint: 'Passphrase', autofocus: true)],
  );
}
