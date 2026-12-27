import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/widgets/modern_sidechains.dart';
import 'package:bitwindow/widgets/starters_tab.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

SailSVGAsset _starterIcon(Map<String, dynamic> starter) => switch (starter['chain_layer']) {
  1 => SailSVGAsset.coins,
  2 => slotIcon(starter['sidechain_slot'] as int),
  _ => SailSVGAsset.wallet,
};

/// The seed phrases of the starter wallet, by layer.
class ModernStartersPage extends StatelessWidget {
  const ModernStartersPage({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<StartersPageViewModel>.reactive(
    viewModelBuilder: StartersPageViewModel.new,
    onViewModelReady: (model) => model.init(),
    builder: (context, model, _) => FutureBuilder(
      future: model.loadStarters(),
      builder: (context, snapshot) {
        final starters = model.visibleStarters(snapshot.data ?? []);
        final wallet = model.starterWalletName;
        final layers = {
          'Master': starters.where((s) => s['chain_layer'] == null),
          'Layer 1': starters.where((s) => s['chain_layer'] == 1),
          'Layer 2': starters.where((s) => s['chain_layer'] == 2),
        };
        return ModernToolPage(
          title: 'Starters',
          children: (_) => [
            if (snapshot.error case final error?) ModernCard(child: ModernCardError(errorText(error))),
            for (final MapEntry(key: layer, value: rows) in layers.entries)
              if (rows.isNotEmpty)
                ModernCard(
                  title: layer,
                  trailing: layer == 'Master' && wallet != null
                      ? ModernText(
                          'Wallet: $wallet',
                          size: 14,
                          color: SailTheme.of(context).colors.textSecondary,
                        )
                      : null,
                  child: Column(children: [for (final starter in rows) _StarterRow(starter)]),
                ),
          ],
        );
      },
    ),
  );
}

class _StarterRow extends StatelessWidget {
  final Map<String, dynamic> starter;

  const _StarterRow(this.starter);

  @override
  Widget build(BuildContext context) {
    final name = starter['name'] as String;
    final exists = starter['mnemonic'] != null;
    return ModernRow(
      icon: _starterIcon(starter),
      title: name,
      subtitle: starterMnemonicText(starter, false),
      trailing: exists ? const ModernAmount('Reveal', '', chevron: true) : const SizedBox.shrink(),
      onTap: exists
          ? () => ModernColumns.show(
              context,
              id: 'starter_$name',
              (_, close) => _StarterPanel(starter: starter, close: close),
            )
          : null,
    );
  }
}

/// Follows the wallet, so that a starter that goes away does not stay on screen.
class _StarterPanel extends StatelessWidget {
  final Map<String, dynamic> starter;
  final Future<void> Function() close;

  const _StarterPanel({required this.starter, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<StartersPageViewModel>.reactive(
    viewModelBuilder: StartersPageViewModel.new,
    onViewModelReady: (model) => model.init(),
    builder: (context, model, _) => FutureBuilder(
      initialData: [starter],
      future: model.loadStarters(),
      builder: (context, snapshot) {
        final now = snapshot.data?.firstWhereOrNull((s) => s['name'] == starter['name']);
        final mnemonic = now?['mnemonic'] as String?;
        if (now == null || mnemonic == null) {
          return ModernPanel(
            title: starter['name'] as String,
            close: close,
            children: [
              if (snapshot.error case final error?)
                ModernFormError(errorText(error))
              else
                const ModernEmpty('No starter generated'),
            ],
          );
        }
        return _SeedPanel(
          key: ValueKey(mnemonic.hashCode),
          name: now['name'] as String,
          mnemonic: mnemonic,
          passphrase: starterHasPassphrase(now),
          onCopy: () => model.copyConfirmedMnemonic(context, now['name'] as String, mnemonic),
          close: close,
        );
      },
    ),
  );
}

class _SeedPanel extends StatefulWidget {
  final String name;
  final String mnemonic;
  final bool passphrase;
  final Future<void> Function() onCopy;
  final Future<void> Function() close;

  const _SeedPanel({
    super.key,
    required this.name,
    required this.mnemonic,
    required this.passphrase,
    required this.onCopy,
    required this.close,
  });

  @override
  State<_SeedPanel> createState() => _SeedPanelState();
}

class _SeedPanelState extends State<_SeedPanel> {
  static const _icons = [
    SailSVGAsset.triangleAlert,
    SailSVGAsset.eyeOff,
    SailSVGAsset.eye,
    SailSVGAsset.stop,
    SailSVGAsset.lock,
  ];

  bool _understoodRisk = false;
  bool _verifiedPlace = false;
  bool _revealed = false;

  void _hide() => setState(() {
    _revealed = false;
    _understoodRisk = false;
    _verifiedPlace = false;
  });

  @override
  Widget build(BuildContext context) {
    final confirmed = _understoodRisk && _verifiedPlace;
    return ModernPanel(
      title: _revealed ? widget.name : 'Reveal ${widget.name}',
      close: widget.close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (_revealed)
            ModernButton('Hide', onPressed: () async => _hide())
          else
            ModernButton('Reveal', onPressed: confirmed ? () async => setState(() => _revealed = true) : null),
          ModernButton('Copy', secondary: true, onPressed: confirmed ? widget.onCopy : null),
        ],
      ),
      children: [
        if (_revealed)
          ModernText(widget.mnemonic, size: 20, maxLines: 20)
        else
          for (final (i, warning) in seedWarnings.indexed)
            ModernFactRow(icon: _icons[i], accent: i == 0, title: warning, titleLines: 3),
        if (widget.passphrase)
          const ModernFactRow(icon: SailSVGAsset.key, accent: true, title: seedPassphraseText, titleLines: 5),
        if (!_revealed) ...[
          _ConfirmRow(
            icon: SailSVGAsset.check,
            title: understoodRiskText,
            value: _understoodRisk,
            onChanged: (value) => setState(() => _understoodRisk = value),
          ),
          _ConfirmRow(
            icon: SailSVGAsset.shield,
            title: verifiedPlaceText,
            value: _verifiedPlace,
            onChanged: (value) => setState(() => _verifiedPlace = value),
          ),
        ],
      ],
    );
  }
}

class _ConfirmRow extends StatelessWidget {
  final SailSVGAsset icon;
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ConfirmRow({required this.icon, required this.title, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: value,
    child: SailTappable(
      onTap: () async => onChanged(!value),
      borderRadius: BorderRadius.circular(12),
      child: ModernFactRow(
        icon: icon,
        title: title,
        titleLines: 3,
        trailing: IgnorePointer(
          child: ExcludeFocus(
            child: SailToggle(value: value, onChanged: (_) {}),
          ),
        ),
      ),
    ),
  );
}
