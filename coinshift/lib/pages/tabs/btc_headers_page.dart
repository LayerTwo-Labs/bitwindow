import 'dart:async';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:coinshift/widgets/swap/modern_headers.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The guest-chain headers CoinShift holds, the newest 100 BTC best-chain headers, under a line that says which
/// BTC chain they are: test headers from the local regtest guest, or real Bitcoin mainnet headers.
@RoutePage()
class BtcHeadersPage extends StatelessWidget {
  const BtcHeadersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final classic = SailTheme.of(context).isClassic;
    return QtPage(
      child: ViewModelBuilder<BtcHeadersViewModel>.reactive(
        viewModelBuilder: () => BtcHeadersViewModel(),
        builder: (context, model, _) {
          if (!classic) {
            return BtcHeadersView(model: model);
          }
          final tip = model.tip;
          final rows = model.headers;
          final chain = model.chain;
          return SailCard(
            title: 'BTC',
            subtitle: tip != null
                ? 'Tip ${tip.height}  ${tip.hash}  chainwork ${tip.chainworkDisplay}  (${rows.length} headers shown)'
                : model.failure == null
                ? 'Loading the BTC headers'
                : null,
            child: SailColumn(
              spacing: SailStyleValues.padding12,
              children: [
                if (chain != null)
                  SailColumn(
                    key: const ValueKey('btc_chain_mode'),
                    spacing: SailStyleValues.padding04,
                    children: [
                      SailText.primary13(chain.modeLine, bold: true),
                      SailText.secondary13(chain.syncLine),
                    ],
                  ),
                // a failed refresh shows even over cached headers, which may be stale
                if (model.failure != null) SailText.secondary13(model.failure!),
                Expanded(
                  child: SailTable(
                    getRowId: (index) => rows[index].hash,
                    headerBuilder: (context) => const [
                      SailTableHeaderCell(name: 'Height'),
                      SailTableHeaderCell(name: 'Hash'),
                      SailTableHeaderCell(name: 'Time'),
                      SailTableHeaderCell(name: 'Bits'),
                      SailTableHeaderCell(name: 'Work'),
                      SailTableHeaderCell(name: 'L2 Block'),
                    ],
                    rowBuilder: (context, index, selected) {
                      final h = rows[index];
                      return [
                        SailTableCell(value: '${h.height}', monospace: true),
                        SailTableCell(value: h.shortHash, copyValue: h.hash, monospace: true),
                        SailTableCell(value: formatHeaderTime(h.time)),
                        SailTableCell(value: h.bitsDisplay, monospace: true),
                        SailTableCell(value: h.chainworkDisplay, monospace: true),
                        SailTableCell(value: h.arrivedDisplay),
                      ];
                    },
                    rowCount: rows.length,
                    onDoubleTap: (hash) => Clipboard.setData(ClipboardData(text: hash)),
                    emptyPlaceholder: 'No BTC headers yet',
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A header time as local yyyy-MM-dd HH:mm:ss.
String formatHeaderTime(int unixSeconds) {
  final t = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

class BtcHeadersViewModel extends BaseViewModel {
  static const shown = 100;

  CoinShiftRPC get _rpc => GetIt.I.get<CoinShiftRPC>();

  BtcHeaderInfo? tip;

  /// The mode and the source's tip; read on every [chainEvery]th refresh, since a real-mode source is a public API.
  BtcChainInfo? chain;
  static const chainEvery = 6;
  int _refreshes = 0;

  /// Newest first.
  List<BtcHeaderInfo> headers = [];
  String? failure;
  Timer? _timer;

  BtcHeadersViewModel({Duration pollInterval = const Duration(seconds: 5)}) {
    unawaited(refresh());
    _timer = Timer.periodic(pollInterval, (_) => unawaited(refresh()));
  }

  Future<void> refresh() async {
    try {
      final newTip = await _rpc.getBtcHeaderTip();
      final rows = await _rpc.listBtcHeaders(max(0, newTip.height - (shown - 1)), shown);
      tip = newTip;
      headers = rows.reversed.toList();
      if (chain == null || _refreshes % chainEvery == 0) {
        try {
          chain = await _rpc.getBtcChainInfo();
        } catch (_) {
          // an older node has no btc_chain_info: the headers still show
        }
      }
      _refreshes++;
      failure = null;
    } catch (e) {
      failure = 'Could not read the BTC headers: $e';
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
