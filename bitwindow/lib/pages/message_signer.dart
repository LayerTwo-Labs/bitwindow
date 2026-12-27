import 'package:bitwindow/widgets/modern_message_signer.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// The content of the message signer window.
class MessageSigner extends StatelessWidget {
  const MessageSigner({super.key});

  @override
  Widget build(BuildContext context) {
    if (!context.sailTheme.isClassic) {
      return const MessageSignerPage();
    }
    return const Padding(
      padding: EdgeInsets.all(SailStyleValues.padding12),
      child: InlineTabBar(
        tabs: [
          TabItem(label: 'Sign Message', child: SignMessageTab()),
          TabItem(label: 'Verify Message', child: VerifyMessageTab()),
        ],
        initialIndex: 0,
      ),
    );
  }
}

String _errorText(Object e) => e is WalletException ? e.message : e.toString();

/// A tab card that hugs its fields and scrolls when the window is short.
Widget _tabCard({required String title, required String subtitle, required List<Widget> children}) {
  return Align(
    alignment: Alignment.topCenter,
    child: SingleChildScrollView(
      child: SailCard(
        title: title,
        subtitle: subtitle,
        child: SailColumn(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: SailStyleValues.padding12,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    ),
  );
}

Widget _fullWidth(Widget child) => SizedBox(width: double.infinity, child: child);

/// Signs a message with the key of an address of the active wallet.
class SignMessageModel extends BaseViewModel {
  final TextEditingController address = TextEditingController();
  final TextEditingController message = TextEditingController();
  final TextEditingController signature = TextEditingController();
  final WalletAPI _wallet = GetIt.I.get<BitwindowRPC>().wallet;
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();
  (String, String)? _signed;
  String? failure;

  SignMessageModel() {
    address.addListener(_dropSignature);
    message.addListener(_dropSignature);
  }

  @override
  void dispose() {
    address.dispose();
    message.dispose();
    signature.dispose();
    super.dispose();
  }

  // A signature covers one address and one message only.
  void _dropSignature() {
    final signed = _signed;
    if (signed != null && signed != (address.text, message.text)) {
      _signed = null;
      signature.clear();
      notifyListeners();
    }
  }

  Future<void> sign() async {
    setBusy(true);
    try {
      failure = null;
      final walletId = _walletReader.activeWalletId;
      if (walletId == null) {
        throw WalletException('No active wallet');
      }

      final message = this.message.text;
      final address = this.address.text;
      final signed = await _wallet.signMessage(walletId, message, nodeAddressOfNode(address));
      if (disposed || message != this.message.text || address != this.address.text) {
        return;
      }
      _signed = (address, message);
      signature.text = signed.signature;
    } catch (e) {
      if (disposed) {
        return;
      }
      failure = _errorText(e);
      _signed = null;
      signature.clear();
    } finally {
      setBusy(false);
    }
  }
}

/// Checks that a signature of a message comes from the key of an address.
class VerifyMessageModel extends BaseViewModel {
  final TextEditingController address = TextEditingController();
  final TextEditingController message = TextEditingController();
  final TextEditingController signature = TextEditingController();
  final WalletAPI _wallet = GetIt.I.get<BitwindowRPC>().wallet;
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();
  bool? isValid;
  (String, String, String)? _checked;
  String? failure;

  VerifyMessageModel() {
    for (final controller in [address, message, signature]) {
      controller.addListener(_dropResult);
    }
  }

  @override
  void dispose() {
    address.dispose();
    message.dispose();
    signature.dispose();
    super.dispose();
  }

  // A result covers the text it checked only.
  void _dropResult() {
    final checked = _checked;
    if (checked != null && checked != (address.text, message.text, signature.text)) {
      _checked = null;
      isValid = null;
      notifyListeners();
    }
  }

  Future<void> verify() async {
    setBusy(true);
    try {
      failure = null;
      final walletId = _walletReader.activeWalletId;
      if (walletId == null) {
        throw WalletException('No active wallet');
      }

      final message = this.message.text;
      final signature = this.signature.text;
      final address = this.address.text;
      final valid = await _wallet.verifyMessage(walletId, message, signature, nodeAddressOfNode(address));
      if (disposed ||
          message != this.message.text ||
          signature != this.signature.text ||
          address != this.address.text) {
        return;
      }
      _checked = (address, message, signature);
      isValid = valid;
    } catch (e) {
      failure = _errorText(e);
      _checked = null;
      isValid = null;
    } finally {
      setBusy(false);
    }
  }
}

class SignMessageTab extends StatelessWidget {
  const SignMessageTab({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<SignMessageModel>.reactive(
    viewModelBuilder: SignMessageModel.new,
    builder: (context, model, _) => _tabCard(
      title: 'Sign Message',
      subtitle: 'You can sign messages/agreements with your addresses to prove you can receive Drivechain coins sent to them. Be careful not to sign anything vague or random, as phishing attacks may try to trick you into signing your identity over to them. Only sign fully-detailed statements you agree to.',
      children: [
        SailTextField(
          controller: model.address,
          label: 'Enter a Drivechain address (e.g. n2wxQmfexkjwEPgdD6iJA7T7RtzkrnHxhFc)',
          hintText: '',
        ),
        SailTextField(
          controller: model.message,
          maxLines: 5,
          hintText: 'Message',
        ),
        SailTextField(
          controller: model.signature,
          readOnly: true,
          hintText: 'Signature',
        ),
        _fullWidth(SailButton(onPressed: model.sign, label: 'Sign Message')),
        if (model.failure != null) SailInlineError(model.failure!),
      ],
    ),
  );
}

class VerifyMessageTab extends StatelessWidget {
  const VerifyMessageTab({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<VerifyMessageModel>.reactive(
    viewModelBuilder: VerifyMessageModel.new,
    builder: (context, model, _) => _tabCard(
      title: 'Verify Message',
      subtitle: "Enter the receiver's address, message (ensure you copy line breaks, spaces, tabs, etc. exactly) and signature below to verify the message. Be careful not to read more into the signature than what is in the signed message itself, to avoid being tricked by a man-in-the-middle attack. Note that this only proves the signing party receives with the address, it cannot prove sendership of any transaction!",
      children: [
        SailTextField(
          controller: model.address,
          label: 'Enter a Drivechain address (e.g. n2wxQmfexkjwEPgdD6iJA7T7RtzkrnHxhFc)',
          hintText: '',
        ),
        SailTextField(
          controller: model.message,
          label: 'Message',
          maxLines: 5,
          hintText: '',
        ),
        SailTextField(
          controller: model.signature,
          label: 'Signature',
          hintText: '',
        ),
        _fullWidth(SailButton(label: 'Verify Message', onPressed: model.verify)),
        if (model.failure != null)
          SailInlineError(model.failure!)
        else if (model.isValid case final valid?)
          SailStatusPill(
            label: valid ? 'Message verified' : 'Invalid signature',
            tone: valid ? SailStatusTone.success : SailStatusTone.error,
          ),
      ],
    ),
  );
}
