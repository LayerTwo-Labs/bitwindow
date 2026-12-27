import 'package:bitwindow/providers/fork_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart' as bwpb;

/// True when a claim run ends at Send. A split ends as a draft that the
/// cosigners sign there. A failed run stays put.
bool opensSendAfterClaim({required int drafted, required Object? firstError}) => firstError == null && drafted > 0;

/// What a claim run made.
typedef ClaimResult = ({int broadcast, int drafted, String? draftId, Object? error});

/// The coins of one wallet to split between BTC and eCash, and the split itself.
class ClaimModel extends ChangeNotifier {
  final ForkProvider fork;
  final String? walletId;
  final Map<String, Set<String>> _selected = {};
  final Map<String, Set<String>> _seen = {};
  bool _disposed = false;
  bool busy = false;
  String? error;

  ClaimModel({required this.fork, required this.walletId}) {
    fork.addListener(sync);
    sync();
  }

  /// The claims this card acts on: the open wallet's, and no other.
  List<WalletClaim> get claims => fork.claimsForWallet(walletId);

  Set<String> selectedOf(WalletClaim claim) => _selected[claim.walletId] ?? {};

  List<WalletClaim> get selectedClaims => claims.where((c) => selectedOf(c).isNotEmpty).toList();

  /// Keep the selection valid against the current claims: drop wallets and
  /// coins that left, drop coins that turned non-splittable, and check each
  /// coin the first time it appears while it is selectable. A user uncheck
  /// stays unchecked — a seen coin is never re-added.
  void sync() {
    final walletIds = claims.map((c) => c.walletId).toSet();
    _selected.removeWhere((id, _) => !walletIds.contains(id));
    _seen.removeWhere((id, _) => !walletIds.contains(id));
    for (final claim in claims) {
      final seen = _seen.putIfAbsent(claim.walletId, () => {});
      final selected = _selected.putIfAbsent(claim.walletId, () => {});
      final selectable = <String>{};
      for (final u in claim.utxos) {
        if (fork.canSelect(claim, u)) {
          selectable.add(u.output);
          if (seen.add(u.output)) {
            selected.add(u.output);
          }
        } else {
          seen.add(u.output);
        }
      }
      selected.retainAll(selectable);
    }
    notifyListeners();
  }

  void toggle(WalletClaim claim, bwpb.UnspentOutput coin) {
    final selected = selectedOf(claim);
    if (!selected.remove(coin.output)) {
      selected.add(coin.output);
    }
    notifyListeners();
  }

  int get selectedSats => claims.fold(0, (sum, claim) => sum + _selectedSatsOf(claim));

  int _selectedSatsOf(WalletClaim claim) =>
      claim.utxos.where((u) => selectedOf(claim).contains(u.output)).fold(0, (sum, u) => sum + u.valueSats.toInt());

  /// True when at least one wallet has a selection and every non-empty
  /// selection can pay its sweep fee.
  bool get valid =>
      selectedClaims.isNotEmpty &&
      selectedClaims.every((c) => _selectedSatsOf(c) >= ForkProvider.minClaimSats(selectedOf(c).length));

  /// A multisig split ends in a PSBT its cosigners still have to sign, so the
  /// button never promises a finished split.
  String get action {
    if (ForkProvider.splitNeedsSignatures(selectedClaims)) {
      return 'Create Split Transaction';
    }
    final amount = GetIt.I<FormatterProvider>().formatSats(selectedSats);
    return claims.length > 1 ? 'Split $amount from All Wallets' : 'Split $amount';
  }

  /// Received timestamps only exist for the active wallet's UTXO list; other
  /// wallets fall back to the block column.
  Map<String, DateTime> get receivedAt => {
    for (final u in GetIt.I<TransactionProvider>().utxos)
      if (u.hasReceivedAt()) u.output: u.receivedAt.toDateTime().toLocal(),
  };

  Future<ClaimResult> claim() async {
    // Snapshot the plan first — claim() refetches and replaces the claims,
    // so one wallet's failure must not misreport the wallets already swept.
    final planned = [
      for (final c in selectedClaims)
        (walletId: c.walletId, multisig: c.isMultisig, outpoints: Set<String>.of(selectedOf(c))),
    ];

    var broadcast = 0;
    var drafted = 0;
    String? draftId;
    Object? firstError;
    busy = true;
    error = null;
    notifyListeners();
    try {
      for (final p in planned) {
        try {
          if (p.multisig) {
            draftId = await fork.createSplitDraft(p.walletId, outpoints: p.outpoints);
            drafted++;
          } else {
            await fork.claim(p.walletId, outpoints: p.outpoints);
            broadcast++;
          }
        } catch (e) {
          firstError ??= e;
        }
      }
      if (drafted > 0) {
        // The send tab lists the drafts it last loaded, so a fresh split only
        // appears after this refetch.
        await GetIt.I<PsbtDraftProvider>().fetch();
      }
    } finally {
      busy = false;
      if (firstError != null) {
        error =
            'Claimed ${broadcast + drafted} of ${planned.length} wallet${planned.length == 1 ? '' : 's'}. First error: $firstError';
      }
      if (!_disposed) {
        notifyListeners();
      }
    }
    return (broadcast: broadcast, drafted: drafted, draftId: draftId, error: firstError);
  }

  @override
  void dispose() {
    _disposed = true;
    fork.removeListener(sync);
    super.dispose();
  }
}

/// Tells what [result] made. [signPlace] is where the user signs a saved transaction.
String claimResultText(ClaimResult result, String signPlace) => switch (result) {
  (drafted: 0, :final broadcast, draftId: _, error: _) => 'Claimed eCash in ${_transactions(broadcast)}.',
  (broadcast: 0, drafted: _, draftId: _, error: _) => 'Split transaction created. Sign it $signPlace.',
  (:final broadcast, :final drafted, draftId: _, error: _) =>
    'Claimed eCash in ${_transactions(broadcast)}. '
        '$drafted split ${drafted == 1 ? 'transaction waits' : 'transactions wait'} for signatures $signPlace.',
};

String _transactions(int count) => '$count transaction${count == 1 ? '' : 's'}';

/// Why the user splits the coins.
List<String> claimReasons({required bool multisig, required String signPlace}) => [
  'You have coins on both BTC and ECX. We recommend splitting your coins to not lose any ECX or BTC you currently own.',
  'By default, a transaction valid on bitcoin is also valid on eCash. Therefore, by spending your bitcoin, you will make that same transaction on eCash. If you do not control the receiving eCash wallet, you will lose your eCash.',
  'Claiming sweeps the selected coins to a fresh address in the same wallet.',
  if (multisig)
    'A multisig wallet holds some of these coins. BitWindow builds a PSBT instead of a finished transaction, and nothing is broadcast until the cosigners sign it $signPlace.',
];
