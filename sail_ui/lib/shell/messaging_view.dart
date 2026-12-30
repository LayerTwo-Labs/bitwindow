import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Encrypts and decrypts messages for a name on the chain or a raw pubkey.
class MessagingView extends StatefulWidget {
  /// The kind of name, e.g. `BitName`.
  final String noun;
  final String? Function(String input) resolveEncryptionKey;
  final Future<String> Function({required String msg, required String encryptionPubkey}) encrypt;
  final Future<String> Function({required String ciphertext, required String encryptionPubkey}) decrypt;

  const MessagingView({
    super.key,
    required this.noun,
    required this.resolveEncryptionKey,
    required this.encrypt,
    required this.decrypt,
  });

  @override
  State<MessagingView> createState() => _MessagingViewState();
}

class _MessagingViewState extends State<MessagingView> {
  final TextEditingController encryptPubkeyController = TextEditingController();
  final TextEditingController encryptMessageController = TextEditingController();
  String? encryptResult;
  bool encryptLoading = false;
  String? encryptError;

  final TextEditingController decryptPubkeyController = TextEditingController();
  final TextEditingController decryptMessageController = TextEditingController();
  String? decryptResult;
  bool decryptLoading = false;
  String? decryptError;

  bool get _hasEncryptMatch => _resolveEncryptionKey(encryptPubkeyController.text) != null;

  bool get _hasDecryptMatch => _resolveEncryptionKey(decryptPubkeyController.text) != null;

  String? _resolveEncryptionKey(String input) => widget.resolveEncryptionKey(input);

  @override
  void initState() {
    super.initState();
    encryptPubkeyController.addListener(_onChange);
    decryptPubkeyController.addListener(_onChange);
  }

  @override
  Widget build(BuildContext context) => context.sailTheme.isClassic ? _classic(context) : _modern();

  Widget _modern() => QtPage(
    child: ModernToolPage(
      title: 'Messaging',
      children: (context) => [
        _ModernMessageCard(
          title: 'Encrypt',
          noun: widget.noun,
          receiver: encryptPubkeyController,
          known: _hasEncryptMatch,
          message: encryptMessageController,
          messageLabel: 'Message',
          messageHint: 'Enter a message to encrypt',
          loading: encryptLoading,
          error: encryptError,
          result: encryptResult,
          resultLabel: 'Ciphertext Message (Hex)',
          onRun: handleEncrypt,
        ),
        _ModernMessageCard(
          title: 'Decrypt',
          noun: widget.noun,
          receiver: decryptPubkeyController,
          known: _hasDecryptMatch,
          message: decryptMessageController,
          messageLabel: 'Ciphertext Message (Hex)',
          messageHint: 'Paste a message',
          secondary: true,
          loading: decryptLoading,
          error: decryptError,
          result: decryptResult,
          resultLabel: 'Message',
          onRun: handleDecrypt,
        ),
      ],
    ),
  );

