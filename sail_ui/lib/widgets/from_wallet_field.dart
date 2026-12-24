import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/walletmanager/v1/walletmanager.pb.dart' as wmpb;
import 'package:sidechain_core/rpcs/stream_supervisor.dart';

// Padding plus chevron that SailDropdownButton draws around its selection.
const double _dropdownChrome = 45;

/// Confirmed balances, in sats, of the wallets that [follow] names. Each
/// wallet has its own balance stream, so a balance changes with the wallet.
class FundingWalletBalances extends ChangeNotifier {
  final Map<String, int> _sats = {};
  final Map<String, StreamSupervisor<wmpb.WatchBalanceResponse>> _watches = {};
  final Map<String, StreamSubscription<bool>> _health = {};
  bool _disposed = false;

  /// The balance of [walletId], or null while its stream has no good frame.
  int? satsFor(String walletId) => _sats[walletId];

  /// Streams the balance of each wallet in [walletIds], and stops the others.
  void follow(Iterable<String> walletIds) {
    if (_disposed || !GetIt.I.isRegistered<OrchestratorRPC>()) {
      return;
    }
    final wanted = walletIds.toSet();
    var dropped = false;
    for (final walletId in _watches.keys.toList()) {
      if (!wanted.contains(walletId)) {
        _stop(walletId);
        dropped = _sats.remove(walletId) != null || dropped;
      }
    }
    for (final walletId in wanted.difference(_watches.keys.toSet())) {
      _start(walletId);
    }
    if (dropped) {
      notifyListeners();
    }
  }

  void _start(String walletId) {
    final orchestrator = GetIt.I<OrchestratorRPC>();
    final watch = StreamSupervisor<wmpb.WatchBalanceResponse>(
      subscribe: () => orchestrator.wallet.watchBalance(walletId: walletId),
      onEvent: (frame) => _apply(walletId, frame),
      onTransportDeath: orchestrator.recreateConnection,
      logger: GetIt.I<Logger>(),
      tag: 'FundingWalletBalances($walletId)',
    );
    _watches[walletId] = watch;
    // A stream that stopped can miss a change, so its last balance is not shown.
    _health[walletId] = watch.healthStream.listen((healthy) {
      if (!healthy && _sats.remove(walletId) != null) {
        notifyListeners();
      }
    });
    watch.start();
  }

  void _stop(String walletId) {
    unawaited(_health.remove(walletId)?.cancel());
    unawaited(_watches.remove(walletId)?.dispose());
  }

  void _apply(String walletId, wmpb.WatchBalanceResponse frame) {
    if (_disposed || frame.heartbeat) {
      return;
    }
    final sats = frame.error.isEmpty && frame.hasBalance() ? frame.balance.confirmedSats.round() : null;
    if (_sats[walletId] == sats) {
      return;
    }
    if (sats == null) {
      _sats.remove(walletId);
    } else {
      _sats[walletId] = sats;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final walletId in _watches.keys.toList()) {
      _stop(walletId);
    }
    super.dispose();
  }
}

/// Picks the wallet that funds a transaction. It never changes the active one.
class WalletPicker extends StatefulWidget {
  final String? selectedWalletId;
  final ValueChanged<String> onChanged;

  /// The balances the picker loads and shows. The picker makes its own when null.
  final FundingWalletBalances? balances;

  const WalletPicker({
    super.key,
    required this.selectedWalletId,
    required this.onChanged,
    this.balances,
  });

  @override
  State<WalletPicker> createState() => _WalletPickerState();
}

class _WalletPickerState extends State<WalletPicker> {
  final WalletReaderProvider _walletReader = GetIt.I<WalletReaderProvider>();
  late final FundingWalletBalances _balances = widget.balances ?? FundingWalletBalances();

  @override
  void initState() {
    super.initState();
    _walletReader.addListener(_followWallets);
    _followWallets();
  }

  @override
  void dispose() {
    _walletReader.removeListener(_followWallets);
    if (widget.balances == null) {
      _balances.dispose();
    }
    super.dispose();
  }

  void _followWallets() => _balances.follow(_wallets.map((w) => w.id));

  List<WalletData> get _wallets => _walletReader.fundingWallets();

  @override
  Widget build(BuildContext context) {
    final walletReader = _walletReader;

    return ListenableBuilder(
      listenable: Listenable.merge([walletReader, _balances]),
      builder: (context, _) {
        final wallets = _wallets;
        if (wallets.isEmpty) {
          return const SizedBox.shrink();
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            // The trigger sizes to its content, so cap the wallet row to the
            // slot minus the chrome drawn around it.
            final rowWidth = constraints.hasBoundedWidth
                ? max(0.0, constraints.maxWidth - _dropdownChrome)
                : double.infinity;

            return SizedBox(
              width: double.infinity,
              child: SailDropdownButton<String>(
                value: widget.selectedWalletId,
                hint: 'Select a wallet',
                items: wallets
                    .map(
                      (wallet) => SailDropdownItem<String>(
                        value: wallet.id,
                        label: wallet.name,
                        // The closed button names the wallet alone. A balance
                        // there wraps over three lines and crowds the field.
                        triggerChild: SailRow(
                          spacing: SailStyleValues.padding08,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            WalletBlobAvatar(gradient: wallet.gradient, size: 20),
                            Flexible(child: SailText.primary13(wallet.name)),
                          ],
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: rowWidth),
                          child: SailRow(
                            spacing: SailStyleValues.padding08,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              WalletBlobAvatar(gradient: wallet.gradient, size: 20),
                              Flexible(child: SailText.primary13(wallet.name)),
                              if (_balances.satsFor(wallet.id) != null)
                                Flexible(
                                  child: SailText.secondary13(
                                    formatBitcoin(satoshiToBTC(_balances.satsFor(wallet.id)!)),
                                    monospace: true,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (walletId) {
                  if (walletId != null) {
                    widget.onChanged(walletId);
                  }
                },
              ),
            );
          },
        );
      },
    );
  }
}

/// A [WalletPicker] under a form label, for a send-style form row.
class FromWalletField extends StatelessWidget {
  final String? selectedWalletId;
  final ValueChanged<String> onChanged;
  final String label;
  final FundingWalletBalances? balances;

  const FromWalletField({
    super.key,
    required this.selectedWalletId,
    required this.onChanged,
    this.label = 'From Wallet',
    this.balances,
  });

  @override
  Widget build(BuildContext context) {
    if (GetIt.I<WalletReaderProvider>().fundingWallets().isEmpty) {
      return const SizedBox.shrink();
    }

    return SailColumn(
      spacing: SailStyleValues.padding08,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SailText.primary13(label, bold: true),
        WalletPicker(selectedWalletId: selectedWalletId, onChanged: onChanged, balances: balances),
      ],
    );
  }
}
