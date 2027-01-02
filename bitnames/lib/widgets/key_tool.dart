import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bitnames/utils/wallet_keys.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

const _intro =
    'Turn random typing into seed words, and the first public key and address of a BitNames wallet with those words. '
    'The same text always gives the same result.';
const _guessWarning =
    "Anyone who can guess the text can take everything that the words protect. Don't use a phrase, a quote or a password.";
const _notSaved =
    "Nothing here is saved, and your wallet isn't changed. Write the words down before you close this tool.";
const _tooEasy = 'This text is too easy to guess. Type at least $keyToolMinChars random characters.';
const _hint = 'Type a long series of random keys';

/// A random character that someone types has about 2 bits of randomness or more, and seed words need at least 128.
const keyToolMinChars = 64;
const _minDifferentChars = 12;

/// True for a text that is short or repeats few characters.
bool looksGuessable(String text) =>
    text.runes.length < keyToolMinChars || text.runes.toSet().length < _minDifferentChars;

/// One value that a text leads to.
typedef KeyToolValue = ({String label, String note, String value, bool secret});

/// The text and what it leads to. Nothing of it is logged or saved.
class KeyToolModel extends ChangeNotifier {
  static const _typingPause = Duration(milliseconds: 200);

  final int slot;
  final TextEditingController input = TextEditingController();
  int wordCount = 24;

  /// Empty while the text is empty, or changed since the last result.
  List<KeyToolValue> values = const [];
  String? error;

  String _text = '';
  Timer? _typing;
  int _run = 0;

  KeyToolModel({required this.slot}) {
    input.addListener(_onInput);
  }

  int get length => input.text.runes.length;
  bool get guessable => input.text.isNotEmpty && looksGuessable(input.text);

  void setWordCount(int count) {
    wordCount = count;
    _restart();
  }

