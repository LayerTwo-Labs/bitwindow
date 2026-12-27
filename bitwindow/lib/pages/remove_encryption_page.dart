import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

@RoutePage()
class RemoveEncryptionPage extends StatefulWidget {
  const RemoveEncryptionPage({super.key});

  @override
  State<RemoveEncryptionPage> createState() => _RemoveEncryptionPageState();
}

class _RemoveEncryptionPageState extends State<RemoveEncryptionPage> {
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _isRemoving = false;
  String? _errorMessage;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _removeEncryption() async {
    if (_isRemoving) {
      return;
    }
    if (_passwordController.text.isEmpty) {
      setState(() => _errorMessage = 'Please enter your password');
      return;
    }

    setState(() {
      _isRemoving = true;
      _errorMessage = null;
    });

    try {
      final walletReader = GetIt.I.get<WalletReaderProvider>();
      await walletReader.removeEncryption(_passwordController.text);

      if (!mounted) {
        return;
      }

      await GetIt.I.get<AppRouter>().replace(SuccessRoute(title: 'Encryption Removed'));
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = isWrongPassword(e)
            ? 'Incorrect password'
            : 'Error removing encryption: ${extractConnectException(e)}';
        _isRemoving = false;
      });
      _passwordFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (!theme.isClassic) {
      return ModernStep(
        title: 'Remove Encryption',
        onBack: () async => GetIt.I.get<AppRouter>().maybePop(),
        locked: _isRemoving,
        buttons: [
          ModernButton('Remove Encryption', destructive: true, loading: _isRemoving, onPressed: _removeEncryption),
        ],
        children: [
          ModernPasswordField(
            controller: _passwordController,
            label: 'Current Password',
            hint: 'Enter your current password',
            focusNode: _passwordFocus,
            readOnly: _isRemoving,
            autofocus: true,
            error: _errorMessage,
            onSubmitted: (_) => _removeEncryption(),
          ),
        ],
      );
    }
    final fields = <Widget>[
      if (_errorMessage != null) ...[
        Container(
          padding: const EdgeInsets.all(SailStyleValues.padding12),
          decoration: BoxDecoration(
            color: theme.colors.error.withValues(alpha: 0.1),
            borderRadius: context.sailTheme.chrome.radiusSmall,
            border: Border.all(color: theme.colors.error),
          ),
          child: SailText.secondary13(_errorMessage!),
        ),
        const SizedBox(height: SailStyleValues.padding16),
      ],
      SailTextField(
        controller: _passwordController,
        label: 'Current Password',
        hintText: 'Enter your current password',
        obscureText: _obscurePassword,
        focusNode: _passwordFocus,
        readOnly: _isRemoving,
        autofocus: true,
        maxLines: 1,
        onSubmitted: (_) => _removeEncryption(),
        suffixWidget: GestureDetector(
          onTap: () => setState(() => _obscurePassword = !_obscurePassword),
          child: SailSVG.fromAsset(
            _obscurePassword ? SailSVGAsset.eye : SailSVGAsset.eyeOff,
            width: 22,
            height: 22,
            color: theme.colors.text,
          ),
        ),
      ),
    ];
    final button = SailButton(
      label: 'REMOVE ENCRYPTION',
      variant: ButtonVariant.destructive,
      loading: _isRemoving,
      onPressed: () async => _removeEncryption(),
    );

    if (SailStyleValues.phoneLayout(context)) {
      return SailScaffold(
        backgroundColor: theme.colors.background,
        appBar: SailAppBar.build(context),
        body: SafeArea(
          child: SailPanelPage(
            title: 'Remove Encryption',
            actions: Align(alignment: Alignment.centerLeft, child: button),
            children: fields,
          ),
        ),
      );
    }

    return SailScaffold(
      backgroundColor: theme.colors.background,
      appBar: SailAppBar.build(context),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SailText.primary24('REMOVE ENCRYPTION', bold: true),
                const SizedBox(height: SailStyleValues.padding32),
                ...fields,
                const SizedBox(height: SailStyleValues.padding32),
                button,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
