import 'package:bitwindow/models/claim_model.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/widgets/modern_claim.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as bwpb;

/// Drives "fork mode" at the top of the wallet page:
/// - before the fork: a countdown to the fork height,
/// - after the fork, with un-swept pre-fork coins: the big "claim your eCash"
///   hero card,
/// - otherwise nothing.
/// Whether the claim card renders. A split reserves every coin it spends
/// before its first await, so the claims go empty mid-build; the card has to
/// outlive that or it unmounts under the user and drops the result.
bool showClaimCard({
  required bool hasFundsToClaim,
  required bool hasClaims,
  required bool dismissed,
  required bool splitInFlight,
}) {
  if (splitInFlight) {
    return true;
  }
  return hasFundsToClaim && hasClaims && !dismissed;
}

class ForkModeBanner extends StatelessWidget {
  const ForkModeBanner({super.key});

  ForkProvider get _fork => GetIt.I<ForkProvider>();

  @override
  Widget build(BuildContext context) {
    final walletReader = GetIt.I<WalletReaderProvider>();

    // A wallet switch does not always reach the fork provider, and the card
    // spends the wallet it holds, so it follows the picker as well.
    return ListenableBuilder(
      listenable: Listenable.merge([_fork, walletReader]),
      builder: (context, _) {
        // Claim card only — the countdown is handled globally by
        // ForkCountdownTimer, and is hidden by the engine while coins are
        // unclaimed, so the two never overlap.
        final active = walletReader.activeWalletId;
        final show = showClaimCard(
          hasFundsToClaim: _fork.hasFundsToClaim,
          hasClaims: _fork.claimsForWallet(active).isNotEmpty,
          dismissed: _fork.claimCardDismissedFor(active),
          splitInFlight: _fork.splitInFlightFor(active),
        );
        if (!show) {
          return const SizedBox.shrink();
        }
        if (!context.sailTheme.isClassic) {
          return ModernClaimCard(fork: _fork, walletId: active);
        }
        // The key drops the previous wallet's selection with its card.
        return _ClaimEcashCard(key: ValueKey(active ?? ''), fork: _fork, walletId: active);
      },
    );
  }
}

/// Share of the window the claim card body may take before it scrolls. The
/// window goes down to 400 pixels tall, so a fixed height leaves no room for
/// the wallet tabs below.
const double _claimCardBodyHeightShare = 0.4;

const double _claimCardTwoColumnWidth = 800;

class _ClaimEcashCard extends StatefulWidget {
  const _ClaimEcashCard({super.key, required this.fork, required this.walletId});
  final ForkProvider fork;
  final String? walletId;

  @override
  State<_ClaimEcashCard> createState() => _ClaimEcashCardState();
}

class _ClaimEcashCardState extends State<_ClaimEcashCard> {
  static const String _signPlace = 'on the send tab';

  late final ClaimModel _model = ClaimModel(fork: widget.fork, walletId: widget.walletId)..addListener(_onChange);

