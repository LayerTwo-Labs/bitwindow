import 'package:bitwindow/models/claim_model.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/providers/fork_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Tells that a wallet holds eCash to claim. A tap opens the claim in a panel.
class ModernClaimCard extends StatelessWidget {
  final ForkProvider fork;
  final String? walletId;

  const ModernClaimCard({super.key, required this.fork, required this.walletId});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: modernGap),
    child: ModernCard(
      padding: const EdgeInsets.fromLTRB(modernCardPadding, 6, modernCardPadding, 6),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: ModernRow(
              icon: SailSVGAsset.iconCoins,
              accent: true,
              title: 'You Have eCash to Claim',
              titleLines: 2,
              onTap: () => ModernColumns.show(
                context,
                id: 'claim',
                ofWallet: true,
                (context, close) => ClaimPanel(fork: fork, walletId: walletId, close: close),
              ),
            ),
          ),
          ModernRoundButton(
            icon: SailSVGAsset.x,
            tooltip: 'Close',
            iconSize: 16,
            onCard: true,
            onTap: () async => fork.dismissClaimCardFor(walletId),
          ),
        ],
      ),
    ),
  );
}

/// The coins to split between BTC and eCash. It stays open while the split runs.
class ClaimPanel extends StatefulWidget {
  final ForkProvider fork;
  final String? walletId;
  final Future<void> Function() close;

  const ClaimPanel({super.key, required this.fork, required this.walletId, required this.close});

  @override
  State<ClaimPanel> createState() => _ClaimPanelState();
}

class _ClaimPanelState extends State<ClaimPanel> {
  static const String _signPlace = 'in Send, under Saved transactions';

  late final ClaimModel _model = ClaimModel(fork: widget.fork, walletId: widget.walletId);

  /// A split reserves its coins before it sends them, so the panel keeps the last content while it runs.
  List<Widget> _content = const [];

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _claim() async {
    final result = await _model.claim();
    if (!mounted || result.error != null) {
      return;
    }
    showSailToast(
      context,
      claimResultText(result, _signPlace),
      duration: result.drafted > 0 ? const Duration(seconds: 5) : const Duration(seconds: 4),
    );
    await widget.close();
    if (opensSendAfterClaim(drafted: result.drafted, firstError: result.error)) {
      WalletPage.openSendPanel(draftId: result.draftId);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      if (!_model.busy) {
        _content = _coins(context);
      }
      return ModernPanel(
        title: 'You Have eCash to Claim',
        close: widget.close,
        busy: _model.busy,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_model.error case final error?) ModernFormError(error),
            ModernButton(
              _model.action,
              loading: _model.busy,
              loadingLabel: 'Creating Transaction',
              onPressed: _model.valid ? _claim : null,
            ),
          ],
        ),
        children: _content,
      );
    },
  );

  List<Widget> _coins(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final grey = SailTheme.of(context).colors.textSecondary;
    final receivedAt = _model.receivedAt;
    final multisig = _model.selectedClaims.where((c) => c.isMultisig).firstOrNull?.multisig;
    return [
      for (final claim in _model.claims) ...[
        const ModernGroupTitle('Coins to Split'),
        for (final coin in claim.utxos)
          ModernChoiceRow(
            key: ValueKey('claim_${coin.output}'),
            title: formatter.formatSats(coin.valueSats.toInt()),
            subtitle: [
              if (coin.height > 0) 'Block ${formatWithThousandSpacers(coin.height)}',
              if (receivedAt[coin.output] case final time?) formatTime(time),
            ].join(' · '),
            selected: _model.selectedOf(claim).contains(coin.output),
            onTap: widget.fork.canSelect(claim, coin) ? () async => _model.toggle(claim, coin) : null,
          ),
        const SizedBox(height: 8),
        ModernSumRow('To ${claim.walletName}', 'A fresh address'),
        if (claim.multisig case final policy?) ModernSumRow('Wallet', '${policy.m}-of-${policy.n} multisig'),
      ],
      ModernSumRow('Network Fee', '${ForkProvider.sweepFeeRateSatPerVbyte} ${activeTicker.feeRate}, from the output'),
      if (multisig != null) ModernSumRow('Signatures', '${multisig.m} of ${multisig.n} keys'),
      ModernSumRow('Total to Split', formatter.formatSats(_model.selectedSats)),
      const ModernGroupTitle('Why This Is Necessary'),
      for (final reason in claimReasons(
        multisig: _model.claims.any((c) => c.isMultisig),
        signPlace: _signPlace,
      ))
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ModernText(reason, size: 14, maxLines: 12, color: grey),
        ),
    ];
  }
}
