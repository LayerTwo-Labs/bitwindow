import 'package:bitwindow/pages/message_signer.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens the panel that signs and verifies messages.
Future<void> showMessageSigner(BuildContext context) => ModernColumns.show(
  context,
  id: 'message_signer',
  phonePage: true,
  (context, close) => MessageSignerPanel(close: close),
);

/// Signs a message, or verifies a signature.
class MessageSignerPanel extends StatelessWidget {
  final Future<void> Function() close;

  const MessageSignerPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => _MessageForms(
    builder: (context, form) => ModernPanel(
      key: const ValueKey('message_signer_panel'),
      title: form.title,
      close: close,
      footer: form.footer,
      children: [form.tabs, const SizedBox(height: 12), form.fields],
    ),
  );
}

/// The page of the message signer window.
class MessageSignerPage extends StatelessWidget {
  static const double _formWidth = 520;

  const MessageSignerPage({super.key});

  @override
  Widget build(BuildContext context) => _MessageForms(
    builder: (context, form) => ColoredBox(
      color: SailTheme.of(context).colors.background,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(modernPageMargin),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _formWidth),
            child: ModernCard(
              title: form.title,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [form.tabs, form.fields, form.footer],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

typedef _MessageForm = ({String title, Widget tabs, Widget fields, Widget footer});

/// Holds both forms, so that each one keeps its text while the other one shows.
class _MessageForms extends StatefulWidget {
  final Widget Function(BuildContext context, _MessageForm form) builder;

  const _MessageForms({required this.builder});

  @override
  State<_MessageForms> createState() => _MessageFormsState();
}

class _MessageFormsState extends State<_MessageForms> {
  final SignMessageModel _sign = SignMessageModel();
  final VerifyMessageModel _verify = VerifyMessageModel();
  int _tab = 0;

  @override
  void dispose() {
    _sign.dispose();
    _verify.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_sign, _verify]),
    builder: (context, _) => widget.builder(context, _tab == 0 ? _signForm(context) : _verifyForm()),
  );

  Widget get _tabs => ModernPillTabs(
    labels: const ['Sign', 'Verify'],
    selected: _tab,
    onChanged: (tab) => setState(() => _tab = tab),
  );

  _MessageForm _signForm(BuildContext context) => (
    title: 'Sign Message',
    tabs: _tabs,
    fields: ModernFields(
      key: const ValueKey('message_sign'),
      children: [
        ModernField(key: const ValueKey('sign_address'), controller: _sign.address, label: 'Address'),
        ModernField(key: const ValueKey('sign_message'), controller: _sign.message, label: 'Message', lines: 4),
        const ModernNote('Do not sign a message that is vague or random.'),
        ModernField(
          key: const ValueKey('sign_signature'),
          controller: _sign.signature,
          label: 'Signature',
          readOnly: true,
          trailing: ModernFieldButton(
            icon: SailSVGAsset.copy,
            tooltip: 'Copy',
            onTap: _sign.signature.text.isEmpty ? null : () => copyValue(context, 'Signature', _sign.signature.text),
          ),
        ),
      ],
    ),
    footer: _footer(_sign.failure, 'Sign Message', _sign.isBusy, _sign.sign),
  );

  _MessageForm _verifyForm() => (
    title: 'Verify Message',
    tabs: _tabs,
    fields: ModernFields(
      key: const ValueKey('message_verify'),
      children: [
        ModernField(key: const ValueKey('verify_address'), controller: _verify.address, label: 'Address'),
        ModernField(key: const ValueKey('verify_message'), controller: _verify.message, label: 'Message', lines: 4),
        ModernField(key: const ValueKey('verify_signature'), controller: _verify.signature, label: 'Signature'),
        if (_verify.isValid case final valid?)
          ModernFactRow(
            icon: valid ? SailSVGAsset.check : SailSVGAsset.x,
            title: valid ? 'Message verified' : 'Invalid signature',
          ),
      ],
    ),
    footer: _footer(_verify.failure, 'Verify Message', _verify.isBusy, _verify.verify),
  );

  Widget _footer(String? failure, String label, bool busy, Future<void> Function() run) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (failure != null) ModernFormError(failure),
      ModernButton(label, loading: busy, onPressed: busy ? null : run),
    ],
  );
}
