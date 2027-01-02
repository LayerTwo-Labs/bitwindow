import 'dart:async';

import 'package:bitnames/utils/wallet_keys.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

const _intro =
    'Enter the 12 or 24 seed words of a BitNames wallet, such as the words from the Key Tool. '
    'BitNames then uses the names and coins of that wallet.';
const _compare = 'Compare these with the public key and address that you wrote down. If they differ, a word is wrong.';
const _keepWords =
    "Keep the words. The seed words of your BitWindow wallet don't bring this wallet back, "
    'and BitWindow and the other sidechains keep their own keys.';
const _confirmRestore =
    'BitNames stops, and starts again with the wallet of these words. The wallet that it uses now is kept on this '
    'computer. Its names and coins show again when you go back to it.';
const _confirmReset =
    'BitNames stops, and starts again with the wallet that BitWindow made for it. Write down the restored words first: '
    'you need them to restore that wallet again.';
const _restored =
    'BitNames now uses the wallet of these words. Its names and coins show when the node is up to date with the chain.';
const _reset = 'BitNames now uses the wallet that BitWindow made for it.';
const _invalid = "These words are not valid seed words. Check each word, and their order.";
const _electrum = 'These words are an Electrum seed. BitNames needs BIP39 seed words.';
const _hint = 'Type or paste the words, with a space between them';

/// The typed words and the wallet they lead to. Nothing of it is logged.
class RestoreWalletModel extends ChangeNotifier {
  final int slot;
  final TextEditingController input = TextEditingController();

  /// Null while the words are incomplete, unchecked or invalid.
  WalletKeys? keys;

  /// True when BitNames uses restored words now.
  bool restored = false;
  String walletName = '';
  String? error;
  String? done;
  bool busy = false;

  String _phrase = '';
  int _run = 0;
  bool _disposed = false;

  RestoreWalletModel({required this.slot}) {
    input.addListener(_onInput);
    unawaited(load());
  }

  OrchestratorWalletRPC get _wallet => GetIt.I.get<OrchestratorRPC>().wallet;

  int get wordCount => _phrase.isEmpty ? 0 : _phrase.split(' ').length;

  String get current => switch ((restored, walletName)) {
    (true, _) => 'BitNames uses a restored wallet now.',
    (false, '') => 'BitNames has no wallet yet.',
    (false, final name) => 'BitNames uses the wallet that BitWindow made for it from "$name" now.',
  };

  /// Reads which wallet BitNames uses.
  Future<void> load() async {
    try {
      final wallet = await _wallet.getSidechainWallet(slot);
      restored = wallet.restored;
      walletName = wallet.walletName;
    } catch (e) {
      error = 'Could not read which wallet BitNames uses: ${extractConnectException(e)}';
    }
    _changed();
  }

  // The controller also reports a moved cursor.
  void _onInput() {
    final phrase = input.text.toLowerCase().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).join(' ');
    if (phrase == _phrase) {
      return;
    }
    _phrase = phrase;
    final run = ++_run;
    keys = null;
    error = null;
    if (phrase.isNotEmpty) {
      done = null;
    }
    _changed();
    if (const [12, 24].contains(wordCount)) {
      unawaited(_check(run, phrase));
    }
  }

  Future<void> _check(int run, String phrase) async {
    WalletKeys? found;
    String? failure;
    try {
      final kind = await _wallet.validateMnemonic(phrase);
      if (kind == wmpb.MnemonicKind.MNEMONIC_KIND_BIP39) {
        final seed = await _wallet.exploreSeed(mnemonic: phrase, basePath: "m/84'/0'/0'/0", startIndex: 0, count: 1);
        found = run == _run ? WalletKeys.fromSeed(hexDecode(seed.seedHex), slot: slot) : null;
      } else {
        failure = kind == wmpb.MnemonicKind.MNEMONIC_KIND_ELECTRUM ? _electrum : _invalid;
      }
    } catch (e) {
      failure = 'Could not check the words: ${extractConnectException(e)}';
    }
    if (run == _run) {
      keys = found;
      error = failure;
      _changed();
    }
  }

  Future<void> restore() => _change(() => _wallet.restoreSidechainWallet(slot, _phrase), _restored);

  Future<void> reset() => _change(() => _wallet.resetSidechainWallet(slot), _reset);

  Future<void> _change(Future<void> Function() change, String result) async {
    busy = true;
    error = null;
    done = null;
    _changed();
    try {
      await change();
      input.clear();
      done = result;
      await load();
    } catch (e) {
      error = extractConnectException(e);
    }
    busy = false;
    _changed();
  }

  void _changed() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _run++;
    input.dispose();
    super.dispose();
  }
}

/// Makes BitNames use the wallet of seed words that the user enters.
class RestoreWallet extends StatefulWidget {
  final int slot;