  /// Adds 64 random characters to the end.
  void addRandomness() {
    final random = Random.secure();
    input.text += [for (var i = 0; i < 32; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  // The controller also reports a moved cursor.
  void _onInput() {
    if (input.text != _text) {
      _text = input.text;
      _restart();
    }
  }

  void _restart() {
    final run = ++_run;
    _typing?.cancel();
    values = const [];
    error = null;
    notifyListeners();
    if (_text.isNotEmpty) {
      _typing = Timer(_typingPause, () => unawaited(_derive(run)));
    }
  }

  Future<void> _derive(int run) async {
    final hash = sha256.convert(utf8.encode(_text));
    List<KeyToolValue> found = const [];
    String? failure;
    try {
      // The hash goes out as raw entropy: a text of hex digits would skip the hash.
      final preview = await GetIt.I.get<OrchestratorRPC>().wallet.previewWalletFromEntropy(
        entropy: hash.bytes.sublist(0, wordCount == 24 ? 32 : 16),
        wordCount: wordCount,
      );
      if (run != _run) {
        return;
      }
      final keys = WalletKeys.fromSeed(hexDecode(preview.seedHex), slot: slot);
      found = [
        (label: 'Hash', note: 'SHA-256 of the text. Keep it secret, like the words', value: '$hash', secret: true),
        (label: 'Seed words', note: 'BIP39. Never share them', value: preview.mnemonic, secret: true),
        (label: 'Public key', note: 'Can own a BitName. Safe to share', value: keys.publicKey, secret: false),
        (label: 'Address', note: 'Can receive coins. Safe to share', value: keys.address, secret: false),
      ];
    } catch (e) {
      failure = 'Could not make the seed words: $e';
    }
    if (run == _run) {
      values = found;
      error = failure;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _run++;
    _typing?.cancel();
    input.dispose();
    super.dispose();
  }
}

/// Turns typed text into seed words, and the first public key and address of a wallet with them.
class KeyTool extends StatefulWidget {
  final int slot;

  const KeyTool({super.key, required this.slot});

  @override
  State<KeyTool> createState() => _KeyToolState();
}

class _KeyToolState extends State<KeyTool> {
  late final KeyToolModel _model = KeyToolModel(slot: widget.slot);

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) => context.sailTheme.isClassic ? _classic(context) : _modern(context),
  );

  Widget _classic(BuildContext context) {
    final colors = context.sailTheme.colors;
    Widget text(String text, {Color? color}) => SailText.primary13(text, color: color, overflow: TextOverflow.visible);
    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        text(_intro),
        text(_guessWarning, color: colors.orange),
        text(_notSaved),
        SailTextField(
          key: const ValueKey('key_tool_input'),
          controller: _model.input,
          hintText: _hint,
          autofocus: true,
          monospace: true,
          minLines: 4,
          maxLines: 4,
        ),
        Wrap(
          spacing: SailStyleValues.padding12,
          runSpacing: SailStyleValues.padding08,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SailButton(
              label: 'Add Randomness From This Computer',
              variant: ButtonVariant.secondary,
              onPressed: () async => _model.addRandomness(),
            ),
            SailButton(
              label: 'Clear',
              variant: ButtonVariant.secondary,
              onPressed: () async => _model.input.clear(),
            ),
            for (final count in const [24, 12])
              SailRadioButton<int>(
                label: '$count words',
                value: count,
                groupValue: _model.wordCount,
                onChanged: _model.setWordCount,
              ),
            SailText.secondary13('${_model.length} characters'),
          ],
        ),
        if (_model.guessable) text(_tooEasy, color: colors.error),
        if (_model.error case final error?) text(error, color: colors.error),
        for (final item in _model.values)
          SailColumn(
            spacing: SailStyleValues.padding04,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SailRow(
                spacing: SailStyleValues.padding08,
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  SailText.primary13(item.label, bold: true),
                  SailText.secondary13(item.note),
                  CopyButton(
                    key: ValueKey('copy_${item.label}'),
                    text: item.value,
                    secret: item.secret,
                    padding: const EdgeInsets.all(2),
                  ),
                ],
              ),
              SailSelectableText(
                item.value,
                style: SailStyleValues.thirteen.copyWith(
                  color: colors.text,
                  fontFamily: context.sailTheme.chrome.textFamily(monospace: true),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _modern(BuildContext context) {
    final colors = context.sailTheme.colors;
    return ModernToolPage(
      title: 'Key Tool',
      children: (context) => [
        ModernCard(
          title: 'Random Typing',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              const ModernText(_intro, size: 14, maxLines: 8),
              ModernText(_guessWarning, size: 14, maxLines: 8, color: colors.orange),
              const ModernText(_notSaved, size: 14, maxLines: 8),
              ModernPillTabs(
                labels: const ['24 words', '12 words'],
                selected: _model.wordCount == 24 ? 0 : 1,
                onChanged: (i) => _model.setWordCount(i == 0 ? 24 : 12),
              ),
              ModernField(
                key: const ValueKey('key_tool_input'),
                controller: _model.input,
                hint: _hint,
                lines: 4,
                detail: '${_model.length} characters',
              ),
              Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: ModernButton(
                      'Add Randomness',
                      secondary: true,
                      onPressed: () async => _model.addRandomness(),
                    ),
                  ),
                  Expanded(
                    child: ModernButton('Clear', secondary: true, onPressed: () async => _model.input.clear()),
                  ),
                ],
              ),
              if (_model.guessable) const ModernCardError(_tooEasy),
              if (_model.error case final error?) ModernCardError(error),
            ],
          ),
        ),
        if (_model.values.isNotEmpty)
          ModernCard(
            title: 'Keys',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                for (final item in _model.values)
                  Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            ModernText(item.label),
                            ModernText(item.note, size: 14, maxLines: 2, color: colors.textSecondary),
                            SailSelectableText(
                              item.value,
                              style: TextStyle(fontFamily: SailFonts.mono, fontSize: 13, color: colors.text),
                            ),
                          ],
                        ),
                      ),
                      ModernFieldButton(
                        key: ValueKey('copy_${item.label}'),
                        icon: SailSVGAsset.copy,
                        tooltip: 'Copy',
                        onTap: () => copyValue(context, item.label, item.value, secret: item.secret),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
