import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The BTC header tip of CoinShift, for the chain status bar. Reads it every 5 s.
class BtcTipSegment extends StatefulWidget {
  final VoidCallback onTap;
  final Duration pollInterval;

  const BtcTipSegment({super.key, required this.onTap, this.pollInterval = const Duration(seconds: 5)});

  @override
  State<BtcTipSegment> createState() => _BtcTipSegmentState();
}

class _BtcTipSegmentState extends State<BtcTipSegment> {
  BtcHeaderInfo? _tip;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.pollInterval, (_) => unawaited(_read()));
    unawaited(_read());
  }

  // A failed read keeps the last tip.
  Future<void> _read() async {
    try {
      final tip = await GetIt.I.get<CoinShiftRPC>().getBtcHeaderTip();
      if (mounted) {
        setState(() => _tip = tip);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tip = _tip;
    final tooltip = tip == null
        ? 'Waiting for the BTC header tip'
        : 'BTC header tip\nHeight ${tip.height}\nHash ${tip.hash}\nChainwork ${tip.chainworkDisplay}\n'
              'Arrived in L2 block ${tip.arrivedDisplay}\nOpen BTC Headers';
    return InkWell(
      onTap: widget.onTap,
      child: Tooltip(
        message: tooltip,
        child: SailText.secondary12(tip == null ? 'BTC: —' : 'BTC: ${tip.height} (${tip.shortHash})'),
      ),
    );
  }
}
