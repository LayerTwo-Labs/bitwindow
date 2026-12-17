import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;

/// What the bump-fee dialog offers for one preview: which buttons it draws, and
/// the line it prints under them. The buttons and the line come from one place,
/// so the dialog can never point at an action it does not offer.
class BumpFeeChoices {
  /// The wallet can sign a replacement, so the dialog keeps the Replace button.
  /// A fee rate that is too low disables it, and never removes it.
  final bool showReplace;

  /// The backend funds the higher fee from another coin, so Replace works even
  /// with no plan on screen.
  final bool replaceWithoutPlan;

  /// The transaction has no change output, so the fee comes out of a payment
  /// only when the user picks that output.
  final bool showOverride;

  /// A child transaction can lift this one instead.
  final bool showAccelerate;

  /// The wallet can pay its own inputs of the transaction back to itself, or
  /// signs them and the dialog says why it cannot.
  final bool showCancel;

  /// Why the wallet cannot cancel. Empty when a cancel plan exists.
  final String cancelReason;

  /// What went wrong, and what the user does next. Empty when a plan exists.
  final String reason;

  const BumpFeeChoices({
    required this.showReplace,
    required this.replaceWithoutPlan,
    required this.showOverride,
    required this.showAccelerate,
    required this.showCancel,
    required this.cancelReason,
    required this.reason,
  });

  factory BumpFeeChoices.of(wmpb.PreviewBumpFeeResponse preview, {required bool pickOutput}) {
    final ownsAnOutput = preview.outputs.any((o) => o.isMine);
    final hasChange = preview.outputs.any((o) => o.isChange);
    final hasPayableOutput = preview.outputs.any((o) => o.address.isNotEmpty);
    // A second child cannot spend an output a child of this wallet already
    // took. No child can spend a transaction that is in no mempool.
    final ownsUnspentOutput = preview.outputs.any((o) => o.isMine && !o.spent);
    final showAccelerate =
        preview.childReason.isEmpty &&
        !preview.notInMempool &&
        ownsUnspentOutput &&
        (!preview.canReplace || !hasChange);

    return BumpFeeChoices(
      showReplace: preview.canReplace,
      replaceWithoutPlan: preview.canReplace && preview.addsInputs,
      showOverride: preview.canReplace && !hasChange && !pickOutput && hasPayableOutput,
      showAccelerate: showAccelerate,
      showCancel: preview.hasCancel() || (preview.canReplace && preview.cancelReason.isNotEmpty),
      cancelReason: preview.hasCancel() ? '' : reasonSentence(preview.cancelReason),
      reason: _reason(preview, ownsAnOutput: ownsAnOutput, showAccelerate: showAccelerate),
    );
  }

  static String _reason(
    wmpb.PreviewBumpFeeResponse preview, {
    required bool ownsAnOutput,
    required bool showAccelerate,
  }) {
    if (preview.reason.isEmpty) {
      return '';
    }
    final reason = reasonSentence(preview.reason);
    if (preview.hasChild && preview.outputs.any((o) => o.isMine && o.spent)) {
      return '$reason Bump the fee of that transaction instead.';
    }
    if (showAccelerate) {
      return '$reason We suggest CPFP instead.';
    }
    if (!preview.canReplace && preview.notInMempool) {
      return '$reason The node dropped it from its mempool, so CPFP cannot speed it up either. Send it again first.';
    }
    if (!preview.canReplace && ownsAnOutput && preview.childReason.isNotEmpty) {
      return '$reason CPFP cannot speed it up either, because ${preview.childReason}.';
    }
    if (!preview.canReplace && !ownsAnOutput) {
      return '$reason This wallet owns no output of it, so CPFP cannot speed it up either.';
    }
    return reason;
  }
}

/// [reason] from the backend as a sentence: a capital first letter and a period at the end.
String reasonSentence(String reason) {
  final text = reason.trim();
  if (text.isEmpty) {
    return '';
  }
  final capital = '${text[0].toUpperCase()}${text.substring(1)}';
  return capital.endsWith('.') ? capital : '$capital.';
}
