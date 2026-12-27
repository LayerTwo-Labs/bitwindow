import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The balance of ZSide in its two pools.
class ZSidePoolsCard extends StatefulWidget {
  const ZSidePoolsCard({super.key});

  @override
  State<ZSidePoolsCard> createState() => _ZSidePoolsCardState();
}

class _ZSidePoolsCardState extends State<ZSidePoolsCard> {
  final ZSideRPC _rpc = GetIt.I.get<ZSideRPC>();
  final SidechainBalanceProvider _balance = GetIt.I.get<SidechainBalanceProvider>();
  ZSideBalanceBreakdown? _pools;
  String? _error;

  @override
  void initState() {
    super.initState();
    _balance.addListener(_read);
    _rpc.addListener(_read);
    unawaited(_read());
  }

  @override
  void dispose() {
    _balance.removeListener(_read);
    _rpc.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    if (!_rpc.connected) {
      setState(() => _error = null);
      return;
    }
    try {
      final pools = await _rpc.getBalanceBreakdown();
      if (mounted) {
        setState(() {
          _pools = pools;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = _rpc.connected ? '$e' : null);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GetIt.I.get<FormatterProvider>(),
    builder: (context, _) {
      final pools = _pools;
      Widget row(SailSVGAsset icon, String title, int? available, int? pending) => ModernFactRow(
        icon: icon,
        title: title,
        subtitle: pending == null || pending <= 0 ? null : '${walletAmountText(pending)} ${walletUnitText()} pending',
        trailing: ModernAmount(available == null ? '—' : walletAmountText(available), walletUnitText()),
      );
      return ModernCard(
        key: const ValueKey('home_pools'),
        padding: const EdgeInsets.symmetric(horizontal: modernCardPadding, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row(
              SailSVGAsset.shield,
              'Private (Shielded)',
              pools?.availableShieldedSats,
              pools?.pendingShieldedSats,
            ),
            row(SailSVGAsset.eye, 'Transparent', pools?.availableTransparentSats, pools?.pendingTransparentSats),
            if (_error case final error?)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: ModernCardError(error)),
          ],
        ),
      );
    },
  );
}