  Widget _classic(BuildContext context) {
    final encryptCard = SailCard(
      title: 'Encrypt',
      subtitle: 'Encrypt a message for a ${widget.noun} or pubkey',
      error: encryptError,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailTextField(
            label: "Receiver's ${widget.noun} or Encryption Pubkey (Bech32m)",
            hintText: 'Enter a ${widget.noun} or a pubkey',
            controller: encryptPubkeyController,
            suffixWidget: _hasEncryptMatch ? SailSVG.icon(SailSVGAsset.iconSuccess, height: 20) : null,
          ),
          const SizedBox(height: SailStyleValues.padding12),
          SailTextField(
            label: 'Plaintext Message:',
            hintText: 'Enter a message to encrypt',
            controller: encryptMessageController,
            minLines: 1,
            maxLines: 6,
          ),
          const SizedBox(height: SailStyleValues.padding12),
          SailButton(label: 'Encrypt', onPressed: handleEncrypt, loading: encryptLoading),
          if (encryptResult != null) ...[
            const SizedBox(height: SailStyleValues.padding12),
            _ResultBox(text: encryptResult!),
          ],
        ],
      ),
    );
    final decryptCard = SailCard(
      title: 'Decrypt',
      subtitle: 'Decrypt a message using your pubkey',
      error: decryptError,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailTextField(
            label: "Receiver's ${widget.noun} or Encryption Pubkey (Bech32m)",
            hintText: 'Enter a ${widget.noun} or a pubkey',
            controller: decryptPubkeyController,
            suffixWidget: _hasDecryptMatch ? SailSVG.icon(SailSVGAsset.iconSuccess, height: 20) : null,
          ),
          const SizedBox(height: SailStyleValues.padding12),
          SailTextField(
            label: 'Ciphertext Message (Hex):',
            hintText: 'Enter a ciphertext message',
            controller: decryptMessageController,
            minLines: 1,
            maxLines: 6,
          ),
          const SizedBox(height: SailStyleValues.padding12),
          SailButton(label: 'Decrypt', onPressed: handleDecrypt, loading: decryptLoading),
          if (decryptResult != null) ...[
            const SizedBox(height: SailStyleValues.padding12),
            _ResultBox(text: decryptResult!),
          ],
        ],
      ),
    );

    if (SailStyleValues.phoneLayout(context)) {
      return QtPage(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              encryptCard,
              const SizedBox(height: SailStyleValues.padding12),
              decryptCard,
            ],
          ),
        ),
      );
    }
    return QtPage(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: encryptCard),
          const SizedBox(width: SailStyleValues.padding12),
          Expanded(child: decryptCard),
        ],
      ),
    );
  }

  Future<void> handleEncrypt() async {
    setState(() {
      encryptLoading = true;
      encryptError = null;
      encryptResult = null;
    });

    try {
      final resolvedKey = _resolveEncryptionKey(encryptPubkeyController.text) ?? encryptPubkeyController.text.trim();
      if (resolvedKey.isEmpty) {
        setState(() => encryptError = 'Must enter a valid pubkey');
        return;
      }

      final ciphertext = await widget.encrypt(msg: encryptMessageController.text.trim(), encryptionPubkey: resolvedKey);
      setState(() => encryptResult = ciphertext);
    } catch (e) {
      setState(() => encryptError = e.toString());
    } finally {
      setState(() => encryptLoading = false);
    }
  }

  Future<void> handleDecrypt() async {
    setState(() {
      decryptLoading = true;
      decryptError = null;
      decryptResult = null;
    });

    try {
      final resolvedKey = _resolveEncryptionKey(decryptPubkeyController.text) ?? decryptPubkeyController.text.trim();
      if (resolvedKey.isEmpty) {
        setState(() => decryptError = 'Must enter a valid pubkey');
        return;
      }

      final plaintext = await widget.decrypt(
        ciphertext: decryptMessageController.text.trim(),
        encryptionPubkey: resolvedKey,
      );
      setState(() => decryptResult = plaintext);
    } catch (e) {
      setState(() => decryptError = e.toString());
    } finally {
      setState(() => decryptLoading = false);
    }
  }

  void _onChange() {
    setState(() {});
  }

  @override
  void dispose() {
    encryptPubkeyController.removeListener(_onChange);
    decryptPubkeyController.removeListener(_onChange);
    encryptPubkeyController.dispose();
    decryptPubkeyController.dispose();
    encryptMessageController.dispose();
    decryptMessageController.dispose();
    super.dispose();
  }
}

/// The result of an encrypt or a decrypt, in a grey box.
class _ResultBox extends StatelessWidget {
  final String text;

  const _ResultBox({required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(SailStyleValues.padding12),
      decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
      child: SailText.primary12(text, monospace: true, overflow: TextOverflow.visible),
    );
  }
}

/// The form that encrypts or decrypts one message, with its result.
class _ModernMessageCard extends StatelessWidget {
  final String title;
  final String noun;
  final TextEditingController receiver;

  /// The chain has a key for the text of [receiver].
  final bool known;
  final TextEditingController message;
  final String messageLabel;
  final String messageHint;
  final bool secondary;
  final bool loading;
  final String? error;
  final String? result;
  final String resultLabel;
  final Future<void> Function() onRun;

  const _ModernMessageCard({
    required this.title,
    required this.noun,
    required this.receiver,
    required this.known,
    required this.message,
    required this.messageLabel,
    required this.messageHint,
    this.secondary = false,
    required this.loading,
    required this.error,
    required this.result,
    required this.resultLabel,
    required this.onRun,
  });

  @override
  Widget build(BuildContext context) => ModernCard(
    title: title,
    child: ModernFields(
      children: [
        ModernField(
          controller: receiver,
          label: '$noun or Pubkey',
          hint: '$noun or pubkey (Bech32m)',
          trailing: SizedBox.square(
            key: ValueKey('${known ? 'known' : 'unknown'}_$title'),
            dimension: 20,
            child: known ? SailSVG.fromAsset(SailSVGAsset.check, color: context.sailTheme.colors.success) : null,
          ),
        ),
        ModernField(controller: message, label: messageLabel, hint: messageHint, lines: 3),
        if (error case final error?) ModernFormError(error),
        ModernButton(title, secondary: secondary, loading: loading, onPressed: onRun),
        if (result case final result?)
          ModernLabelled(
            label: resultLabel,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Expanded(child: ModernText(result, maxLines: 100)),
                ModernFieldButton(
                  icon: SailSVGAsset.copy,
                  tooltip: 'Copy',
                  onTap: () => copyValue(context, resultLabel, result),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
