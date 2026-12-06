import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:get_it/get_it.dart';

/// Why no new transaction may spend a coin.
enum CoinHold {
  none,

  /// The user or a consolidation froze the coin.
  frozen,

  /// A saved transaction waits to spend the coin.
  locked,
}

/// The holds on the coins of the active wallet, read one time.
class CoinHolds {
  final Set<String> frozen;
  final Set<String> locked;

  CoinHolds({required this.frozen, required this.locked});

  factory CoinHolds.current() => CoinHolds(
    frozen: GetIt.I<CoinSelectionProvider>().frozenOutpoints,
    locked: GetIt.I<PsbtDraftProvider>().lockedOutpoints,
  );

  /// The coins no new transaction may spend.
  Set<String> get all => {...frozen, ...locked};

  CoinHold of(String outpoint) {
    if (locked.contains(outpoint)) {
      return CoinHold.locked;
    }
    return frozen.contains(outpoint) ? CoinHold.frozen : CoinHold.none;
  }

  bool isHeld(String outpoint) => of(outpoint) != CoinHold.none;

  /// [outpoints] without the held coins.
  List<String> free(Iterable<String> outpoints) => outpoints.where((o) => !isHeld(o)).toList();
}