  const RestoreWallet({super.key, required this.slot});

  @override
  State<RestoreWallet> createState() => _RestoreWalletState();
}

class _RestoreWalletState extends State<RestoreWallet> {
  late final RestoreWalletModel _model = RestoreWalletModel(slot: widget.slot);

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _confirm(
    BuildContext context, {
    required String title,
    required String text,
    required Future<void> Function() action,
  }) async {
    final confirmed = context.sailTheme.isClassic
        ? await showThemedDialog<bool>(
            context: context,
            builder: (context) => SailAlertCard(
              title: title,
              subtitle: text,
              confirmText: title,
              onConfirm: () async => Navigator.of(context).pop(true),
            ),
          )
        : await confirmInPanel(context, title: title, text: text, action: title);
    if (confirmed == true && mounted) {
      await action();
    }
  }

  Future<void> _restore(BuildContext context) =>
      _confirm(context, title: 'Restore Wallet', text: _confirmRestore, action: _model.restore);

  Future<void> _reset(BuildContext context) =>
      _confirm(context, title: "Use BitWindow's Wallet", text: _confirmReset, action: _model.reset);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) => context.sailTheme.isClassic ? _classic(context) : _modern(context),
  );

  String get _count => '${_model.wordCount} words typed. BitNames needs 12 or 24.';

  Widget _classic(BuildContext context) {
    final colors = context.sailTheme.colors;
    Widget text(String text, {Color? color}) => SailText.primary13(text, color: color, overflow: TextOverflow.visible);
    final keys = _model.keys;
    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        text(_model.current),
        text(_intro),
        SailTextField(
          key: const ValueKey('restore_wallet_input'),
          controller: _model.input,
          hintText: _hint,
          autofocus: true,
          monospace: true,
          minLines: 3,
          maxLines: 3,
        ),
        SailText.secondary13(_count),
        if (_model.error case final error?) text(error, color: colors.error),
        if (_model.done case final done?) text(done, color: colors.success),
        if (keys != null) ...[
          text(_compare),
          for (final (label, value) in [('Public key', keys.publicKey), ('Address', keys.address)])
            SailColumn(
              spacing: SailStyleValues.padding04,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                SailText.primary13(label, bold: true),
                SailSelectableText(
                  value,
                  style: SailStyleValues.thirteen.copyWith(
                    color: colors.text,
                    fontFamily: context.sailTheme.chrome.textFamily(monospace: true),
                  ),
                ),
              ],
            ),
        ],
        text(_keepWords, color: colors.orange),
        Wrap(
          spacing: SailStyleValues.padding12,
          runSpacing: SailStyleValues.padding08,
          children: [
            SailButton(
              key: const ValueKey('restore_wallet'),
              label: 'Restore Wallet',
              onPressed: keys == null || _model.busy ? null : () => _restore(context),
            ),
            if (_model.restored)
              SailButton(
                key: const ValueKey('reset_wallet'),
                label: "Use BitWindow's Wallet",
                variant: ButtonVariant.secondary,
                onPressed: _model.busy ? null : () => _reset(context),
              ),
          ],
        ),
      ],
    );
  }

  Widget _modern(BuildContext context) {
    final colors = context.sailTheme.colors;
    final keys = _model.keys;
    return ModernToolPage(
      title: 'Restore Wallet',
      children: (context) => [
        ModernCard(
          title: 'Wallet in Use',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              ModernText(_model.current, size: 14, maxLines: 4),
              if (_model.done case final done?) ModernText(done, size: 14, maxLines: 4, color: colors.success),
              if (_model.restored)
                ModernButton(
                  "Use BitWindow's Wallet",
                  key: const ValueKey('reset_wallet'),
                  secondary: true,
                  onPressed: _model.busy ? null : () => _reset(context),
                ),
            ],
          ),
        ),
        ModernCard(
          title: 'Seed Words',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const ModernText(_intro, size: 14, maxLines: 8),
              ModernField(
                key: const ValueKey('restore_wallet_input'),
                controller: _model.input,
                hint: _hint,
                lines: 3,
                detail: _count,
              ),
              if (_model.error case final error?) ModernCardError(error),
              if (keys != null) ...[
                const ModernText(_compare, size: 14, maxLines: 4),
                for (final (label, value) in [('Public key', keys.publicKey), ('Address', keys.address)])
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      ModernText(label),
                      SailSelectableText(
                        value,
                        style: TextStyle(fontFamily: SailFonts.mono, fontSize: 13, color: colors.text),
                      ),
                    ],
                  ),
              ],
              ModernText(_keepWords, size: 14, maxLines: 8, color: colors.orange),
              ModernButton(
                'Restore Wallet',
                key: const ValueKey('restore_wallet'),
                onPressed: keys == null || _model.busy ? null : () => _restore(context),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
