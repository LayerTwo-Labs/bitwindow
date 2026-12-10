import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:protobuf/well_known_types/google/protobuf/wrappers.pb.dart';
import 'package:sail_ui/sail_ui.dart';

/// Mines one block to the wallet on regtest.
class NewBlockButton extends StatefulWidget {
  const NewBlockButton({super.key});

  /// Whether the button shows: regtest with a running enforcer.
  static bool get visible =>
      GetIt.I.isRegistered<EnforcerRPC>() &&
      GetIt.I.get<BitcoinConfProvider>().network == BitcoinNetwork.BITCOIN_NETWORK_REGTEST;

  @override
  State<NewBlockButton> createState() => _NewBlockButtonState();
}

class _NewBlockButtonState extends State<NewBlockButton> {
  EnforcerRPC get _enforcer => GetIt.I.get<EnforcerRPC>();
  TransactionProvider get _transactions => GetIt.I.get<TransactionProvider>();

  bool _mining = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _enforcer.addListener(_onChange);
    _transactions.addListener(_onChange);
  }

  @override
  void dispose() {
    _enforcer.removeListener(_onChange);
    _transactions.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _mine() async {
    final address = _transactions.address;
    if (_mining || address.isEmpty) {
      return;
    }
    setState(() {
      _mining = true;
      _error = null;
    });
    try {
      await _enforcer.mining.generateToAddress(
        GenerateToAddressRequest(blocks: UInt32Value(value: 1), address: address),
      );
    } catch (error, stackTrace) {
      GetIt.I.get<Logger>().e('mine a block', error: error, stackTrace: stackTrace);
      if (mounted) {
        setState(() => _error = 'Could not mine a block: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _mining = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = _enforcer.connected && _transactions.address.isNotEmpty;
    final button = SailButton(
      onPressed: _mine,
      label: 'New Block',
      loading: _mining,
      loadingLabel: 'Mining',
      disabled: !ready,
      variant: ButtonVariant.secondary,
      insideTable: true,
    );
    final error = _error;
    return SailTooltip(
      message: error ?? (ready ? 'Mine one block to your wallet' : 'Waiting for the enforcer and the wallet'),
      child: error == null
          ? button
          : SailRow(
              spacing: SailStyleValues.padding08,
              children: [
                button,
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: SailInlineError(error, maxLines: 1),
                ),
              ],
            ),
    );
  }
}