  void _onChange() => setState(() {});

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final formatter = GetIt.I<FormatterProvider>();
    final claims = _model.claims;
    final receivedAt = _model.receivedAt;
    final multisig = _model.selectedClaims.where((c) => c.isMultisig).firstOrNull?.multisig;
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: _row(
        SailText.primary13(label, color: theme.colors.textSecondary),
        SailText.primary13(value, textAlign: TextAlign.right),
      ),
    );
    final wallets = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final claim in claims) ...[
          Builder(
            key: ValueKey('claim-wallet-${claim.walletId}'),
            builder: (_) {
              final multisigNote = claim.isMultisig ? ' · ${claim.multisig!.m}-of-${claim.multisig!.n} multisig' : '';
              final coinCount = claim.utxos.length == 1 ? '1 coin' : '${claim.utxos.length} coins';
              return DecoratedBox(
                decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailText.primary13(claim.walletName, bold: true),
                      const SizedBox(height: 2),
                      SailText.secondary12('$coinCount$multisigNote'),
                      const SizedBox(height: 10),
                      SailText.secondary12('Coins to Split'),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: _coinRow(
                          lead: const SizedBox.shrink(),
                          amount: SailText.secondary12('Amount'),
                          block: SailText.secondary12('Block'),
                          received: SailText.secondary12('Received', textAlign: TextAlign.right),
                        ),
                      ),
                      for (final u in claim.utxos) ...[
                        Divider(height: 1, color: theme.colors.divider),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: _coinLine(claim, u, receivedAt, formatter),
                        ),
                      ],
                      Divider(height: 1, color: theme.colors.divider),
                      const SizedBox(height: 10),
                      SailText.secondary12('Transaction Outputs'),
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SailText.primary13('To ${claim.walletName}'),
                            SailText.secondary12('A fresh address$multisigNote'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
        ],
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row('Network Fee', '${ForkProvider.sweepFeeRateSatPerVbyte} ${activeTicker.feeRate}, from the output'),
            if (multisig != null) row('Signatures', '${multisig.m} of ${multisig.n} keys'),
            row('Total to Split', formatter.formatSats(_model.selectedSats)),
          ],
        ),
        if (_model.valid || _model.busy) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SailButton(
              label: _model.action,
              loadingLabel: 'Creating Transaction',
              loading: _model.busy,
              onPressed: () => _claim(context),
            ),
          ),
        ],
        if (_model.error case final error?) ...[const SizedBox(height: 12), SailInlineError(error)],
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SailCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
                  child: SizedBox.square(
                    dimension: 28,
                    child: Center(
                      child: SailSVG.fromAsset(
                        SailSVGAsset.iconWallet,
                        width: 14,
                        height: 14,
                        color: theme.colors.text,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: SailText.primary15('You Have eCash to Claim', bold: true)),
                SailIconBoxButton(
                  icon: SailSVGAsset.x,
                  tooltip: 'Close',
                  onPressed: () async => widget.fork.dismissClaimCardFor(widget.walletId),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * _claimCardBodyHeightShare,
                ),
                child: SingleChildScrollView(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth < _claimCardTwoColumnWidth) {
                        return SailColumn(
                          spacing: 24,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [wallets, _whyThisIsNecessary()],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: wallets),
                          const SizedBox(width: 24),
                          Expanded(child: _whyThisIsNecessary()),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _coinLine(
    WalletClaim claim,
    bwpb.UnspentOutput u,
    Map<String, DateTime> receivedAt,
    FormatterProvider formatter,
  ) {
    final selectable = widget.fork.canSelect(claim, u);
    return Opacity(
      opacity: selectable ? 1 : 0.45,
      child: _coinRow(
        lead: SailCheckbox(
          value: _model.selectedOf(claim).contains(u.output),
          enabled: selectable,
          onChanged: (_) => _model.toggle(claim, u),
        ),
        amount: SailText.primary13(formatter.formatSats(u.valueSats.toInt()), monospace: true),
        block: SailText.secondary13(u.height > 0 ? formatWithThousandSpacers(u.height) : '—', monospace: true),
        received: SailText.secondary13(
          receivedAt[u.output] != null ? formatTime(receivedAt[u.output]!) : '—',
          textAlign: TextAlign.right,
          monospace: true,
        ),
      ),
    );
  }

  Widget _coinRow({required Widget lead, required Widget amount, required Widget block, required Widget received}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding10),
      child: Row(
        children: [
          SizedBox(width: SailStyleValues.padding16, child: lead),
          const SailSpacing(SailStyleValues.padding12),
          Expanded(flex: 3, child: amount),
          Expanded(flex: 2, child: block),
          Expanded(flex: 3, child: received),
        ],
      ),
    );
  }

  Widget _row(Widget label, Widget value) => Row(
    children: [
      Expanded(child: label),
      const SailSpacing(SailStyleValues.padding08),
      Flexible(child: value),
    ],
  );

  Widget _whyThisIsNecessary() {
    final paragraphs = claimReasons(multisig: _model.claims.any((c) => c.isMultisig), signPlace: _signPlace);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.secondary12('WHY THIS IS NECESSARY', bold: true),
        const SizedBox(height: 8),
        ...paragraphs.map(
          (p) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SailText.secondary13(p),
          ),
        ),
      ],
    );
  }

  Future<void> _claim(BuildContext context) async {
    final result = await _model.claim();
    if (!context.mounted || result.error != null) {
      return;
    }
    if (opensSendAfterClaim(drafted: result.drafted, firstError: result.error)) {
      WalletPage.openSubtab('Send');
      if (result.draftId case final id?) {
        WalletPage.selectSendDraft(id);
      }
    }
    showSailToast(
      context,
      claimResultText(result, _signPlace),
      duration: result.drafted > 0 ? const Duration(seconds: 5) : const Duration(seconds: 4),
    );
  }
}
